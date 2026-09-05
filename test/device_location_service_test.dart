import 'package:dating_app/services/device_location_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeLocationPlatform implements DeviceLocationPlatform {
  _FakeLocationPlatform({this.failure});

  final Object? failure;
  int calls = 0;

  @override
  bool get isSupported => true;

  @override
  Future<DeviceLocationSnapshot> determineCurrentLocation() async {
    calls++;
    if (failure != null) throw failure!;
    return DeviceLocationSnapshot(
      latitude: 22.626,
      longitude: 120.286,
      accuracyM: 12,
      capturedAt: DateTime.utc(2026, 9, 5, 6),
      city: '高雄市',
      district: '鹽埕區',
      road: '大勇路',
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'enabling stores only the per-device switch and keeps coordinates in memory',
    () async {
      final platform = _FakeLocationPlatform();
      final service = DeviceLocationService(platform: platform);

      expect(await service.setEnabled('owner', true), isTrue);
      expect(service.state.enabled, isTrue);
      expect(service.state.snapshot?.displayName, '高雄市鹽埕區大勇路');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('device_location_enabled_owner'), isTrue);
      expect(prefs.getKeys(), {'device_location_enabled_owner'});

      expect(await service.setEnabled('owner', false), isTrue);
      expect(service.activeSnapshot, isNull);
      expect(service.state.subtitle, '目前使用手動所在地');
    },
  );

  test(
    'a failed permission or location lookup disables automatic location',
    () async {
      final service = DeviceLocationService(
        platform: _FakeLocationPlatform(
          failure: const DeviceLocationException('定位權限未開啟'),
        ),
      );

      expect(await service.setEnabled('owner', true), isFalse);
      expect(service.state.enabled, isFalse);
      expect(service.state.message, '定位權限未開啟');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('device_location_enabled_owner'), isFalse);
    },
  );

  test(
    'app entry refreshes an enabled device without persisted coordinates',
    () async {
      SharedPreferences.setMockInitialValues({
        'device_location_enabled_owner': true,
      });
      final platform = _FakeLocationPlatform();
      final service = DeviceLocationService(platform: platform);

      await service.refreshOnAppEntry('owner');

      expect(platform.calls, 1);
      expect(service.activeSnapshot?.latitude, 22.626);
    },
  );
}
