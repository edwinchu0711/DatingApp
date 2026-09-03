import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'cache_store.dart';

CacheStore createStore() => FileCacheStore();
Stream<String> get invalidations => const Stream.empty();
void broadcastClear(String userId) {}

class FileCacheStore implements CacheStore {
  final Directory? directory;
  Future<Directory>? _root;
  FileCacheStore({this.directory});
  Future<Directory> get _dir => _root ??= () async {
    final dir =
        directory ??
        Directory(
          '${(await getApplicationSupportDirectory()).path}/folks_cache_v2',
        );
    await dir.create(recursive: true);
    if (directory == null) {
      final migrated = File('${dir.path}/legacy-cleaned.tmp');
      if (!await migrated.exists()) {
        final old = Directory('${dir.parent.path}/chat_image_cache');
        try {
          if (await old.exists()) await old.delete(recursive: true);
          await migrated.writeAsString('2');
        } catch (_) {}
      }
    }
    return dir;
  }();
  Future<File> _file(String key) async {
    final encoded = base64Url.encode(utf8.encode(key));
    final parts = <String>[];
    for (var start = 0; start < encoded.length; start += 160) {
      parts.add(
        encoded.substring(start, (start + 160).clamp(0, encoded.length)),
      );
    }
    final directories = parts.take(parts.length - 1).map((part) => '$part.d');
    return File(
      '${(await _dir).path}/${[...directories, '${parts.last}.bin'].join('/')}',
    );
  }

  @override
  Future<Uint8List?> read(String key) async {
    final file = await _file(key);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> write(String key, Uint8List bytes) async {
    final file = await _file(key);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<void> remove(String key) async {
    final file = await _file(key);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<List<String>> keys() async {
    final result = <String>[];
    final directory = await _dir;
    await for (final entity in directory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final relative = entity.path.substring(directory.path.length + 1);
      final name = relative
          .split(Platform.pathSeparator)
          .map((part) => part.replaceFirst(RegExp(r'\.(d|bin)$'), ''))
          .join();
      if (name.endsWith('.tmp')) continue;
      try {
        result.add(utf8.decode(base64Url.decode(name)));
      } catch (_) {}
    }
    return result;
  }
}
