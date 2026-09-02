import 'dart:async';

bool get webPushBridgeSupported => false;

Stream<Map<String, dynamic>> get webPushForegroundMessages =>
    const Stream<Map<String, dynamic>>.empty();

Stream<Map<String, dynamic>> get webPushNotificationClicks =>
    const Stream<Map<String, dynamic>>.empty();

Stream<bool> get webPushVisibilityChanges => const Stream<bool>.empty();

void initializeWebPushBridge() {}

Future<String?> getWebPushToken(String vapidKey) async => null;

Future<void> deleteWebPushToken() async {}
