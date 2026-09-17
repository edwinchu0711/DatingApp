import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:collection';
import 'package:appwrite/appwrite.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'app_session.dart';
import 'appwrite_config.dart';
import 'cache/app_cache.dart';

class ImageResource {
  final String owner;
  final String bucket;
  final String id;
  final bool remoteUrl;
  const ImageResource({
    required this.owner,
    required this.bucket,
    required this.id,
    this.remoteUrl = false,
  });
  String get key => remoteUrl ? '$bucket:$id' : '$bucket:$id:original-v2';
  @override
  bool operator ==(Object other) =>
      other is ImageResource &&
      owner == other.owner &&
      key == other.key &&
      remoteUrl == other.remoteUrl;
  @override
  int get hashCode => Object.hash(owner, key, remoteUrl);
}

class ImageCacheRepository {
  static final _defaultInstance = ImageCacheRepository();
  @visibleForTesting
  static ImageCacheRepository? instanceForTesting;
  static ImageCacheRepository get instance =>
      instanceForTesting ?? _defaultInstance;
  static const diskLimit = 200 * 1024 * 1024;
  static const memoryLimit = 32 * 1024 * 1024;
  static const maxAge = Duration(days: 3);
  final AppCache cache;
  final Future<Uint8List> Function(ImageResource)? downloader;
  final int maxBytes;
  final LinkedHashMap<ImageResource, Uint8List> _memory = LinkedHashMap();
  final Map<ImageResource, DateTime> _fetched = {};
  final Map<ImageResource, Future<Uint8List>> _inFlight = {};
  int _memoryBytes = 0;
  final Map<ImageResource, DateTime> _lastUse = {};
  ImageCacheRepository({
    AppCache? cache,
    this.downloader,
    this.maxBytes = diskLimit,
  }) : cache = cache ?? AppCache.instance;
  ImageResource resource(
    String id, {
    String bucket = AppwriteConfig.bucketId,
    bool url = false,
  }) => ImageResource(
    owner: AppSession.instance.userId ?? 'public',
    bucket: bucket,
    id: id,
    remoteUrl: url,
  );
  void used(ImageResource ref) {
    final now = DateTime.now();
    if (now.difference(_lastUse[ref] ?? DateTime(1970)) <
        const Duration(seconds: 30)) {
      return;
    }
    _lastUse[ref] = now;
    if (!_memory.containsKey(ref)) {
      unawaited(
        load(ref).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
    }
    unawaited(_touch(ref, cache.generation(ref.owner)));
    final fetched = _fetched[ref];
    if (fetched != null &&
        now.difference(fetched) > maxAge &&
        !AppSession.instance.readOnly) {
      unawaited(
        _refresh(ref).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
    }
  }

  double? aspectRatio(ImageResource ref) {
    final entry = cache.peek(ref.owner, 'image-index', 'all')?[ref.key];
    if (entry is! Map) return null;
    final width = entry['width'], height = entry['height'];
    return width is num && height is num && height > 0 ? width / height : null;
  }

  Future<ui.Size?> _dimensions(Uint8List bytes) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      return ui.Size(descriptor.width.toDouble(), descriptor.height.toDouble());
    } catch (_) {
      return null;
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  Uint8List? peek(ImageResource ref) {
    final value = _memory.remove(ref);
    if (value != null) _memory[ref] = value;
    return value;
  }

  void _remember(ImageResource ref, Uint8List bytes, DateTime fetched) {
    final previous = _memory.remove(ref);
    _memoryBytes -= previous?.length ?? 0;
    if (bytes.length > memoryLimit) {
      _fetched.remove(ref);
      return;
    }
    _memory[ref] = bytes;
    _fetched[ref] = fetched;
    _memoryBytes += bytes.length;
    while (_memoryBytes > memoryLimit && _memory.length > 1) {
      final oldest = _memory.keys.first;
      _memoryBytes -= _memory.remove(oldest)!.length;
      _fetched.remove(oldest);
    }
  }

  Future<Uint8List> load(ImageResource ref) async {
    final bytes = peek(ref);
    if (bytes != null) {
      used(ref);
      if (DateTime.now().difference(_fetched[ref] ?? DateTime(1970)) > maxAge &&
          !AppSession.instance.readOnly) {
        unawaited(
          _refresh(
            ref,
          ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
        );
      }
      return bytes;
    }
    return _inFlight[ref] ??= _read(ref).whenComplete(() {
      _inFlight.remove(ref);
    });
  }

  Future<Uint8List> _read(ImageResource ref) async {
    final ticket = cache.generation(ref.owner);
    final index = await cache.load(ref.owner, 'image-index', 'all') ?? {};
    final entry = index[ref.key];
    Uint8List? bytes;
    try {
      bytes = await cache.store.read(cache.key(ref.owner, 'image', ref.key));
    } catch (_) {}
    if (!cache.isCurrent(ref.owner, ticket)) {
      throw StateError('Account changed');
    }
    if (bytes != null && entry is Map) {
      final fetched =
          DateTime.tryParse(entry['fetched']?.toString() ?? '') ??
          DateTime(1970);
      _remember(ref, bytes, fetched);
      await _touch(ref, ticket);
      if (DateTime.now().difference(fetched) > maxAge &&
          !AppSession.instance.readOnly) {
        // Schedule after the disk-read future leaves the in-flight registry.
        scheduleMicrotask(
          () => unawaited(
            Future<void>(() async {
              try {
                await _refresh(ref);
              } catch (_) {}
            }),
          ),
        );
      }
      return bytes;
    }
    return _download(ref, ticket);
  }

  Future<void> _touch(ImageResource ref, int ticket) => cache.serial(() async {
    if (!cache.isCurrent(ref.owner, ticket)) return;
    final index =
        await cache.readJson(cache.key(ref.owner, 'image-index', 'all')) ?? {};
    if (index[ref.key] is Map) {
      index[ref.key] = {
        ...Map<String, dynamic>.from(index[ref.key]),
        'touched': DateTime.now().toIso8601String(),
      };
      await cache.writeJsonDirect(ref.owner, 'image-index', 'all', index);
    }
  });

  /// Evicts only one resource after its owning profile receives a new photo
  /// id. The new provider key already prevents stale reuse; keeping this
  /// targeted avoids flushing unrelated chat/post images from memory.
  void evictMemory(ImageResource ref) {
    _memoryBytes -= _memory.remove(ref)?.length ?? 0;
    _fetched.remove(ref);
    _lastUse.remove(ref);
    PaintingBinding.instance.imageCache.evict(ref);
  }

  Future<Uint8List> _refresh(ImageResource ref) => _inFlight[ref] ??=
      _download(ref, cache.generation(ref.owner)).whenComplete(() {
        _inFlight.remove(ref);
      });
  Future<Uint8List> _download(ImageResource ref, int ticket) async {
    if (AppSession.instance.readOnly) throw StateError('圖片尚未快取，請連線後重試');
    try {
      late Uint8List bytes;
      if (downloader != null) {
        bytes = await downloader!(ref);
      } else if (ref.remoteUrl) {
        final response = await http
            .get(Uri.parse(ref.id))
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 401 ||
            response.statusCode == 403 ||
            response.statusCode == 404) {
          await invalidate(ref);
        }
        if (response.statusCode != 200) {
          throw StateError('Image request failed: ${response.statusCode}');
        }
        bytes = response.bodyBytes;
      } else {
        final storage = Storage(AppwriteConfig.getClient());
        // Appwrite preview transformations can apply legacy EXIF orientation a
        // second time.  New uploads are already normalized WebP, while old
        // uploads must be served byte-for-byte so they keep their prior angle.
        bytes = await storage
            .getFileView(bucketId: ref.bucket, fileId: ref.id)
            .timeout(const Duration(seconds: 15));
      }
      if (!cache.isCurrent(ref.owner, ticket)) {
        throw StateError('Account changed');
      }
      final dimensions = await _dimensions(bytes);
      if (!cache.isCurrent(ref.owner, ticket)) {
        throw StateError('Account changed');
      }
      final now = DateTime.now();
      final previous = peek(ref);
      _remember(ref, bytes, now);
      if (previous != null && !listEquals(previous, bytes)) {
        PaintingBinding.instance.imageCache.evict(ref);
      }
      await cache.serial(() async {
        if (!cache.isCurrent(ref.owner, ticket) || bytes.length > maxBytes) {
          return;
        }
        final index = Map<String, dynamic>.from(
          await cache.readJson(cache.key(ref.owner, 'image-index', 'all')) ??
              {},
        );
        index[ref.key] = {
          'size': bytes.length,
          'width': dimensions?.width,
          'height': dimensions?.height,
          'fetched': now.toIso8601String(),
          'touched': now.toIso8601String(),
        };
        final keys = index.keys.toList()
          ..sort(
            (a, b) => (index[a]['touched'] as String).compareTo(
              index[b]['touched'] as String,
            ),
          );
        var total = index.values.fold<int>(
          0,
          (sum, e) => sum + ((e['size'] as num?)?.toInt() ?? 0),
        );
        for (final key in keys) {
          if (total <= maxBytes) break;
          total -= (index.remove(key)['size'] as num).toInt();
          await cache.store.remove(cache.key(ref.owner, 'image', key));
        }
        try {
          await cache.store.write(
            cache.key(ref.owner, 'image', ref.key),
            bytes,
          );
        } catch (_) {
          // Browser quota may be shared with the offline app shell.
          for (final key
              in index.keys.where((key) => key != ref.key).toList()) {
            await cache.store.remove(cache.key(ref.owner, 'image', key));
            index.remove(key);
          }
          await cache.store.write(
            cache.key(ref.owner, 'image', ref.key),
            bytes,
          );
        }
        // Use a raw write inside the serial operation (never nest the queue).
        try {
          if (!cache.isCurrent(ref.owner, ticket)) {
            await cache.store.remove(cache.key(ref.owner, 'image', ref.key));
            return;
          }
          await cache.writeJsonDirect(ref.owner, 'image-index', 'all', index);
        } catch (_) {
          // Do not leave unaccounted image files if writing the LRU index fails.
          await cache.store.remove(cache.key(ref.owner, 'image', ref.key));
          rethrow;
        }
      });
      return bytes;
    } on AppwriteException catch (e) {
      if ([401, 403, 404].contains(e.code)) await invalidate(ref);
      rethrow;
    }
  }

  Future<void> invalidate(ImageResource ref) async {
    _memoryBytes -= _memory.remove(ref)?.length ?? 0;
    _fetched.remove(ref);
    PaintingBinding.instance.imageCache.clear();
    final index = Map<String, dynamic>.from(
      await cache.load(ref.owner, 'image-index', 'all') ?? {},
    );
    index.remove(ref.key);
    await cache.remove(ref.owner, 'image', ref.key);
    await cache.save(ref.owner, 'image-index', 'all', index);
  }

  void clearMemory() {
    _memory.clear();
    _fetched.clear();
    _inFlight.clear();
    _lastUse.clear();
    _memoryBytes = 0;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }
}
