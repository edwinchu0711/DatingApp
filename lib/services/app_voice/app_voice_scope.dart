import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_voice_models.dart';

abstract interface class AppVoicePageScope {
  AppVoicePageContext get voiceContext;

  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action);
}

/// Local-only identity for a chat page created by the active voice session.
/// It is deliberately not part of [AppVoicePageContext], so room ids never
/// enter the model-visible screen projection.
abstract interface class AppVoiceSessionRoomScope implements AppVoicePageScope {
  String get voiceSessionRoomId;
  bool get isDedicatedVoiceSessionRoom;
}

abstract interface class AppVoiceTargetScope implements AppVoicePageScope {
  bool get isCurrent;
  AppVoiceTarget? resolveTarget(String ref);
}

class AppVoiceScopeRegistry extends ChangeNotifier {
  AppVoiceScopeRegistry._();

  static final AppVoiceScopeRegistry instance = AppVoiceScopeRegistry._();

  final List<AppVoicePageScope> _stack = <AppVoicePageScope>[];
  final Map<AppVoicePageScope, List<Completer<void>>> _exitWaiters =
      <AppVoicePageScope, List<Completer<void>>>{};

  AppVoicePageScope? get current {
    for (final scope in _stack.reversed) {
      if (scope is AppVoiceTargetScope && !scope.isCurrent) continue;
      return scope;
    }
    return null;
  }

  AppVoicePageContext get context =>
      current?.voiceContext ?? const AppVoicePageContext();

  void register(AppVoicePageScope scope) {
    _stack.remove(scope);
    _stack.add(scope);
    notifyListeners();
  }

  /// Completes as soon as a route-scoped voice action loses its page.
  ///
  /// This prevents a network request started inside a chat page from keeping
  /// the persistent Gemini tool call blocked after the user has gone back.
  Future<void> waitUntilUnregistered(AppVoicePageScope scope) {
    if (!_stack.contains(scope)) return Future<void>.value();
    final completer = Completer<void>();
    _exitWaiters.putIfAbsent(scope, () => <Completer<void>>[]).add(completer);
    return completer.future;
  }

  void changed(AppVoicePageScope scope) {
    if (identical(current, scope)) notifyListeners();
  }

  void navigationChanged() => notifyListeners();

  void unregister(AppVoicePageScope scope) {
    final wasCurrent = identical(current, scope);
    _stack.remove(scope);
    final waiters = _exitWaiters.remove(scope);
    if (waiters != null) {
      for (final waiter in waiters) {
        if (!waiter.isCompleted) waiter.complete();
      }
    }
    if (wasCurrent) notifyListeners();
  }
}

class AppVoiceSettingsSync extends ChangeNotifier {
  AppVoiceSettingsSync._();

  static final AppVoiceSettingsSync instance = AppVoiceSettingsSync._();

  void changed() => notifyListeners();
}
