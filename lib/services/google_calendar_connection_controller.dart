import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_session.dart';
import 'ayue_v3_api_service.dart';
import 'google_calendar_api_service.dart';

class GoogleCalendarConnectionController extends ChangeNotifier {
  GoogleCalendarConnectionController({GoogleCalendarGateway? gateway})
    : _gateway = gateway ?? GoogleCalendarApiService();

  static final GoogleCalendarConnectionController _shared =
      GoogleCalendarConnectionController();
  static GoogleCalendarConnectionController? instanceForTesting;
  static GoogleCalendarConnectionController get instance =>
      instanceForTesting ?? _shared;

  final GoogleCalendarGateway _gateway;

  GoogleCalendarConnectionStatus _status =
      const GoogleCalendarConnectionStatus.disconnected();
  String? _ownerId;
  int? _sessionEpoch;
  String? _errorMessage;
  Future<void>? _statusLoad;
  bool _loaded = false;
  bool _busy = false;
  bool _awaitingAuthorization = false;
  int _generation = 0;

  GoogleCalendarConnectionStatus get status => _status;
  String? get errorMessage => _errorMessage;
  bool get busy => _busy;
  bool get awaitingAuthorization => _awaitingAuthorization;
  bool get connected =>
      _status.state == GoogleCalendarConnectionState.connected;

  bool onlineFor(String userId) =>
      userId.isNotEmpty &&
      AppSession.instance.mode == SessionMode.online &&
      AppSession.instance.userId == userId;

  void _bind(String ownerId) {
    final epoch = AppSession.instance.epoch;
    if (_ownerId == ownerId && _sessionEpoch == epoch) return;
    _ownerId = ownerId;
    _sessionEpoch = epoch;
    _generation++;
    _loaded = false;
    _statusLoad = null;
    _busy = false;
    _awaitingAuthorization = false;
    _errorMessage = null;
    _status = const GoogleCalendarConnectionStatus.disconnected();
    notifyListeners();
  }

  Future<void> ensureLoaded(String ownerId, {bool force = false}) async {
    _bind(ownerId);
    if (!onlineFor(ownerId)) {
      _errorMessage = null;
      notifyListeners();
      return;
    }
    if (_loaded && !force) return;
    final pending = _statusLoad;
    if (pending != null) return pending;
    final operation = _loadStatus(ownerId, _generation);
    _statusLoad = operation;
    try {
      await operation;
    } finally {
      if (identical(_statusLoad, operation)) _statusLoad = null;
    }
  }

  Future<void> _loadStatus(String ownerId, int generation) async {
    _busy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final next = await _gateway.getStatus();
      if (_ownerId != ownerId || _generation != generation) return;
      _status = next;
      _loaded = true;
      _awaitingAuthorization = false;
    } on GoogleCalendarApiException catch (error) {
      if (_ownerId != ownerId || _generation != generation) return;
      _errorMessage = error.displayMessage;
    } catch (_) {
      if (_ownerId != ownerId || _generation != generation) return;
      _errorMessage = '無法檢查 Google 日曆連線狀態。';
    } finally {
      if (_ownerId == ownerId && _generation == generation) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  Future<Uri> beginAuthorization(String ownerId) async {
    _bind(ownerId);
    if (!onlineFor(ownerId)) {
      throw const GoogleCalendarApiException('offline');
    }
    _busy = true;
    _errorMessage = null;
    final generation = _generation;
    notifyListeners();
    try {
      final uri = await _gateway.beginAuthorization();
      if (_ownerId != ownerId || _generation != generation) {
        throw const GoogleCalendarApiException(
          'appwrite_authentication_failed',
          statusCode: 401,
        );
      }
      _awaitingAuthorization = true;
      return uri;
    } on GoogleCalendarApiException catch (error) {
      if (_ownerId == ownerId && _generation == generation) {
        _errorMessage = error.displayMessage;
      }
      rethrow;
    } finally {
      if (_ownerId == ownerId && _generation == generation) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  void authorizationLaunchFailed(String ownerId) {
    if (_ownerId != ownerId) return;
    _awaitingAuthorization = false;
    _errorMessage = '無法開啟 Google 授權頁面。';
    notifyListeners();
  }

  Future<List<AyueCalendarEvent>> fetchEvents(
    String ownerId, {
    required DateTime from,
    required DateTime to,
  }) async {
    _bind(ownerId);
    if (!onlineFor(ownerId)) return const <AyueCalendarEvent>[];
    await ensureLoaded(ownerId);
    if (!connected) return const <AyueCalendarEvent>[];
    final generation = _generation;
    _busy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final page = await _gateway.getEvents(from: from, to: to);
      if (_ownerId != ownerId ||
          _generation != generation ||
          !onlineFor(ownerId) ||
          !connected) {
        return const <AyueCalendarEvent>[];
      }
      _status = _status.copyWith(lastSyncedAt: page.fetchedAt);
      _errorMessage = page.truncated ? '行程過多，目前僅顯示前 1,000 筆。' : null;
      notifyListeners();
      return page.events;
    } on GoogleCalendarApiException catch (error) {
      if (_ownerId != ownerId || _generation != generation) {
        return const <AyueCalendarEvent>[];
      }
      _errorMessage = error.displayMessage;
      if (error.code == 'google_calendar_reauth_required') {
        _status = const GoogleCalendarConnectionStatus(
          state: GoogleCalendarConnectionState.reauthRequired,
          connected: false,
        );
      }
      notifyListeners();
      rethrow;
    } catch (_) {
      if (_ownerId != ownerId || _generation != generation) {
        return const <AyueCalendarEvent>[];
      }
      _errorMessage = '無法讀取 Google 日曆行程。';
      throw const GoogleCalendarApiException('google_calendar_request_failed');
    } finally {
      if (_ownerId == ownerId && _generation == generation) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> disconnect(String ownerId) async {
    _bind(ownerId);
    if (!onlineFor(ownerId)) {
      throw const GoogleCalendarApiException('offline');
    }
    _busy = true;
    _errorMessage = null;
    final generation = _generation;
    notifyListeners();
    try {
      await _gateway.disconnect();
      if (_ownerId != ownerId || _generation != generation) return;
      _status = const GoogleCalendarConnectionStatus.disconnected();
      _loaded = true;
      _awaitingAuthorization = false;
    } on GoogleCalendarApiException catch (error) {
      if (_ownerId == ownerId && _generation == generation) {
        _errorMessage = error.displayMessage;
      }
      rethrow;
    } finally {
      if (_ownerId == ownerId && _generation == generation) {
        _busy = false;
        notifyListeners();
      }
    }
  }
}
