import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'cache_store.dart';

@JS('folksCache.read')
external JSPromise<JSUint8Array?> _read(JSString key);
@JS('folksCache.write')
external JSPromise<JSAny?> _write(JSString key, JSUint8Array bytes);
@JS('folksCache.remove')
external JSPromise<JSAny?> _remove(JSString key);
@JS('folksCache.keys')
external JSPromise<JSArray<JSString>> _keys();
@JS('folksCache.onClear')
external void _onClear(JSFunction callback);
@JS('folksCache.broadcastClear')
external void _broadcastClear(JSString userId);
final _events = StreamController<String>.broadcast();
bool _listening = false;
Stream<String> get invalidations {
  if (!_listening) {
    _listening = true;
    _onClear(((JSString user) => _events.add(user.toDart)).toJS);
  }
  return _events.stream;
}

void broadcastClear(String userId) => _broadcastClear(userId.toJS);
CacheStore createStore() => WebCacheStore();

class WebCacheStore implements CacheStore {
  @override
  Future<Uint8List?> read(String key) async =>
      (await _read(key.toJS).toDart)?.toDart;
  @override
  Future<void> write(String key, Uint8List bytes) async {
    await _write(key.toJS, bytes.toJS).toDart;
  }

  @override
  Future<void> remove(String key) async {
    await _remove(key.toJS).toDart;
  }

  @override
  Future<List<String>> keys() async =>
      (await _keys().toDart).toDart.map((e) => e.toDart).toList();
}
