import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DeviceLocationPhase { off, loading, active, error, unsupported }

class DeviceLocationSnapshot {
  final double latitude;
  final double longitude;
  final double accuracyM;
  final DateTime capturedAt;
  final String city;
  final String district;
  final String road;

  const DeviceLocationSnapshot({
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.capturedAt,
    required this.city,
    required this.district,
    required this.road,
  });

  String get displayName {
    final parts = <String>[];
    for (final value in <String>[city, district, road]) {
      final clean = value.trim();
      if (clean.isNotEmpty && !parts.contains(clean)) parts.add(clean);
    }
    return parts.join();
  }

  Map<String, dynamic> toRequestJson() => <String, dynamic>{
    'latitude': latitude,
    'longitude': longitude,
    'accuracy_m': accuracyM,
    'captured_at': capturedAt.toUtc().toIso8601String(),
    'city': city,
    'district': district,
    'road': road,
    'display_name': displayName,
  };
}

class DeviceLocationState {
  final String? userId;
  final bool enabled;
  final DeviceLocationPhase phase;
  final DeviceLocationSnapshot? snapshot;
  final String? message;

  const DeviceLocationState({
    this.userId,
    this.enabled = false,
    this.phase = DeviceLocationPhase.off,
    this.snapshot,
    this.message,
  });

  bool get isBusy => phase == DeviceLocationPhase.loading;
  bool get isSupported => phase != DeviceLocationPhase.unsupported;

  String get subtitle {
    if (phase == DeviceLocationPhase.unsupported) {
      return message ?? '網頁版請使用手動所在地。';
    }
    if (phase == DeviceLocationPhase.loading) return '正在取得目前位置…';
    if (enabled && snapshot != null) return snapshot!.displayName;
    if (phase == DeviceLocationPhase.error && message != null) return message!;
    return '目前使用手動所在地';
  }
}

abstract class DeviceLocationPlatform {
  bool get isSupported;
  Future<DeviceLocationSnapshot> determineCurrentLocation();
}

class NativeDeviceLocationPlatform implements DeviceLocationPlatform {
  Geocoding? _geocoding;

  NativeDeviceLocationPlatform({Geocoding? geocoding}) : _geocoding = geocoding;

  @override
  bool get isSupported {
    if (kIsWeb) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS => true,
      _ => false,
    };
  }

  @override
  Future<DeviceLocationSnapshot> determineCurrentLocation() async {
    if (!isSupported) {
      throw DeviceLocationException(_unsupportedLocationMessage);
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const DeviceLocationException('請先開啟手機定位服務。');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw const DeviceLocationException('定位權限未開啟，已繼續使用手動所在地。');
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
    // `geocoding` has no Web, Linux, or Windows implementation. Constructing
    // it eagerly throws before Flutter can render the first route, so only
    // create it after the platform support guard above has passed.
    final geocoding = _geocoding ??= Geocoding();
    final placemarks = await geocoding.placemarkFromCoordinates(
      position.latitude,
      position.longitude,
      locale: const Locale('zh', 'TW'),
    );
    if (placemarks.isEmpty) {
      throw const DeviceLocationException('無法辨識目前位置，已繼續使用手動所在地。');
    }
    final place = placemarks.first;
    final city = _firstNonEmpty(<String?>[
      place.administrativeArea,
      place.locality,
    ]);
    final district = _firstDistinct(<String?>[
      place.subAdministrativeArea,
      place.subLocality,
      place.locality,
    ], city);
    // Exclude street/subThoroughfare because they can contain a house number.
    final road = (place.thoroughfare ?? '').trim();
    final snapshot = DeviceLocationSnapshot(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyM: position.accuracy,
      capturedAt: DateTime.now().toUtc(),
      city: city,
      district: district,
      road: road,
    );
    if (snapshot.displayName.isEmpty) {
      throw const DeviceLocationException('無法辨識目前位置，已繼續使用手動所在地。');
    }
    return snapshot;
  }

  static String _firstNonEmpty(Iterable<String?> values) {
    for (final value in values) {
      final clean = (value ?? '').trim();
      if (clean.isNotEmpty) return clean;
    }
    return '';
  }

  static String _firstDistinct(Iterable<String?> values, String excluded) {
    for (final value in values) {
      final clean = (value ?? '').trim();
      if (clean.isNotEmpty && clean != excluded) return clean;
    }
    return '';
  }
}

class DeviceLocationException implements Exception {
  final String message;
  const DeviceLocationException(this.message);

  @override
  String toString() => message;
}

String get _unsupportedLocationMessage =>
    kIsWeb ? '網頁版請使用手動所在地。' : '此平台暫不支援自動定位，請使用手動所在地。';

class DeviceLocationService extends ChangeNotifier {
  static final DeviceLocationService instance = DeviceLocationService();

  final DeviceLocationPlatform _platform;
  final Future<SharedPreferences> Function() _preferences;
  DeviceLocationState _state = const DeviceLocationState();
  Future<void>? _operation;

  DeviceLocationService({
    DeviceLocationPlatform? platform,
    Future<SharedPreferences> Function()? preferences,
  }) : _platform = platform ?? NativeDeviceLocationPlatform(),
       _preferences = preferences ?? SharedPreferences.getInstance;

  DeviceLocationState get state => _state;
  DeviceLocationSnapshot? get activeSnapshot =>
      _state.enabled ? _state.snapshot : null;

  String _preferenceKey(String userId) => 'device_location_enabled_$userId';

  Future<void> bindUser(String userId) async {
    if (_state.userId == userId) return;
    final prefs = await _preferences();
    final storedEnabled = prefs.getBool(_preferenceKey(userId)) ?? false;
    final enabled = _platform.isSupported && storedEnabled;
    _state = DeviceLocationState(
      userId: userId,
      enabled: enabled,
      phase: _platform.isSupported
          ? (enabled ? DeviceLocationPhase.loading : DeviceLocationPhase.off)
          : DeviceLocationPhase.unsupported,
      message: _platform.isSupported ? null : _unsupportedLocationMessage,
    );
    notifyListeners();
  }

  Future<void> refreshOnAppEntry(String userId) async {
    await bindUser(userId);
    if (_state.enabled) await refreshIfEnabled();
  }

  Future<bool> setEnabled(String userId, bool enabled) async {
    await bindUser(userId);
    final prefs = await _preferences();
    if (!enabled) {
      await prefs.setBool(_preferenceKey(userId), false);
      _state = DeviceLocationState(userId: userId);
      notifyListeners();
      return true;
    }
    if (!_platform.isSupported) return false;
    final success = await _refresh(userId);
    await prefs.setBool(_preferenceKey(userId), success);
    return success;
  }

  Future<void> refreshIfEnabled() async {
    final userId = _state.userId;
    if (userId == null || !_state.enabled || !_platform.isSupported) return;
    final success = await _refresh(userId);
    if (!success) {
      final prefs = await _preferences();
      await prefs.setBool(_preferenceKey(userId), false);
    }
  }

  Future<bool> _refresh(String userId) async {
    final running = _operation;
    if (running != null) {
      await running;
      return _state.enabled && _state.snapshot != null;
    }
    var success = false;
    final operation = () async {
      _state = DeviceLocationState(
        userId: userId,
        enabled: true,
        phase: DeviceLocationPhase.loading,
      );
      notifyListeners();
      try {
        final snapshot = await _platform.determineCurrentLocation();
        _state = DeviceLocationState(
          userId: userId,
          enabled: true,
          phase: DeviceLocationPhase.active,
          snapshot: snapshot,
        );
        success = true;
      } catch (error) {
        _state = DeviceLocationState(
          userId: userId,
          phase: DeviceLocationPhase.error,
          message: error is DeviceLocationException
              ? error.message
              : '定位失敗，已繼續使用手動所在地。',
        );
      }
      notifyListeners();
    }();
    _operation = operation;
    try {
      await operation;
    } finally {
      _operation = null;
    }
    return success;
  }
}
