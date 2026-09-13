import 'app_session.dart';
import 'dart:async';

import 'package:appwrite/appwrite.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../pages/chat_room_page.dart';
import '../pages/match_chat_page.dart';
import '../pages/match_hub_page.dart';
import '../pages/mediator_private_chat_page.dart';
import 'appwrite_config.dart';
import 'auth_service.dart';
import 'notification_api_service.dart';
import 'onboarding_access_controller.dart';
import 'web_push_bridge.dart';

/// Keep the invitation identity on notification taps, including legacy rooms.
@visibleForTesting
Widget publicAyueNotificationDestination(
  Map<String, dynamic> data,
  String userId,
) {
  final room = '${data['destination_room_id'] ?? data['chat_ai_room_id'] ?? ''}'
      .trim();
  final focus = '${data['focus_match_id'] ?? data['match_id'] ?? ''}'.trim();
  final namespace = '${data['proposal_namespace'] ?? ''}'.trim();
  if (room.endsWith('::match_hub') || room.contains('::proposal::')) {
    return MatchHubPage(
      userId: userId,
      initialFocusMatchId: focus.isNotEmpty
          ? focus
          : room.contains('::proposal::')
          ? room.split('::proposal::').last
          : null,
      initialFocusNamespace: namespace.isEmpty ? null : namespace,
    );
  }
  return MatchChatPage(aiRoomId: room.isEmpty ? null : room);
}

enum PushHealthStatus {
  unsupported,
  permissionRequired,
  registering,
  ready,
  error,
}

class PushHealth {
  final PushHealthStatus status;
  final String detail;
  final String? targetId;

  const PushHealth(this.status, this.detail, {this.targetId});

  bool get ready => status == PushHealthStatus.ready;
}

class ActiveNotificationContext {
  final String userId;
  final NotificationSurface surface;
  final String conversationId;
  final String otherUserId;

  const ActiveNotificationContext({
    required this.userId,
    required this.surface,
    required this.conversationId,
    this.otherUserId = '',
  });
}

/// Cross-platform push registration, foreground presentation and exact chat
/// presence. Server-side preferences remain authoritative across devices.
class PushNotificationService extends ChangeNotifier
    with WidgetsBindingObserver {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  final AuthService _authService = AuthService();
  final NotificationApiService _notificationApi = NotificationApiService();

  static const String _targetIdPrefPrefix = 'push_target_v2';
  static const String _presenceSessionKey = 'push_presence_session_v1';
  static const String _promptedPrefPrefix = 'push_prompted_v1';
  static const Duration _presenceInterval = Duration(seconds: 30);
  static const PushHealth _unsupportedHealth = PushHealth(
    PushHealthStatus.unsupported,
    '此平台不支援推播通知',
  );

  Timer? _presenceTimer;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<Map<String, dynamic>>? _webMessageSubscription;
  StreamSubscription<Map<String, dynamic>>? _webClickSubscription;
  StreamSubscription<bool>? _webVisibilitySubscription;

  ActiveNotificationContext? _activeContext;
  NotificationPreferences _preferences = const NotificationPreferences();
  PushHealth _health = const PushHealth(
    PushHealthStatus.permissionRequired,
    '尚未開啟通知',
  );
  bool _initialized = false;
  bool _visible = true;
  String? _sessionId;
  Map<String, dynamic>? _pendingOnboardingNotification;
  String? _pendingOnboardingUserId;

  PushHealth get health => _health;
  NotificationPreferences get preferences => _preferences;
  ActiveNotificationContext? get activeContext => _activeContext;

  @visibleForTesting
  bool get hasPendingOnboardingNotification =>
      _pendingOnboardingNotification != null;

  @visibleForTesting
  Future<void> handleNotificationTapForTesting(Map<String, dynamic> data) =>
      _handleNotificationTap(data);

  bool get isSupported {
    if (kIsWeb) return true;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS => true,
      _ => false,
    };
  }

  bool isExactChatActive(NotificationSurface surface, String conversationId) {
    final current = _activeContext;
    return _visible &&
        current?.surface == surface &&
        current?.conversationId == conversationId;
  }

  void _setHealth(PushHealth value) {
    _health = value;
    notifyListeners();
  }

  Future<void> initialize() async {
    if (!isSupported) {
      _setHealth(_unsupportedHealth);
      return;
    }
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    _visible =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

    if (kIsWeb) {
      _webMessageSubscription = webPushForegroundMessages.listen(
        _handleWebForegroundMessage,
      );
      _webClickSubscription = webPushNotificationClicks.listen(
        _handleNotificationTap,
      );
      _webVisibilitySubscription = webPushVisibilityChanges.listen(
        _handleWebVisibility,
      );
      // The bridge immediately publishes the page's current visibility.
      // Subscribe first so a tab opened in the background cannot lose it.
      initializeWebPushBridge();
    } else {
      _messageSubscription = FirebaseMessaging.onMessage.listen(
        _showInAppNotification,
      );
      _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => _handleNotificationTap(message.data),
      );
      _tokenRefreshSubscription = FirebaseMessaging.instance.onTokenRefresh
          .listen(
            (token) => _registerToken(token),
            onError: (Object error) {
              _setHealth(PushHealth(PushHealthStatus.error, '通知識別更新失敗：$error'));
            },
          );
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) {
        unawaited(_handleNotificationTap(initial.data));
      }
    }

    await refreshHealth();
  }

  Future<NotificationPreferences> loadPreferences({bool notify = true}) async {
    final user = await _authService.getCurrentUser();
    if (user == null) return _preferences;
    try {
      _preferences = await _notificationApi.getPreferences(user.$id);
      if (notify) notifyListeners();
    } catch (e) {
      debugPrint('notification preferences load failed: $e');
    }
    return _preferences;
  }

  Future<NotificationPreferences> setPreference({
    required String scope,
    required bool enabled,
    String? targetId,
  }) async {
    final user = await _authService.getCurrentUser();
    if (user == null) throw StateError('需要先登入');
    _preferences = await _notificationApi.updatePreference(
      userId: user.$id,
      scope: scope,
      enabled: enabled,
      targetId: targetId,
    );
    notifyListeners();
    return _preferences;
  }

  Future<bool> shouldOfferEnablePrompt(String userId) async {
    // Desktop Linux/Windows have no firebase_messaging implementation. Also
    // avoid racing the asynchronous Firebase bootstrap on supported platforms.
    if (!isSupported || Firebase.apps.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('$_promptedPrefPrefix:$userId') == true) return false;
    await loadPreferences();
    if (!_preferences.globalEnabled) return false;
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.notDetermined;
  }

  Future<void> markEnablePromptShown(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_promptedPrefPrefix:$userId', true);
  }

  Future<void> refreshHealth() async {
    if (!isSupported) {
      _setHealth(_unsupportedHealth);
      return;
    }
    if (kIsWeb && !webPushBridgeSupported) {
      _setHealth(
        const PushHealth(PushHealthStatus.unsupported, '這個瀏覽器不支援 Web Push'),
      );
      return;
    }
    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        _setHealth(
          const PushHealth(
            PushHealthStatus.permissionRequired,
            '需要允許瀏覽器或裝置通知權限',
          ),
        );
        return;
      }
      final user = await _authService.getCurrentUser();
      if (user == null) {
        _setHealth(
          const PushHealth(PushHealthStatus.permissionRequired, '登入後才能註冊通知'),
        );
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final targetId = prefs.getString('$_targetIdPrefPrefix:${user.$id}');
      final accountUser = await Account(AppwriteConfig.getClient()).get();
      final pushTargets = accountUser.targets.where(
        (target) =>
            target.providerType == 'push' &&
            target.providerId == AppwriteConfig.fcmProviderId &&
            !target.expired &&
            target.$id == targetId,
      );
      if (pushTargets.isEmpty) {
        _setHealth(
          const PushHealth(PushHealthStatus.error, '尚未建立 Appwrite Push Target'),
        );
      } else {
        _setHealth(
          PushHealth(
            PushHealthStatus.ready,
            '通知已啟用',
            targetId: pushTargets.first.$id,
          ),
        );
      }
    } catch (e) {
      _setHealth(PushHealth(PushHealthStatus.error, '無法確認通知狀態：$e'));
    }
  }

  Future<void> requestPermissionAndRegister() async {
    if (!isSupported) {
      _setHealth(_unsupportedHealth);
      return;
    }
    _setHealth(const PushHealth(PushHealthStatus.registering, '正在開啟通知…'));
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        _setHealth(
          const PushHealth(PushHealthStatus.permissionRequired, '通知權限尚未授予'),
        );
        return;
      }
      await registerCurrentUser();
    } catch (e) {
      _setHealth(PushHealth(PushHealthStatus.error, '通知啟用失敗：$e'));
    }
  }

  /// Registers the current browser/device after login. Safe to call repeatedly.
  Future<void> registerCurrentUser() async {
    if (!isSupported) {
      _setHealth(_unsupportedHealth);
      return;
    }
    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        _setHealth(
          const PushHealth(PushHealthStatus.permissionRequired, '需要允許通知權限'),
        );
        return;
      }
      _setHealth(const PushHealth(PushHealthStatus.registering, '正在註冊通知裝置…'));
      final token = kIsWeb
          ? await getWebPushToken(AppwriteConfig.firebaseWebVapidKey)
          : await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) {
        throw StateError('FCM 沒有回傳有效 token');
      }
      await _registerToken(token);
      await loadPreferences();
    } catch (e) {
      _setHealth(PushHealth(PushHealthStatus.error, '通知裝置註冊失敗：$e'));
    }
  }

  Future<void> _registerToken(String token) async {
    final user = await _authService.getCurrentUser();
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    final targetKey = '$_targetIdPrefPrefix:${user.$id}';
    final account = Account(AppwriteConfig.getClient());
    var accountUser = await account.get();

    final matching = accountUser.targets.where(
      (target) =>
          target.providerType == 'push' &&
          target.providerId == AppwriteConfig.fcmProviderId &&
          target.identifier == token &&
          !target.expired,
    );
    if (matching.isNotEmpty) {
      await prefs.setString(targetKey, matching.first.$id);
      _setHealth(
        PushHealth(
          PushHealthStatus.ready,
          '通知已啟用',
          targetId: matching.first.$id,
        ),
      );
      return;
    }

    final existingTargetId = prefs.getString(targetKey);
    if (existingTargetId != null && existingTargetId.isNotEmpty) {
      final owned = accountUser.targets.where(
        (target) => target.$id == existingTargetId,
      );
      if (owned.isNotEmpty && !owned.first.expired) {
        try {
          final updated = await account.updatePushTarget(
            targetId: existingTargetId,
            identifier: token,
          );
          _setHealth(
            PushHealth(PushHealthStatus.ready, '通知已啟用', targetId: updated.$id),
          );
          return;
        } catch (_) {
          await prefs.remove(targetKey);
        }
      } else {
        await prefs.remove(targetKey);
      }
    }

    try {
      final created = await account.createPushTarget(
        targetId: ID.unique(),
        identifier: token,
        providerId: AppwriteConfig.fcmProviderId,
      );
      await prefs.setString(targetKey, created.$id);
      _setHealth(
        PushHealth(PushHealthStatus.ready, '通知已啟用', targetId: created.$id),
      );
    } catch (firstError) {
      // A concurrent login/token callback may have created the same target.
      accountUser = await account.get();
      final recovered = accountUser.targets.where(
        (target) =>
            target.providerType == 'push' &&
            target.providerId == AppwriteConfig.fcmProviderId &&
            target.identifier == token &&
            !target.expired,
      );
      if (recovered.isEmpty) rethrow;
      await prefs.setString(targetKey, recovered.first.$id);
      _setHealth(
        PushHealth(
          PushHealthStatus.ready,
          '通知已啟用',
          targetId: recovered.first.$id,
        ),
      );
    }
  }

  Future<void> unregisterCurrentUser() async {
    if (!isSupported) return;
    final ownerEpoch = AppSession.instance.epoch;
    final user = await _authService.getCurrentUser();
    if (user == null) return;
    bool ownsCleanup() {
      final session = AppSession.instance;
      return (session.epoch == ownerEpoch && session.userId == user.$id) ||
          (session.epoch == ownerEpoch + 1 &&
              session.userId == null &&
              session.explicitlySignedOut);
    }

    final prefs = await SharedPreferences.getInstance();
    final targetKey = '$_targetIdPrefPrefix:${user.$id}';
    final targetId = prefs.getString(targetKey);
    if (targetId != null && targetId.isNotEmpty) {
      try {
        await Account(
          AppwriteConfig.getClient(),
        ).deletePushTarget(targetId: targetId);
      } catch (e) {
        debugPrint('Appwrite push target cleanup failed: $e');
      }
    }
    // Local logout may already have completed while the remote target call
    // was pending. Never delete a token belonging to a new login.
    if (!ownsCleanup()) return;
    try {
      if (kIsWeb) {
        await deleteWebPushToken();
      } else {
        await FirebaseMessaging.instance.deleteToken();
      }
    } catch (e) {
      debugPrint('FCM token cleanup failed: $e');
    }
    if (!ownsCleanup()) return;
    await prefs.remove(targetKey);
    _setHealth(
      const PushHealth(PushHealthStatus.permissionRequired, '已移除此裝置通知'),
    );
  }

  Future<void> activateChat({
    required String userId,
    required NotificationSurface surface,
    required String conversationId,
    String otherUserId = '',
  }) async {
    _activeContext = ActiveNotificationContext(
      userId: userId,
      surface: surface,
      conversationId: conversationId,
      otherUserId: otherUserId,
    );
    _presenceTimer?.cancel();
    unawaited(_sendPresence());
    if (_visible) {
      _presenceTimer = Timer.periodic(
        _presenceInterval,
        (_) => _sendPresence(),
      );
    }
  }

  Future<void> clearActiveChat({
    required NotificationSurface surface,
    required String conversationId,
  }) async {
    final current = _activeContext;
    if (current?.surface != surface ||
        current?.conversationId != conversationId) {
      return;
    }
    _activeContext = null;
    unawaited(_sendPresence());
  }

  void _startPresence() {
    _presenceTimer?.cancel();
    unawaited(_sendPresence());
    if (_visible) {
      _presenceTimer = Timer.periodic(
        _presenceInterval,
        (_) => _sendPresence(),
      );
    }
  }

  Future<String> _getSessionId() async {
    if (_sessionId != null) return _sessionId!;
    final runtimeValue =
        '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
        '${identityHashCode(this).toRadixString(36)}';
    if (kIsWeb) {
      // SharedPreferences maps to localStorage on Web and is shared by every
      // tab. A runtime ID keeps independently visible tabs from overwriting
      // each other's active chat context.
      return _sessionId = runtimeValue;
    }
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_presenceSessionKey);
    if (saved != null && saved.isNotEmpty) return _sessionId = saved;
    await prefs.setString(_presenceSessionKey, runtimeValue);
    return _sessionId = runtimeValue;
  }

  Future<void> _presenceQueue = Future.value();
  Future<void> _sendPresence() {
    // Read context when the queue runs; a slow request cannot overwrite a newer
    // local context after a quick calendar round trip.
    _presenceQueue = _presenceQueue
        .then((_) => _reportPresence())
        .catchError((Object _) {});
    return _presenceQueue;
  }

  Future<void> _reportPresence() async {
    if (AppSession.instance.readOnly) return;
    final context = _activeContext;
    var userId = context?.userId ?? '';
    if (userId.isEmpty) {
      final user = await _authService.getCurrentUser();
      userId = user?.$id ?? '';
    }
    if (userId.isEmpty) return;
    try {
      await _notificationApi.reportPresence(
        userId: userId,
        sessionId: await _getSessionId(),
        visible: _visible,
        surface: context?.surface ?? NotificationSurface.none,
        conversationId: context?.conversationId ?? '',
        otherUserId: context?.otherUserId ?? '',
      );
    } catch (e) {
      debugPrint('notification presence failed: $e');
    }
  }

  Future<void> markRead({
    required String userId,
    required NotificationSurface surface,
    required String conversationId,
  }) async {
    try {
      await _notificationApi.markRead(
        userId: userId,
        surface: surface,
        conversationId: conversationId,
      );
    } catch (e) {
      debugPrint('notification read sync failed: $e');
    }
  }

  void _showInAppNotification(RemoteMessage message) {
    _showInAppNotificationData(
      title: message.notification?.title ?? '新訊息',
      body: message.notification?.body ?? '',
      data: message.data,
    );
  }

  void _handleWebForegroundMessage(Map<String, dynamic> payload) {
    final notification = payload['notification'];
    final data = payload['data'];
    _showInAppNotificationData(
      title: notification is Map
          ? notification['title']?.toString() ?? '新訊息'
          : '新訊息',
      body: notification is Map ? notification['body']?.toString() ?? '' : '',
      data: data is Map
          ? Map<String, dynamic>.from(data)
          : const <String, dynamic>{},
    );
  }

  void _showInAppNotificationData({
    required String title,
    required String body,
    required Map<String, dynamic> data,
  }) {
    final messenger = scaffoldMessengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(body.isEmpty ? title : '$title：$body'),
          duration: const Duration(seconds: 5),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: '查看',
            onPressed: () => unawaited(_handleNotificationTap(data)),
          ),
        ),
      );
  }

  Future<void> _handleNotificationTap(Map<String, dynamic> data) async {
    final surface = data['chat_surface']?.toString() ?? '';
    final contactId = data['chat_contact_id']?.toString() ?? '';
    final contactName = data['chat_contact_name']?.toString() ?? '對方';
    final conversationId = data['chat_conversation_id']?.toString() ?? '';
    final focusMatchId = data['focus_match_id']?.toString() ?? '';
    final user = await _authService.getCurrentUser();
    if (user == null) return;
    final access = OnboardingAccessController.instance;
    if (access.enforcementActive &&
        (!access.normalNavigationAllowed || access.userId != user.$id)) {
      _pendingOnboardingNotification = Map<String, dynamic>.from(data);
      _pendingOnboardingUserId = user.$id;
      return;
    }
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    final previous = _activeContext;

    Widget? page;
    if (surface == NotificationSurface.pair.wireName && contactId.isNotEmpty) {
      page = ChatRoomPage(
        currentUserId: user.$id,
        otherUserId: contactId,
        otherUserName: contactName,
      );
    } else if (surface == NotificationSurface.mediatorPrivate.wireName &&
        contactId.isNotEmpty) {
      page = MediatorPrivateChatPage(
        currentUserId: user.$id,
        otherUserId: contactId,
        otherUserName: contactName,
      );
    } else if (surface == NotificationSurface.publicAyue.wireName) {
      page = publicAyueNotificationDestination(data, user.$id);
    }
    if (page == null) return;
    if (focusMatchId.isEmpty &&
        _activeContext?.surface.wireName == surface &&
        _activeContext?.conversationId == conversationId) {
      return;
    }
    await navigator.push<void>(MaterialPageRoute<void>(builder: (_) => page!));
    if (previous != null) {
      await activateChat(
        userId: previous.userId,
        surface: previous.surface,
        conversationId: previous.conversationId,
        otherUserId: previous.otherUserId,
      );
    }
  }

  /// Replays the latest notification tap only after the same account has
  /// passed the live onboarding completion gate.
  Future<void> replayPendingOnboardingNotification() async {
    final access = OnboardingAccessController.instance;
    final data = _pendingOnboardingNotification;
    if (!access.normalNavigationAllowed || data == null) return;
    if (_pendingOnboardingUserId != access.userId) {
      _pendingOnboardingNotification = null;
      _pendingOnboardingUserId = null;
      return;
    }
    _pendingOnboardingNotification = null;
    _pendingOnboardingUserId = null;
    await _handleNotificationTap(data);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _setVisible(state == AppLifecycleState.resumed);
  }

  void _handleWebVisibility(bool visible) {
    _setVisible(visible);
  }

  void _setVisible(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    if (_visible) {
      _startPresence();
    } else {
      _presenceTimer?.cancel();
      _presenceTimer = null;
      unawaited(_sendPresence());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _presenceTimer?.cancel();
    _tokenRefreshSubscription?.cancel();
    _messageSubscription?.cancel();
    _openedSubscription?.cancel();
    _webMessageSubscription?.cancel();
    _webClickSubscription?.cancel();
    _webVisibilitySubscription?.cancel();
    _notificationApi.dispose();
    super.dispose();
  }
}
