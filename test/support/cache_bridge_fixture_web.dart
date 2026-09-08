import 'dart:js_interop';

@JS('globalThis.folksCache')
external set _cacheBridge(JSObject value);

void prepareCacheBridgeFixture() {
  _cacheBridge =
      {
            'onClear': ((JSFunction callback) {}).toJS,
            // The production bridge broadcasts to other tabs, never to this tab.
            'broadcastClear': ((JSString userId) {}).toJS,
          }.jsify()
          as JSObject;
}
