import 'dart:typed_data';
import 'cache_store_io.dart'
    if (dart.library.js_interop) 'cache_store_web.dart'
    as platform;

abstract class CacheStore {
  Future<Uint8List?> read(String key);
  Future<void> write(String key, Uint8List bytes);
  Future<void> remove(String key);
  Future<List<String>> keys();
}

CacheStore createCacheStore() => platform.createStore();
Stream<String> get cacheInvalidations => platform.invalidations;
void broadcastCacheClear(String userId) => platform.broadcastClear(userId);
