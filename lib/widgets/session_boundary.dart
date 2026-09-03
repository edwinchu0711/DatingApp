import 'dart:async';
import 'package:flutter/material.dart';
import '../services/app_session.dart';
import '../services/auth_service.dart';
import '../services/push_notification_service.dart';
import '../pages/login_page.dart';
import 'cached_app_image.dart';

/// Lives above routes so reconnection and cross-tab logout also work while a
/// conversation is covering the authentication route.
class SessionBoundary extends StatefulWidget {
  final Widget child;
  const SessionBoundary({super.key, required this.child});
  @override
  State<SessionBoundary> createState() => _SessionBoundaryState();
}

class _SessionBoundaryState extends State<SessionBoundary>
    with WidgetsBindingObserver {
  Timer? _timer;
  String? _previousUser;
  @override
  void initState() {
    super.initState();
    _previousUser = AppSession.instance.userId;
    AppSession.instance.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _retry());
  }

  void _retry() {
    if (AppSession.instance.readOnly) {
      unawaited(AuthService().refreshCurrentUser());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        AppSession.instance.userId != null) {
      unawaited(AuthService().refreshCurrentUser());
    }
  }

  void _changed() {
    final id = AppSession.instance.userId;
    if (_previousUser != null && id == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        PushNotificationService.instance.navigatorKey.currentState
            ?.pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const LoginPage()),
              (_) => false,
            );
      });
    }
    _previousUser = id;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    AppSession.instance.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (AppSession.instance.readOnly)
        const SafeArea(bottom: false, child: OfflineNotice()),
      Expanded(child: widget.child),
    ],
  );
}
