import 'dart:typed_data';
import 'package:dating_app/services/cache/cache_store.dart';

class MemoryCacheStore implements CacheStore {
  final Map<String, Uint8List> entries = {};
  @override
  Future<Uint8List?> read(String key) async => entries[key];
  @override
  Future<void> write(String key, Uint8List bytes) async {
    entries[key] = Uint8List.fromList(bytes);
  }

  @override
  Future<void> remove(String key) async {
    entries.remove(key);
  }

  @override
  Future<List<String>> keys() async => entries.keys.toList();
}
