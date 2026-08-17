import 'dart:async';
import 'dart:convert';

import 'package:appwrite/appwrite.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../pages/chat_room_page.dart';
import 'appwrite_config.dart';
import 'auth_service.dart';
import 'chat_service.dart';

/// Push notification handling on top of Firebase Cloud Messaging.
///
/// - Registers the FCM token as an Appwrite Messaging push target (one target
///   per user per device, remembered in [SharedPreferences] so token refreshes
///   update the same target).
/// - While the app is in the foreground it sends a `/api/presence` heartbeat
///   so the backend skips push delivery for active receivers.
/// - Foreground messages are shown as an in-app [SnackBar]; background /
///   terminated taps navigate into the matching [ChatRoomPage].
class PushNotificationService extends WidgetsBindingObserver {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  final AuthService _authService = AuthService();
  final http.Client _client = http.Client();
  Timer? _presenceTimer;

  static const String _targetIdPrefPrefix = 'push_target_v1';
  static const Duration _presenceInterval = Duration(seconds: 60);

  bool _initialized = false;

  String get _baseUrl {
    if (ChatService.configuredBaseUrl.isNotEmpty) {
      return ChatService.configuredBaseUrl.replaceFirst(RegExp(r'/$'), '');
    }
    return 'https://service.misproject.us.ci';
  }

  /// Sets up FCM listeners, requests permission and registers the token.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);

    final messaging = FirebaseMessaging.instance;
    try {
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
    } catch (e) {
      debugPrint('FCM requestPermission failed: $e');
    }

    try {
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _registerToken(token);
      }
    } catch (e) {
      debugPrint('FCM getToken failed: $e');
    }

    messaging.onTokenRefresh.listen((newToken) {
      _registerToken(newToken);
    });

    FirebaseMessaging.onMessage.listen(_showInAppNotification);
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      _handleNotificationTap(message.data);
    });

    final initial = await messaging.getInitialMessage();
    if (initial != null) {
      _handleNotificationTap(initial.data);
    }
  }

  /// Registers the FCM push target after login (or on app start when a
  /// session already exists). Safe to call repeatedly.
  Future<void> registerCurrentUser() async {
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await _registerToken(token);
      }
    } catch (e) {
      debugPrint('FCM registerCurrentUser failed: $e');
    }
  }

  /// Registers (or refreshes) the FCM push target for the signed-in user.
  Future<void> _registerToken(String token) async {
    final user = await _authService.getCurrentUser();
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    final targetKey = '$_targetIdPrefPrefix:${user.$id}';
    final existingTargetId = prefs.getString(targetKey);
    try {
      final account = Account(AppwriteConfig.getClient());
      if (existingTargetId != null && existingTargetId.isNotEmpty) {
        await account.updatePushTarget(
          targetId: existingTargetId,
          identifier: token,
        );
      } else {
        final target = await account.createPushTarget(
          targetId: ID.unique(),
          identifier: token,
          providerId: AppwriteConfig.fcmProviderId,
        );
        await prefs.setString(targetKey, target.$id);
      }
    } catch (e) {
      debugPrint('FCM target registration failed: $e');
    }
  }

  void _showInAppNotification(RemoteMessage message) {
    final messenger = scaffoldMessengerKey.currentState;
    if (messenger == null) return;
    final title = message.notification?.title ?? '新訊息';
    final body = message.notification?.body ?? '';
    messenger.showSnackBar(
      SnackBar(
        content: Text('$title：$body'),
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleNotificationTap(Map<String, dynamic> data) async {
    final contactId = data['contact_id']?.toString() ?? '';
    final contactName = data['contact_name']?.toString() ?? '對方';
    if (contactId.isEmpty) return;
    final user = await _authService.getCurrentUser();
    if (user == null) return;
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ChatRoomPage(
          currentUserId: user.$id,
          otherUserId: contactId,
          otherUserName: contactName,
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPresence();
    } else {
      _stopPresence();
    }
  }

  void _startPresence() {
    _sendPresence();
    _presenceTimer ??= Timer.periodic(_presenceInterval, (_) => _sendPresence());
  }

  void _stopPresence() {
    _presenceTimer?.cancel();
    _presenceTimer = null;
  }

  Future<void> _sendPresence() async {
    final user = await _authService.getCurrentUser();
    if (user == null) return;
    try {
      await _client
          .post(
            Uri.parse('$_baseUrl/api/presence'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'user_id': user.$id}),
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('presence ping failed: $e');
    }
  }
}
