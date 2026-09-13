import 'dart:async';

import 'package:flutter/material.dart';
import 'app_voice_scope.dart';

/// Tracks the root navigator so voice navigation can wait for the real route
/// lifecycle instead of guessing that a pop animation has finished.
class AppVoiceNavigationObserver extends NavigatorObserver {
  AppVoiceNavigationObserver._();

  static final AppVoiceNavigationObserver instance =
      AppVoiceNavigationObserver._();

  final List<Route<dynamic>> _routes = <Route<dynamic>>[];

  void _notifyVoiceRoute() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppVoiceScopeRegistry.instance.navigationChanged();
    });
  }

  Route<dynamic>? currentRouteFor(NavigatorState navigator) {
    if (!identical(this.navigator, navigator) || _routes.isEmpty) return null;
    return _routes.last;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _routes.add(route);
    super.didPush(route, previousRoute);
    _notifyVoiceRoute();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    super.didPop(route, previousRoute);
    _notifyVoiceRoute();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    super.didRemove(route, previousRoute);
    _notifyVoiceRoute();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (oldRoute != null) _routes.remove(oldRoute);
    if (newRoute != null) {
      _routes.remove(newRoute);
      if (index >= 0 && index <= _routes.length) {
        _routes.insert(index, newRoute);
      } else {
        _routes.add(newRoute);
      }
    }
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _notifyVoiceRoute();
  }

  Future<void> waitForRemoval(Route<dynamic>? route) async {
    if (route is TransitionRoute<dynamic>) {
      await route.completed.timeout(
        route.reverseTransitionDuration + const Duration(milliseconds: 500),
        onTimeout: () => null,
      );
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 260));
    }
    await WidgetsBinding.instance.endOfFrame;
  }
}
