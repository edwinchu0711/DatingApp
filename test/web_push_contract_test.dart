import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'web push uses VAPID and an explicit base-aware worker registration',
    () {
      final index = File('web/index.html').readAsStringSync();
      final config = File(
        'lib/services/appwrite_config.dart',
      ).readAsStringSync();
      final pushService = File(
        'lib/services/push_notification_service.dart',
      ).readAsStringSync();

      expect(config, contains('firebaseWebVapidKey'));
      expect(index, contains('serviceWorkerRegistration: registration'));
      expect(index, contains("new URL('firebase-messaging-sw.js', base)"));
      expect(
        index,
        contains("new URL('firebase-cloud-messaging-push-scope/', base)"),
      );
      expect(index, contains("document.addEventListener('visibilitychange'"));
      expect(index, contains("window.addEventListener('blur'"));
      expect(index, contains("window.addEventListener('focus'"));
      expect(index, contains('setVisibilityHandler'));
      expect(
        pushService.indexOf('_webVisibilitySubscription ='),
        lessThan(pushService.indexOf('initializeWebPushBridge();')),
      );
    },
  );

  test(
    'worker derives app root and avoids duplicate notification rendering',
    () {
      final worker = File('web/firebase-messaging-sw.js').readAsStringSync();

      expect(
        worker,
        contains("const appRoot = new URL('../', self.registration.scope)"),
      );
      expect(worker, contains('if (payload.notification) return'));
      expect(
        worker,
        isNot(contains("event.data?.type !== 'folks-notification-click'")),
      );
      expect(worker, contains("type: 'folks-notification-click'"));
      expect(worker, isNot(contains("'/dating-app-pages/")));
    },
  );

  test('all three chat surfaces expose notification controls and presence', () {
    final pair = File('lib/pages/chat_room_page.dart').readAsStringSync();
    final private = File(
      'lib/pages/mediator_private_chat_page.dart',
    ).readAsStringSync();
    final publicAyue = File(
      'lib/pages/match_chat_page.dart',
    ).readAsStringSync();

    expect(pair, contains("scope: 'peer'"));
    expect(pair, contains('NotificationSurface.pair'));
    expect(private, contains("scope: 'mediator_private'"));
    expect(private, contains('NotificationSurface.mediatorPrivate'));
    expect(publicAyue, contains("scope: 'public_ayue'"));
    expect(publicAyue, contains('NotificationSurface.publicAyue'));
  });
}
