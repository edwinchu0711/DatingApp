import 'package:dating_app/services/device_location_service.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test('Linux startup does not construct an unavailable geocoder', () async {
    final platform = NativeDeviceLocationPlatform();

    expect(platform.isSupported, isFalse);
    await expectLater(
      platform.determineCurrentLocation(),
      throwsA(
        isA<DeviceLocationException>().having(
          (error) => error.message,
          'message',
          contains('手動所在地'),
        ),
      ),
    );
  });

  test(
    'Linux startup does not query an unavailable messaging plugin',
    () async {
      final service = PushNotificationService.instance;

      expect(service.isSupported, isFalse);
      expect(await service.shouldOfferEnablePrompt('linux-user'), isFalse);
    },
  );
}
