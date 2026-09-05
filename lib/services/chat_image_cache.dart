import 'image_cache_repository.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:appwrite/appwrite.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'appwrite_config.dart';

/// Disk cache for chat attachment images.
///
/// Remote images are downloaded through the Appwrite Storage SDK so the
/// session token is attached (the raw view URL requires auth). Cached files
/// live under the app support directory and expire after [maxAge]; expired
/// entries are deleted on read and swept by [cleanupExpired].
///
/// Bytes and image sizes are additionally kept in process-wide memory so
/// repeated builds (e.g. the 3-second chat poll) and page re-entries render
/// without re-downloading or re-parsing. Prefetching images (bytes + size)
/// before a chat list first renders avoids layout jumps when images load.
class ChatImageCacheService {
  static const Duration maxAge = Duration(days: 3);
  static const String _cacheVersion = 'original-v2';

  static final Map<String, Uint8List> _memoryCache = {};
  static final Map<String, ui.Size?> _sizeCache = {};
  static final Map<String, Future<List<int>>> _inFlight = {};

  final Directory? _cacheDir;
  final Future<List<int>> Function(String fileId)? _downloader;

  ChatImageCacheService({Directory? cacheDir, downloader})
    : _cacheDir = cacheDir,
      _downloader = downloader;

  /// Clears the process-wide memory caches. Intended for tests.
  @visibleForTesting
  static void clearSharedCache() {
    _memoryCache.clear();
    _sizeCache.clear();
    _inFlight.clear();
  }

  Future<Directory> _ensureCacheDir() async {
    final dir =
        _cacheDir ??
        Directory(
          '${(await getApplicationSupportDirectory()).path}/chat_image_cache',
        );
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  static String _cacheKey(String bucketId, String fileId) =>
      '$_cacheVersion/$bucketId/$fileId';

  /// Synchronous aspect ratio lookup for already-decoded images. Returns
  /// null when the size has not been parsed yet (never downloads).
  static double? aspectRatioOf(
    String fileId, {
    String bucketId = AppwriteConfig.chatAttachmentsBucketId,
  }) {
    final size = _sizeCache[_cacheKey(bucketId, fileId)];
    if (size == null || size.width <= 0 || size.height <= 0) {
      return ImageCacheRepository.instance.aspectRatio(
        ImageCacheRepository.instance.resource(fileId, bucket: bucketId),
      );
    }
    return size.width / size.height;
  }

  File _fileFor(Directory dir, String bucketId, String fileId) =>
      File('${dir.path}/${_cacheVersion}_${bucketId}_$fileId');

  /// Returns cached bytes for [fileId], downloading and storing them on a
  /// miss. Entries older than [maxAge] are deleted and re-downloaded.
  ///
  /// On web there is no file system, so caching is in-memory only and the
  /// expiry sweep is a no-op.
  Future<List<int>> getImageBytes(
    String fileId, {
    String bucketId = AppwriteConfig.chatAttachmentsBucketId,
  }) async {
    if (_cacheDir == null && _downloader == null) {
      return ImageCacheRepository.instance.load(
        ImageCacheRepository.instance.resource(fileId, bucket: bucketId),
      );
    }
    final key = _cacheKey(bucketId, fileId);
    final inMemory = _memoryCache[key];
    if (inMemory != null) return inMemory;

    if (!kIsWeb) {
      final dir = await _ensureCacheDir();
      final file = _fileFor(dir, bucketId, fileId);

      if (file.existsSync()) {
        final age = DateTime.now().difference(file.lastModifiedSync());
        if (age <= maxAge) {
          final bytes = Uint8List.fromList(file.readAsBytesSync());
          _memoryCache[key] = bytes;
          return bytes;
        }
        try {
          file.deleteSync();
        } catch (_) {
          // Ignore deletion failures; fall through to re-download.
        }
      }
    }

    final inFlight = _inFlight[key];
    if (inFlight != null) return inFlight;

    final future = _download(fileId, bucketId: bucketId, key: key);
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(key);
    }
  }

  /// Returns the pixel size of [fileId]'s image, or null when it cannot be
  /// decoded. Only the image header is parsed (no full decode).
  Future<ui.Size?> getImageSize(
    String fileId, {
    String bucketId = AppwriteConfig.chatAttachmentsBucketId,
  }) async {
    final key = _cacheKey(bucketId, fileId);
    if (_sizeCache.containsKey(key)) return _sizeCache[key];
    final bytes = await getImageBytes(fileId, bucketId: bucketId);
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(
        bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
      );
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final size = ui.Size(
        descriptor.width.toDouble(),
        descriptor.height.toDouble(),
      );
      descriptor.dispose();
      buffer.dispose();
      _sizeCache[key] = size;
      return size;
    } catch (_) {
      _sizeCache[key] = null;
      return null;
    }
  }

  /// Downloads (or reads from cache) [fileId] and parses its size, so the
  /// bytes and dimensions are available before the widget first renders.
  Future<void> prefetch(
    String fileId, {
    String bucketId = AppwriteConfig.chatAttachmentsBucketId,
  }) async {
    await getImageBytes(fileId, bucketId: bucketId);
    await getImageSize(fileId, bucketId: bucketId);
  }

  Future<List<int>> _download(
    String fileId, {
    required String bucketId,
    required String key,
  }) async {
    late List<int> bytes;
    if (_downloader != null) {
      bytes = await _downloader(fileId);
    } else {
      final storage = Storage(AppwriteConfig.getClient());
      // Preserve the bytes of pre-WebP uploads. Appwrite's preview endpoint
      // can rotate an already-oriented legacy JPEG when applying EXIF again.
      bytes = await storage.getFileView(bucketId: bucketId, fileId: fileId);
    }
    if (!kIsWeb) {
      try {
        final dir = await _ensureCacheDir();
        final file = _fileFor(dir, bucketId, fileId);
        file.writeAsBytesSync(bytes, flush: true);
      } catch (_) {
        // Cache write failures are non-fatal; the bytes are still returned.
      }
    }
    _memoryCache[key] = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    return bytes;
  }

  /// Deletes every cached file older than [maxAge]. Returns the number of
  /// files removed. On web this is a no-op (memory cache only).
  Future<int> cleanupExpired() async {
    if (kIsWeb) return 0;
    final dir = await _ensureCacheDir();
    final cutoff = DateTime.now().subtract(maxAge);
    var removed = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      try {
        if (entity.lastModifiedSync().isBefore(cutoff)) {
          entity.deleteSync();
          removed += 1;
        }
      } catch (_) {
        // Ignore individual failures; keep sweeping.
      }
    }
    return removed;
  }
}
