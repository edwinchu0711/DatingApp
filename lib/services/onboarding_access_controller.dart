import 'package:flutter/foundation.dart';

import 'matchmaking_api_service.dart';

enum OnboardingAccessState { unknown, checking, required, complete, error }

/// Keeps normal app navigation closed until the current account's Big Five
/// completion has been verified by the server during this app run.
class OnboardingAccessController extends ChangeNotifier {
  OnboardingAccessController._();

  static final OnboardingAccessController instance =
      OnboardingAccessController._();

  String? _userId;
  OnboardingAccessState _state = OnboardingAccessState.unknown;
  Object? _lastError;
  MatchingAnalysis? _lastAnalysis;
  int _revision = 0;
  bool _enforcementActive = false;

  String? get userId => _userId;
  OnboardingAccessState get state => _state;
  Object? get lastError => _lastError;
  bool get enforcementActive => _enforcementActive;
  bool get normalNavigationAllowed => _state == OnboardingAccessState.complete;

  MatchingAnalysis? analysisFor(String userId) =>
      _userId == userId ? _lastAnalysis : null;

  /// Enables strict gating before any asynchronous identity or profile lookup.
  void startVerification() {
    final changed =
        !_enforcementActive ||
        _userId != null ||
        _lastError != null ||
        _state != OnboardingAccessState.unknown;
    _revision++;
    _enforcementActive = true;
    _userId = null;
    _lastError = null;
    _lastAnalysis = null;
    _setState(OnboardingAccessState.unknown, force: changed);
  }

  Future<OnboardingAccessState> verify({
    required String userId,
    required MatchmakingApiService api,
  }) async {
    final revision = ++_revision;
    final changed = !_enforcementActive || _userId != userId;
    _enforcementActive = true;
    _userId = userId;
    _lastError = null;
    _setState(OnboardingAccessState.checking, force: changed);
    try {
      final analysis = await api.getMatchingAnalysis(userId);
      if (revision != _revision || _userId != userId) return _state;
      _lastAnalysis = analysis;
      _setState(
        analysis.isBigFiveComplete
            ? OnboardingAccessState.complete
            : OnboardingAccessState.required,
      );
    } catch (error) {
      if (revision != _revision || _userId != userId) return _state;
      _lastError = error;
      _setState(OnboardingAccessState.error);
    }
    return _state;
  }

  void requireFor(String userId) {
    final changed = !_enforcementActive || _userId != userId;
    _revision++;
    _enforcementActive = true;
    _userId = userId;
    _lastError = null;
    if (changed) _lastAnalysis = null;
    _setState(OnboardingAccessState.required, force: changed);
  }

  void completeFor(String userId) {
    final changed = !_enforcementActive || _userId != userId;
    _revision++;
    _enforcementActive = true;
    _userId = userId;
    _lastError = null;
    if (changed) _lastAnalysis = null;
    _setState(OnboardingAccessState.complete, force: changed);
  }

  void failFor(String userId, Object error) {
    final changed =
        !_enforcementActive || _userId != userId || _lastError != error;
    _revision++;
    _enforcementActive = true;
    _userId = userId;
    _lastError = error;
    if (changed) _lastAnalysis = null;
    _setState(OnboardingAccessState.error, force: changed);
  }

  void reset() {
    final changed =
        _enforcementActive ||
        _userId != null ||
        _lastError != null ||
        _state != OnboardingAccessState.unknown;
    _revision++;
    _enforcementActive = false;
    _userId = null;
    _lastError = null;
    _lastAnalysis = null;
    _setState(OnboardingAccessState.unknown, force: changed);
  }

  void _setState(OnboardingAccessState value, {bool force = false}) {
    if (_state == value && !force) return;
    _state = value;
    notifyListeners();
  }
}
