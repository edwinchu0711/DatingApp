import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

@JS('folksWebPush.getToken')
external JSPromise<JSString> _getToken(JSString vapidKey);

@JS('folksWebPush.deleteToken')
external JSPromise<JSAny?> _deleteToken();

@JS('folksWebPush.setMessageHandler')
external void _setMessageHandler(JSFunction handler);

@JS('folksWebPush.setClickHandler')
external void _setClickHandler(JSFunction handler);

@JS('folksWebPush.setVisibilityHandler')
external void _setVisibilityHandler(JSFunction handler);

final StreamController<Map<String, dynamic>> _messageController =
    StreamController<Map<String, dynamic>>.broadcast();
final StreamController<Map<String, dynamic>> _clickController =
    StreamController<Map<String, dynamic>>.broadcast();
final StreamController<bool> _visibilityController =
    StreamController<bool>.broadcast();

JSFunction? _messageCallback;
JSFunction? _clickCallback;
JSFunction? _visibilityCallback;
bool _initialized = false;

bool get webPushBridgeSupported => true;

Stream<Map<String, dynamic>> get webPushForegroundMessages =>
    _messageController.stream;

Stream<Map<String, dynamic>> get webPushNotificationClicks =>
    _clickController.stream;

Stream<bool> get webPushVisibilityChanges => _visibilityController.stream;

Map<String, dynamic>? _decodePayload(String raw) {
  try {
    final value = jsonDecode(raw);
    return value is Map ? Map<String, dynamic>.from(value) : null;
  } catch (_) {
    return null;
  }
}

void initializeWebPushBridge() {
  if (_initialized) return;
  _initialized = true;
  _messageCallback = ((JSString raw) {
    final payload = _decodePayload(raw.toDart);
    if (payload != null) _messageController.add(payload);
  }).toJS;
  _clickCallback = ((JSString raw) {
    final payload = _decodePayload(raw.toDart);
    if (payload != null) _clickController.add(payload);
  }).toJS;
  _visibilityCallback = ((JSBoolean visible) {
    _visibilityController.add(visible.toDart);
  }).toJS;
  _setMessageHandler(_messageCallback!);
  _setClickHandler(_clickCallback!);
  _setVisibilityHandler(_visibilityCallback!);
}

Future<String?> getWebPushToken(String vapidKey) async {
  initializeWebPushBridge();
  final token = (await _getToken(vapidKey.toJS).toDart).toDart.trim();
  return token.isEmpty ? null : token;
}

Future<void> deleteWebPushToken() async {
  initializeWebPushBridge();
  await _deleteToken().toDart;
}
