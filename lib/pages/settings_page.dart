import 'agent_quota_page.dart';
import 'about_app_page.dart';
import 'package:dating_app/theme/app_typography.dart';
import 'dart:async';

import '../widgets/cached_app_image.dart';
import '../widgets/avatar_image_picker.dart';
import 'dart:io';

import 'package:appwrite/models.dart' as models;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/post_model.dart';
import '../navigation/app_page_route.dart';
import '../services/auth_service.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/device_location_service.dart';
import '../services/matchmaking_api_service.dart';
import '../services/match_test_service.dart';
import '../services/post_service.dart';
import '../services/profile_post_list.dart';
import '../services/profile_form_validation.dart';
import '../widgets/post_refresh_notice.dart';
import '../services/notification_api_service.dart';
import '../services/push_notification_service.dart';
import '../services/app_voice/app_voice_interaction.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_preferences.dart';
import '../services/app_voice/app_voice_scope.dart';
import '../services/app_voice/app_voice_surface.dart';
import '../services/app_session.dart';
import '../services/main_tab_snapshot_cache.dart';
import '../theme/app_theme.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/app_onboarding_dialog.dart';
import '../widgets/post_detail_modal.dart';
import '../widgets/profile_post_grid.dart';
import 'create_post_page.dart';
import 'ayue_memory_page.dart';
import 'blocked_users_page.dart';
import 'calendar_settings_page.dart';
import 'login_page.dart';
import 'match_test_page.dart';
import 'voice_assistant_settings_page.dart';
import 'voice_script_page.dart';
import '../services/app_voice/app_voice_platform.dart';
import '../services/app_data_coordinator.dart';
import '../services/post_cache_repository.dart';
import '../services/profile_cache_repository.dart';

const List<String> _taiwanCities = [
  '台北市',
  '新北市',
  '桃園市',
  '台中市',
  '台南市',
  '高雄市',
  '基隆市',
  '新竹市',
  '嘉義市',
  '新竹縣',
  '苗栗縣',
  '彰化縣',
  '南投縣',
  '雲林縣',
  '嘉義縣',
  '屏東縣',
  '宜蘭縣',
  '花蓮縣',
  '台東縣',
  '澎湖縣',
  '金門縣',
  '連江縣',
];

class _SettingsPageSnapshot {
  const _SettingsPageSnapshot({
    required this.userData,
    required this.proactiveCareEnabled,
    required this.notificationPreferences,
    required this.pushHealth,
    required this.posts,
    required this.hasMorePosts,
    required this.postsLoaded,
  });

  final Map<String, dynamic>? userData;
  final bool proactiveCareEnabled;
  final NotificationPreferences notificationPreferences;
  final PushHealth pushHealth;
  final List<PostModel> posts;
  final bool hasMorePosts;
  final bool postsLoaded;
}

class SettingsPage extends StatefulWidget {
  final bool settingsTab;

  const SettingsPage({super.key, this.settingsTab = false});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    implements AppVoiceTargetScope {
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();
  final AyueV3ApiService _ayueV3Service = AyueV3ApiService();
  final PushNotificationService _pushService = PushNotificationService.instance;
  final DeviceLocationService _deviceLocationService =
      DeviceLocationService.instance;
  final int _sessionEpoch = AppSession.instance.epoch;
  final AppDataCoordinator _dataCoordinator = AppDataCoordinator.instance;
  StreamSubscription<ProfileUpdate>? _profileSubscription;
  StreamSubscription<PostUpdate>? _postSubscription;
  StreamSubscription<AppDataUpdate>? _dataSubscription;

  bool _isLoading = true;
  bool _isLoggingOut = false;
  bool _isSavingCare = false;
  bool _isSavingNotifications = false;
  Map<String, dynamic>? _userData;
  String? _userId;
  bool _proactiveCareEnabled = true;
  NotificationPreferences _notificationPreferences =
      const NotificationPreferences();
  PushHealth _pushHealth = const PushHealth(
    PushHealthStatus.permissionRequired,
    '尚未開啟通知',
  );

  void _showUsageGuide() {
    unawaited(showAppOnboardingDialog(context));
  }

  void _openVoiceAssistantSettings() {
    Navigator.push<void>(
      context,
      AppPageRoute<void>(
        builder: (_) => VoiceAssistantSettingsPage(
          proactiveCareEnabled: _proactiveCareEnabled,
        ),
      ),
    );
  }

  final PostService _postService = PostService();
  final ScrollController _postsScrollController = ScrollController();
  List<PostModel> _posts = [];
  bool _isLoadingPosts = true;
  bool _isRefreshingPosts = false;
  bool _postsRequestInFlight = false;
  bool _isLoadingMorePosts = false;
  bool _hasMorePosts = true;
  bool _postsLoadError = false;
  bool _wasPostsTabActive = false;
  static int _voiceSurfaceSequence = 0;
  late final String _voiceSurface = 'surface-${++_voiceSurfaceSequence}';
  int _voiceRevision = 0;
  String? _selectedPostRef;
  bool? _lastVoiceActive;

  @override
  bool get isCurrent =>
      mounted &&
      !widget.settingsTab &&
      AppSession.instance.userId == _userId &&
      TickerMode.of(context) &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  String _voicePostLabel(PostModel post, int index) {
    final caption = post.caption?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    if (caption.isEmpty) return '第${index + 1}篇貼文';
    final preview = caption.length > 80
        ? '${caption.substring(0, 80)}…'
        : caption;
    return '第${index + 1}篇：$preview';
  }

  List<AppVoiceTarget> _voicePostTargets() => [
    for (final (index, post) in _posts.indexed)
      AppVoiceTarget(
        key: post.id,
        kind: 'post',
        label: _voicePostLabel(post, index),
        localId: post.id,
        revision: _voiceRevision,
        actions: const ['post.open'],
      ).withRef('$_voiceSurface-$_voiceRevision-${index + 1}'),
  ];

  Map<String, dynamic> _voiceScreenContent() => <String, dynamic>{
    'kind': 'profile_posts',
    'content_permission': 'profile',
    'title': '個人貼文',
    'item_count': _posts.length,
    'truncated': _hasMorePosts,
    'items': [
      for (final (index, post) in _posts.take(20).indexed)
        <String, dynamic>{
          'title': _voicePostLabel(post, index),
          'summary': post.caption ?? '',
          'date': post.createdAt.toLocal().toIso8601String().split('T').first,
        },
    ],
  };

  @override
  AppVoicePageContext get voiceContext {
    final targets = _voicePostTargets();
    final selected = targets
        .where((target) => target.ref == _selectedPostRef)
        .firstOrNull;
    return AppVoicePageContext(
      scope: 'profile',
      revision: _voiceRevision,
      screen: <String, dynamic>{
        'surface_id': _voiceSurface,
        'ready': !_isLoading && !_isLoadingPosts && isCurrent,
        'items': [for (final target in targets) target.toJson()],
        'selected_ref': selected?.ref ?? '',
        'available_actions': const ['post.open', 'ui.target.select'],
        'truncated': _hasMorePosts,
        'content': _voiceScreenContent(),
      },
    );
  }

  @override
  AppVoiceTarget? resolveTarget(String ref) {
    if (!isCurrent || _isLoading || _isLoadingPosts) return null;
    return _voicePostTargets().where((target) => target.ref == ref).firstOrNull;
  }

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    if (action.baseRevision != _voiceRevision ||
        action.scope != voiceContext.scope) {
      return const AppVoiceActionResult.failure(
        '個人貼文清單已更新，請重新讀取目前畫面。',
        errorCode: 'stale_target',
      );
    }
    final target = resolveTarget(
      action.arguments['target_ref']?.toString() ?? '',
    );
    if (target == null) {
      return const AppVoiceActionResult.failure(
        '貼文項目已失效，請重新讀取目前畫面。',
        errorCode: 'stale_target',
      );
    }
    final post = _posts.where((item) => item.id == target.localId).firstOrNull;
    if (post == null) {
      return const AppVoiceActionResult.failure(
        '找不到這篇貼文，請重新讀取個人頁面。',
        errorCode: 'stale_target',
      );
    }
    if (action.intent == 'ui.target.select') {
      setState(() => _selectedPostRef = target.ref);
      AppVoiceScopeRegistry.instance.changed(this);
      return AppVoiceActionResult.success('已選取${target.label}。');
    }
    if (action.intent != 'post.open') {
      return const AppVoiceActionResult.failure('這個個人頁面操作目前不支援。');
    }
    unawaited(_openPostDetail(post));
    return AppVoiceActionResult.success('${target.label}已開啟。');
  }

  void _syncVoiceNavigationState() {
    if (widget.settingsTab) return;
    final active = TickerMode.of(context);
    if (_lastVoiceActive == active) return;
    _lastVoiceActive = active;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppVoiceScopeRegistry.instance.navigationChanged();
    });
  }

  void _sortPostsNewestFirst() {
    _posts = copyPostsNewestFirst(_posts);
  }

  @override
  void initState() {
    super.initState();
    _restoreSnapshot();
    _profileSubscription = AuthService.profileUpdates.listen(_onProfileUpdate);
    _postSubscription = PostCacheRepository.instance.updates.listen(
      _onPostUpdate,
    );
    _dataSubscription = _dataCoordinator.updates.listen(_onDataUpdate);
    AppVoiceSettingsSync.instance.addListener(_handleVoiceSettingsSync);
    _pushService.addListener(_onPushStateChanged);
    _deviceLocationService.addListener(_onDeviceLocationChanged);
    _loadUserData();
    _postsScrollController.addListener(_onPostsScroll);
    if (!widget.settingsTab) AppVoiceScopeRegistry.instance.register(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (!widget.settingsTab &&
        active &&
        !_wasPostsTabActive &&
        _userId != null &&
        !_isLoadingPosts) {
      // PageView keeps the profile tab alive. Re-entering it must still give
      // the post cache a chance to render and retry a previous failed read.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && TickerMode.valuesOf(context).enabled) {
          unawaited(_loadPosts());
        }
      });
    }
    _wasPostsTabActive = active;
  }

  void _restoreSnapshot() {
    final userId = AppSession.instance.userId;
    if (userId == null) return;
    final snapshot = MainTabSnapshotCache.instance.read<_SettingsPageSnapshot>(
      userId: userId,
      sessionEpoch: _sessionEpoch,
      slot: 'settings',
    );
    if (snapshot == null) return;
    _userId = userId;
    _userData = snapshot.userData == null
        ? null
        : Map<String, dynamic>.from(snapshot.userData!);
    _proactiveCareEnabled = snapshot.proactiveCareEnabled;
    _notificationPreferences = snapshot.notificationPreferences;
    _pushHealth = snapshot.pushHealth;
    _posts = List<PostModel>.of(snapshot.posts);
    _hasMorePosts = snapshot.hasMorePosts;
    _isLoading = false;
    _isLoadingPosts = !snapshot.postsLoaded;
    _postsLoadError = false;
  }

  void _rememberSnapshot() {
    final userId = _userId;
    if (userId == null ||
        _isLoading ||
        AppSession.instance.epoch != _sessionEpoch) {
      return;
    }
    MainTabSnapshotCache.instance.write<_SettingsPageSnapshot>(
      userId: userId,
      sessionEpoch: _sessionEpoch,
      slot: 'settings',
      value: _SettingsPageSnapshot(
        userData: _userData == null
            ? null
            : Map<String, dynamic>.from(_userData!),
        proactiveCareEnabled: _proactiveCareEnabled,
        notificationPreferences: _notificationPreferences,
        pushHealth: _pushHealth,
        posts: List<PostModel>.of(_posts),
        hasMorePosts: _hasMorePosts,
        postsLoaded: !_isLoadingPosts,
      ),
    );
  }

  void _handleVoiceSettingsSync() {
    if (mounted) unawaited(_loadUserData());
  }

  void _onDeviceLocationChanged() {
    if (mounted) setState(() {});
  }

  void _onProfileUpdate(ProfileUpdate update) {
    if (!mounted ||
        update.owner != AppSession.instance.userId ||
        update.epoch != _sessionEpoch ||
        update.userId != _userId) {
      return;
    }
    setState(() => _userData = Map<String, dynamic>.from(update.document.data));
    AppVoiceScopeRegistry.instance.changed(this);
    _rememberSnapshot();
  }

  void _onPostUpdate(PostUpdate update) {
    if (!mounted ||
        update.ownerId != AppSession.instance.userId ||
        AppSession.instance.epoch != _sessionEpoch ||
        update.subjectId != _userId) {
      return;
    }
    final snapshot = update.snapshot;
    if (snapshot == null) return;
    setState(() {
      _posts = List<PostModel>.of(snapshot.items);
      _sortPostsNewestFirst();
      _hasMorePosts = snapshot.hasMore;
      _isLoadingPosts = false;
      _postsLoadError = false;
      _voiceRevision++;
    });
    AppVoiceScopeRegistry.instance.changed(this);
    _rememberSnapshot();
  }

  void _onDataUpdate(AppDataUpdate update) {
    if (!mounted ||
        update.kind != AppDataKind.settings ||
        update.ownerId != AppSession.instance.userId ||
        update.sessionEpoch != _sessionEpoch) {
      return;
    }
    final userId = _userId;
    if (userId == null || update.ownerId != userId) return;
    final settings = _dataCoordinator.settingsFor(userId);
    if (settings == null) return;
    setState(() {
      _proactiveCareEnabled = settings.analysis.proactiveCareEnabled;
      _notificationPreferences = settings.notificationPreferences;
      _pushHealth = settings.pushHealth;
      _isLoading = false;
    });
    AppVoicePreferences.instance.updateRuntimeFeatureStatus(
      'proactive_care_enabled',
      _proactiveCareEnabled,
    );
    AppVoiceScopeRegistry.instance.changed(this);
    _rememberSnapshot();
  }

  void _onPushStateChanged() {
    if (!mounted) return;
    setState(() {
      _notificationPreferences = _pushService.preferences;
      _pushHealth = _pushService.health;
    });
    _rememberSnapshot();
  }

  Future<void> _loadPosts({bool forceRefresh = false}) async {
    if (_postsRequestInFlight) return;
    final userId = _userId ?? AppSession.instance.userId;
    if (userId == null || userId.isEmpty) return;

    _postsRequestInFlight = true;
    final hasVisiblePosts = _posts.isNotEmpty;
    if (mounted) {
      setState(() {
        // Keep a visible snapshot on screen while a background refresh runs.
        _isLoadingPosts = !hasVisiblePosts;
        _isRefreshingPosts = hasVisiblePosts;
        _postsLoadError = false;
      });
    }
    try {
      final page = await _postService.listPosts(
        userId: userId,
        limit: 12,
        forceRefresh: forceRefresh,
      );
      if (!mounted ||
          AppSession.instance.epoch != _sessionEpoch ||
          _userId != userId) {
        return;
      }
      setState(() {
        _posts = page.items;
        _sortPostsNewestFirst();
        _hasMorePosts = page.hasMore;
        _isLoadingPosts = false;
        _isRefreshingPosts = false;
        _postsLoadError = false;
        _voiceRevision++;
      });
      AppVoiceScopeRegistry.instance.changed(this);
      _rememberSnapshot();
    } catch (error) {
      debugPrint('Failed to load profile posts: $error');
      if (!mounted ||
          AppSession.instance.epoch != _sessionEpoch ||
          _userId != userId) {
        return;
      }
      setState(() {
        _isLoadingPosts = false;
        _isRefreshingPosts = false;
        // A previously rendered snapshot is still useful when the refresh
        // fails. The section below keeps it visible and offers a retry.
        _postsLoadError = true;
      });
      AppVoiceScopeRegistry.instance.changed(this);
    } finally {
      _postsRequestInFlight = false;
    }
  }

  Future<void> _loadMorePosts() async {
    if (_isLoadingMorePosts || !_hasMorePosts) return;
    setState(() => _isLoadingMorePosts = true);
    try {
      final page = await _postService.listPosts(
        userId: _userId ?? '',
        limit: 12,
        offset: _posts.length,
      );
      if (!mounted) return;
      setState(() {
        _posts.addAll(page.items);
        _sortPostsNewestFirst();
        _hasMorePosts = page.hasMore;
        _isLoadingMorePosts = false;
        _voiceRevision++;
      });
      AppVoiceScopeRegistry.instance.changed(this);
      _rememberSnapshot();
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMorePosts = false);
    }
  }

  void _onPostsScroll() {
    final position = _postsScrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200 &&
        !_isLoadingMorePosts &&
        !_postsRequestInFlight &&
        _hasMorePosts) {
      _loadMorePosts();
    }
  }

  Future<void> _loadUserData() async {
    try {
      final user = await _authService.getCurrentUser();
      if (user == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _userId = user.$id;
      unawaited(_deviceLocationService.bindUser(user.$id));
      final profileFuture = _authService
          .getUserProfile(user.$id)
          .then<Object?>((profile) => profile, onError: (Object _) => null);
      final settingsFuture = _dataCoordinator.loadSettings(
        user.$id,
        fetchAnalysis: () => _matchmakingService.getMatchingAnalysis(user.$id),
        fetchPreferences: () => _pushService.loadPreferences(notify: false),
        fetchPushHealth: () async {
          await _pushService.refreshHealth();
          return _pushService.health;
        },
      );

      // The settings-only tab can render its controls from service defaults or
      // a session snapshot immediately. Profile/posts continue loading without
      // blocking the entire screen.
      if (widget.settingsTab && _isLoading && mounted) {
        setState(() => _isLoading = false);
      }
      if (!widget.settingsTab) unawaited(_loadPosts());

      final profile = (await profileFuture) as models.Document?;
      if (!mounted || AppSession.instance.epoch != _sessionEpoch) return;
      setState(() {
        _userData = profile?.data ?? _userData;
        _isLoading = false;
      });
      AppVoiceScopeRegistry.instance.changed(this);
      _rememberSnapshot();

      SettingsSnapshot? settings;
      try {
        settings = await settingsFuture;
      } catch (_) {
        // Profile data is still useful when optional settings services fail.
      }
      if (!mounted || AppSession.instance.epoch != _sessionEpoch) return;
      if (settings != null) {
        setState(() {
          _proactiveCareEnabled = settings!.analysis.proactiveCareEnabled;
          _notificationPreferences = settings.notificationPreferences;
          _pushHealth = settings.pushHealth;
          _isLoading = false;
        });
        AppVoicePreferences.instance.updateRuntimeFeatureStatus(
          'proactive_care_enabled',
          _proactiveCareEnabled,
        );
      }
      AppVoiceScopeRegistry.instance.changed(this);
      _rememberSnapshot();
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String? _getPhotoId() {
    final photoId = _userData?['photo_id'];
    if (photoId == null || photoId.toString().isEmpty) return null;
    return photoId.toString();
  }

  Future<void> _logout() async {
    if (_isLoggingOut) return;
    setState(() => _isLoggingOut = true);
    final userId = _userId;
    if (userId != null) MainTabSnapshotCache.instance.clearUser(userId);
    final navigator = Navigator.of(context, rootNavigator: true);
    final progress = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 16),
              Text('正在登出…'),
            ],
          ),
        ),
      ),
    );
    unawaited(navigator.push(progress));
    try {
      // Start while the old account is still available to push cleanup.
      final pushCleanup = _pushService
          .unregisterCurrentUser()
          .timeout(const Duration(seconds: 3))
          .catchError((Object _) {});
      await _authService.logout(beforeRemote: pushCleanup);
    } finally {
      if (progress.isActive) navigator.removeRoute(progress);
      if (mounted) {
        setState(() => _isLoggingOut = false);
        navigator.pushAndRemoveUntil(
          AppPageRoute(builder: (_) => const LoginPage()),
          (route) => false,
        );
      }
    }
  }

  Future<void> _updateGlobalNotifications(bool enabled) async {
    if (_isSavingNotifications) return;
    setState(() => _isSavingNotifications = true);
    try {
      _notificationPreferences = await _pushService.setPreference(
        scope: 'global',
        enabled: enabled,
      );
      if (enabled && !_pushService.health.ready) {
        await _pushService.requestPermissionAndRegister();
      }
      if (!mounted) return;
      setState(() => _pushHealth = _pushService.health);
      _rememberSnapshot();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(enabled ? '訊息通知已開啟。' : '訊息通知已關閉。')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('通知設定更新失敗：$e')));
      }
    } finally {
      if (mounted) setState(() => _isSavingNotifications = false);
    }
  }

  Future<void> _repairNotifications() async {
    await _pushService.requestPermissionAndRegister();
    if (!mounted) return;
    setState(() => _pushHealth = _pushService.health);
    _rememberSnapshot();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(_pushService.health.detail)));
  }

  Future<void> _updateDeviceLocation(bool enabled) async {
    final userId = _userId;
    if (userId == null || _deviceLocationService.state.isBusy) return;
    final success = await _deviceLocationService.setEnabled(userId, enabled);
    if (!mounted) return;
    final state = _deviceLocationService.state;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success
              ? (enabled
                    ? '定位已開啟：${state.snapshot?.displayName ?? ''}'
                    : '已恢復手動所在地。')
              : state.message ?? '定位未能開啟，已繼續使用手動所在地。',
        ),
      ),
    );
  }

  Future<void> _updateProactiveCare(bool enabled) async {
    final userId = _userId;
    if (userId == null || _isSavingCare) return;
    final previous = _proactiveCareEnabled;
    setState(() {
      _proactiveCareEnabled = enabled;
      _isSavingCare = true;
    });
    try {
      await _ayueV3Service.updateSettings(
        userId: userId,
        proactiveCareEnabled: enabled,
      );
      AppVoicePreferences.instance.updateRuntimeFeatureStatus(
        'proactive_care_enabled',
        enabled,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(enabled ? '阿月會偶爾接著聊你的近況。' : '已暫停阿月主動關心。')),
        );
      }
      _rememberSnapshot();
    } catch (e) {
      if (mounted) {
        setState(() => _proactiveCareEnabled = previous);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('主動關心設定更新失敗：$e')));
      }
    } finally {
      if (mounted) setState(() => _isSavingCare = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncVoiceNavigationState();
    if (widget.settingsTab) {
      final page = _buildSettingsTab(context);
      final userId = _userId ?? AppSession.instance.userId;
      if (userId == null) return page;
      return AppVoiceSurface(
        ownerId: userId,
        scope: 'settings',
        ready: !_isLoading,
        actions: const <String>[
          'settings.open',
          'settings.set',
          'app.navigate',
          'safety.blocked_users_query',
        ],
        targets: const <AppVoiceTarget>[],
        screenContent: <String, dynamic>{
          'kind': 'settings',
          'content_permission': 'settings',
          'title': '設定',
          'item_count': 6,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'title': '定位',
              'status': _deviceLocationService.state.subtitle,
            },
            <String, dynamic>{'title': '訊息通知', 'status': _pushHealth.detail},
            <String, dynamic>{
              'title': '阿月主動關心',
              'status': _proactiveCareEnabled ? '已開啟' : '已關閉',
            },
            const <String, dynamic>{'title': '阿月語音助理'},
            const <String, dynamic>{'title': '封鎖名單'},
            const <String, dynamic>{'title': '關於 App'},
          ],
        },
        child: page,
      );
    }
    if (DreamyColors.isEtherealDrift(context)) return _buildDrift(context);
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: _isLoading
            ? const Center(child: TypingIndicator(label: '正在讀取你的設定'))
            : SafeArea(
                bottom: false,
                child: ListView(
                  physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 76, 16, 108),
                  children: [_buildProfileCard()],
                ),
              ),
      ),
    );
  }

  // Standalone settings tab in the bottom navigation: shows only the
  // settings group (and logout), no profile card.
  Widget _buildSettingsTab(BuildContext context) {
    if (DreamyColors.isEtherealDrift(context)) {
      if (_isLoading) {
        return Scaffold(
          backgroundColor: Colors.transparent,
          extendBodyBehindAppBar: true,
          body: DreamyBackground(
            child: const Center(child: TypingIndicator(label: '正在讀取你的設定')),
          ),
        );
      }
      return DriftSettingsPage(
        userData: _userData,
        userId: _userId,
        proactiveCareEnabled: _proactiveCareEnabled,
        isSavingCare: _isSavingCare,
        notificationPreferences: _notificationPreferences,
        pushHealth: _pushHealth,
        isSavingNotifications: _isSavingNotifications,
        onUpdateProactiveCare: _updateProactiveCare,
        onUpdateGlobalNotifications: _updateGlobalNotifications,
        onRepairNotifications: _repairNotifications,
        deviceLocationState: _deviceLocationService.state,
        onDeviceLocationChanged: _updateDeviceLocation,
        onProfileUpdated: _loadUserData,
        onLogout: _logout,
        onShowOnboarding: _showUsageGuide,
      ).buildTab(context);
    }
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: _isLoading
            ? const Center(child: TypingIndicator(label: '正在讀取你的設定'))
            : SafeArea(
                bottom: false,
                child: ListView(
                  physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 76, 16, 108),
                  children: [
                    _buildSettingsGroup(),
                    const SizedBox(height: 18),
                    _buildLogoutButton(),
                  ],
                ),
              ),
      ),
    );
  }

  // Ethereal Drift Profile layout (1:1 mockup, adapted to "my settings"):
  // full-bleed hero photo with floating name/location, edit/camera actions,
  // about me, posts grid, settings group as glass cards.
  Widget _buildDrift(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: _isLoading
            ? const Center(child: TypingIndicator(label: '正在讀取你的設定'))
            : ListView(
                controller: _postsScrollController,
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 108),
                children: [
                  _buildDriftHero(context),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: kDriftContainerPaddingMobile,
                      vertical: kDriftStackGapLg,
                    ),
                    child: _buildDriftAbout(context),
                  ),
                  const SizedBox(height: kDriftSectionMargin),
                  _buildPostsSection(context),
                ],
              ),
      ),
    );
  }

  Widget _buildDriftHero(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final photoId = _getPhotoId();
    final name = (_userData?['name']?.toString().isNotEmpty == true
        ? _userData!['name'].toString()
        : '還沒命名的你');
    final region = _userData?['region']?.toString().isNotEmpty == true
        ? _userData!['region'].toString()
        : '還沒選地區';
    return SizedBox(
      height: 310 + topPadding,
      child: Stack(
        children: [
          // Bleed photo (or gradient fallback).
          Positioned.fill(
            child: photoId == null
                ? Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          DreamyColors.primaryContainer(context),
                          DreamyColors.tertiaryContainer(context),
                        ],
                      ),
                    ),
                    child: const Icon(
                      Icons.person,
                      size: 80,
                      color: Colors.white,
                    ),
                  )
                : CachedAppImage(
                    id: photoId,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                  ),
          ),
          // Top scrim for status bar readability.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: topPadding + 60,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.45),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          // Bottom fade into background.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 150,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    DreamyColors.background(context).withValues(alpha: 0),
                    DreamyColors.background(context),
                  ],
                ),
              ),
            ),
          ),
          // Floating name + region.
          Positioned(
            left: kDriftContainerPaddingMobile,
            bottom: 12,
            right: kDriftContainerPaddingMobile,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    fontSize: AppFontSize.large,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.02,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    const Icon(
                      Icons.location_on,
                      color: kDriftPrimary,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      region,
                      style: TextStyle(
                        color: DreamyColors.textSubColor(context),
                        fontSize: AppFontSize.medium,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDriftAbout(BuildContext context) {
    final userinfo = _userData?['userinfo']?.toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'About Me',
          style: TextStyle(
            color: kDriftPrimary,
            fontSize: AppFontSize.large,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.01,
          ),
        ),
        const SizedBox(height: kDriftStackGapMd),
        Text(
          (userinfo != null && userinfo.isNotEmpty)
              ? userinfo
              : '再寫一點只有懂你的人才會懂的事。',
          style: TextStyle(
            color: DreamyColors.textPrimaryColor(context),
            fontSize: AppFontSize.medium,
            height: 1.55,
          ),
        ),
      ],
    );
  }

  Future<void> _openCreatePost() async {
    final name = (_userData?['name']?.toString().isNotEmpty == true
        ? _userData!['name'].toString()
        : '還沒命名的你');
    final photoId = _getPhotoId();
    await Navigator.push<bool>(
      context,
      AppPageRoute(
        builder: (context) => CreatePostPage(
          userId: _userId ?? '',
          userName: name,
          userPhotoId: photoId,
        ),
      ),
    );
    // PostService publishes the committed post through PostCacheRepository;
    // the subscription updates this page without a second list request.
  }

  Widget _buildPostsSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: kDriftContainerPaddingMobile,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                '動態貼文',
                style: TextStyle(
                  color: kDriftPrimary,
                  fontSize: AppFontSize.large,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.01,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isRefreshingPosts) ...[
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '更新中',
                      style: TextStyle(
                        color: DreamyColors.textSubColor(context),
                        fontSize: AppFontSize.small,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  AppVoiceInteractionAnchor(
                    anchorIds: const <String>[
                      'voice.destination.create_post',
                      'voice.intent.post.open_draft',
                      'voice.intent.post.select_recent_photos',
                    ],
                    child: DriftGlassCircleButton(
                      onTap: _openCreatePost,
                      icon: Icons.add_rounded,
                      size: 34,
                      filled: true,
                      iconColor: DreamyColors.textPrimaryColor(context),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: kDriftStackGapMd),
        if (_isLoadingPosts)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_posts.isEmpty && _postsLoadError)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kDriftContainerPaddingMobile,
            ),
            child: DreamyEmptyState(
              icon: Icons.wifi_off_rounded,
              title: '讀不到動態',
              message: '點一下重新載入',
              actionLabel: '重新載入',
              onAction: () => _loadPosts(forceRefresh: true),
            ),
          )
        else if (_posts.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: kDriftContainerPaddingMobile,
            ),
            child: DreamyEmptyState(
              icon: Icons.add_a_photo_outlined,
              title: '還沒有發布任何動態',
              message: '點擊上方 + 按鈕發布第一篇動態吧 ✨',
            ),
          )
        else
          _buildPostsGrid(context),
      ],
    );
  }

  Widget _buildPostsGrid(BuildContext context) {
    return Column(
      children: [
        if (_postsLoadError)
          PostRefreshNotice(
            onRetry: _postsRequestInFlight
                ? null
                : () => _loadPosts(forceRefresh: true),
          ),
        ProfilePostGrid(
          posts: _posts,
          onPostTap: _openPostDetail,
          voiceAnchorIdBuilder: (post) {
            final index = _posts.indexWhere((item) => item.id == post.id);
            return index < 0
                ? ''
                : '$_voiceSurface-$_voiceRevision-${index + 1}';
          },
        ),
        if (_isLoadingMorePosts)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _openPostDetail(PostModel post) async {
    await showPostDetailModal(
      context,
      post: post,
      isOwner: true,
      onDeleted: () {
        setState(() {
          _posts.removeWhere((p) => p.id == post.id);
          _voiceRevision++;
          _selectedPostRef = null;
        });
        AppVoiceScopeRegistry.instance.changed(this);
        _rememberSnapshot();
      },
      onUpdated: (updated) {
        if (!mounted) return;
        setState(() {
          final index = _posts.indexWhere((item) => item.id == updated.id);
          if (index >= 0) _posts[index] = updated;
          _sortPostsNewestFirst();
          _voiceRevision++;
        });
        AppVoiceScopeRegistry.instance.changed(this);
        _rememberSnapshot();
      },
      postService: _postService,
      profileLoader: (userId) => _authService.getUserProfile(userId),
    );
  }

  Widget _buildProfileCard() {
    return GlassCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          _buildMainProfileAvatar(),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _userData?['name']?.toString().isNotEmpty == true
                      ? _userData!['name'].toString()
                      : '還沒命名的你',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    VibeTag(
                      _userData?['region']?.toString().isNotEmpty == true
                          ? _userData!['region'].toString()
                          : '還沒選地區',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsGroup() {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return GlassCard(
      radius: 28,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          _settingTile(
            icon: Icons.person_outline,
            title: '編輯個人資料',
            subtitle: '讓 阿月看見更立體的你',
            voiceAnchorIds: const <String>['voice.profile.edit'],
            trailing: Icon(
              Icons.chevron_right,
              color: DreamyColors.textSubColor(context),
            ),
            onTap: () => Navigator.push(
              context,
              AppPageRoute(
                builder: (context) => ProfileEditPage(
                  userData: _userData,
                  userId: _userId,
                  onProfileUpdated: _loadUserData,
                ),
              ),
            ),
          ),
          _settingTile(
            icon: Icons.psychology_alt_outlined,
            title: '阿月記住的事',
            subtitle: '查看並撤銷不正確的長期偏好',
            voiceAnchorIds: const <String>['voice.profile.memory'],
            trailing: Icon(
              Icons.chevron_right,
              color: DreamyColors.textSubColor(context),
            ),
            onTap: _userId == null
                ? null
                : () => Navigator.push<void>(
                    context,
                    AppPageRoute(
                      builder: (_) => AyueMemoryPage(userId: _userId!),
                    ),
                  ),
          ),
          _settingTile(
            icon: Icons.calendar_month_outlined,
            title: '行事曆設定',
            subtitle: '阿月讀取權限與 Google 日曆',
            trailing: Icon(
              Icons.chevron_right,
              color: DreamyColors.textSubColor(context),
            ),
            onTap: _userId == null
                ? null
                : () => Navigator.push<void>(
                    context,
                    AppPageRoute(
                      builder: (_) => CalendarSettingsPage(userId: _userId!),
                    ),
                  ),
          ),
          _settingTile(
            icon: Icons.my_location_rounded,
            title: '定位',
            subtitle: _deviceLocationService.state.subtitle,
            trailing: AppVoiceInteractionAnchor(
              anchorIds: const <String>['voice.setting.location.enabled'],
              child: Switch(
                value: _deviceLocationService.state.enabled,
                onChanged:
                    _userId == null ||
                        _deviceLocationService.state.isBusy ||
                        !_deviceLocationService.state.isSupported
                    ? null
                    : _updateDeviceLocation,
                activeThumbColor: DreamyColors.brand(context),
              ),
            ),
          ),
          _settingTile(
            icon: Icons.notifications_outlined,
            title: '訊息通知',
            subtitle: _pushHealth.detail,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_notificationPreferences.globalEnabled &&
                    !_pushHealth.ready)
                  IconButton(
                    tooltip: '重新授權或註冊通知',
                    onPressed: _isSavingNotifications
                        ? null
                        : _repairNotifications,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                AppVoiceInteractionAnchor(
                  anchorIds: const <String>[
                    'voice.setting.notifications.global',
                  ],
                  child: Switch(
                    value: _notificationPreferences.globalEnabled,
                    onChanged: _isSavingNotifications
                        ? null
                        : _updateGlobalNotifications,
                    activeThumbColor: DreamyColors.brand(context),
                  ),
                ),
              ],
            ),
          ),
          _settingTile(
            icon: Icons.notifications_active_outlined,
            title: '阿月主動關心',
            subtitle: '偶爾接著聊你分享的近況',
            trailing: _isSavingCare
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : AppVoiceInteractionAnchor(
                    anchorIds: const <String>[
                      'voice.setting.ai.proactive_care',
                    ],
                    child: Switch(
                      value: _proactiveCareEnabled,
                      onChanged: _updateProactiveCare,
                      activeThumbColor: DreamyColors.brand(context),
                      activeTrackColor: DreamyColors.brand(
                        context,
                      ).withValues(alpha: 0.36),
                    ),
                  ),
          ),
          _settingTile(
            icon: Icons.auto_awesome_outlined,
            title: 'Agent額度',
            subtitle: '用量、剩餘額度與代碼',
            onTap: () => Navigator.push<void>(
              context,
              AppPageRoute<void>(builder: (_) => const AgentQuotaPage()),
            ),
          ),
          if (appVoicePlatformSupported())
            _settingTile(
              icon: Icons.record_voice_over_outlined,
              title: '阿月語音助理',
              subtitle: appVoiceWakeWordSupported()
                  ? '喊醒詞、功能權限、聲音與語言'
                  : '功能權限、聲音與語言',
              voiceAnchorIds: const <String>['voice.settings.voice'],
              trailing: Icon(
                Icons.chevron_right_rounded,
                color: DreamyColors.textSubColor(context),
              ),
              onTap: _openVoiceAssistantSettings,
            ),
          _settingTile(
            icon: Icons.smart_toy_outlined,
            title: '阿月戀愛顧問',
            subtitle: '保持開啟，讓推薦更有情緒脈絡',
            trailing: Switch(
              value: true,
              onChanged: (_) {},
              activeThumbColor: DreamyColors.brand(context),
              activeTrackColor: DreamyColors.brand(
                context,
              ).withValues(alpha: 0.36),
            ),
          ),
          _settingTile(
            icon: Icons.blur_on_outlined,
            title: '流體玻璃導覽列',
            subtitle: '啟用毛玻璃背景與果凍滑動效果',
            trailing: AppVoiceInteractionAnchor(
              anchorIds: const <String>['voice.setting.ui.liquid_glass'],
              child: Switch(
                value: themeProvider.enableLiquidGlass,
                onChanged: (value) {
                  themeProvider.setLiquidGlassEnabled(value);
                },
                activeThumbColor: DreamyColors.brand(context),
                activeTrackColor: DreamyColors.brand(
                  context,
                ).withValues(alpha: 0.36),
              ),
            ),
          ),
          if (DreamyColors.isEtherealDrift(context))
            _settingTile(
              icon: Icons.dark_mode_outlined,
              title: '深色模式',
              subtitle: themeProvider.otterDarkMode
                  ? '深夜療癒（Midnight Navy）'
                  : '日間水彩（暖米色）',
              trailing: AppVoiceInteractionAnchor(
                anchorIds: const <String>['voice.setting.ui.dark_mode'],
                child: Switch(
                  value: themeProvider.otterDarkMode,
                  onChanged: (value) {
                    themeProvider.setOtterDarkMode(value);
                  },
                  activeThumbColor: DreamyColors.brand(context),
                  activeTrackColor: DreamyColors.brand(
                    context,
                  ).withValues(alpha: 0.36),
                ),
              ),
            ),
          if (isMatchTestAccountId(_userId))
            _settingTile(
              icon: Icons.science_outlined,
              title: '測試工具',
              subtitle: '查看配對對照表與測試帳號',
              trailing: Icon(
                Icons.chevron_right,
                color: DreamyColors.textSubColor(context),
              ),
              onTap: () => Navigator.push<void>(
                context,
                AppPageRoute(builder: (_) => MatchTestPage(userId: _userId!)),
              ),
            ),
          _settingTile(
            icon: Icons.block_outlined,
            title: '封鎖名單',
            subtitle: '查看並解除封鎖的使用者',
            trailing: Icon(
              Icons.chevron_right,
              color: DreamyColors.textSubColor(context),
            ),
            onTap: _userId == null
                ? null
                : () => Navigator.push<void>(
                    context,
                    AppPageRoute(
                      builder: (_) => BlockedUsersPage(userId: _userId!),
                    ),
                  ),
          ),
          _settingTile(
            icon: Icons.help_outline,
            title: '使用說明',
            subtitle: '了解怎麼聊天、看牽線邀請與約會卡位置',
            trailing: Icon(
              Icons.chevron_right,
              color: DreamyColors.textSubColor(context),
            ),
            onTap: _showUsageGuide,
          ),
          _settingTile(
            icon: Icons.info_outline,
            title: '關於 App',
            subtitle: '認識阿月能陪你做什麼',
            trailing: Icon(
              Icons.chevron_right,
              color: DreamyColors.textSubColor(context),
            ),
            onTap: () => Navigator.push<void>(
              context,
              AppPageRoute<void>(builder: (_) => const AboutAppPage()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingTile({
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? trailing,
    VoidCallback? onTap,
    List<String> voiceAnchorIds = const <String>[],
  }) {
    final tile = PressableScale(
      onTap: onTap,
      pressedScale: 0.98,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).cardTheme.color,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          children: [
            GlowAvatar(
              size: 38,
              fallbackIcon: icon,
              glowColor: DreamyColors.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 3),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
    return voiceAnchorIds.isEmpty
        ? tile
        : AppVoiceInteractionAnchor(anchorIds: voiceAnchorIds, child: tile);
  }

  Widget _buildLogoutButton() {
    return Center(
      child: PressableScale(
        onTap: _logout,
        pressedScale: 0.96,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 28),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9999),
            color: const Color(0xFFFF9BAE).withValues(alpha: 0.12),
            border: Border.all(
              color: const Color(0xFFFF9BAE).withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.logout, size: 18, color: Color(0xFFFF9BAE)),
              SizedBox(width: 8),
              Text(
                '登出',
                style: TextStyle(
                  color: Color(0xFFFF9BAE),
                  fontSize: AppFontSize.medium,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMainProfileAvatar() {
    final photoId = _getPhotoId();
    if (photoId == null) {
      return const GlowAvatar(
        size: 92,
        fallbackIcon: Icons.person,
        useOtterMascot: false,
      );
    }
    return GlowAvatar(
      size: 92,
      image: AppImageProvider(photoId),
      useOtterMascot: false,
    );
  }

  @override
  void dispose() {
    if (!widget.settingsTab) AppVoiceScopeRegistry.instance.unregister(this);
    _profileSubscription?.cancel();
    _postSubscription?.cancel();
    _dataSubscription?.cancel();
    AppVoiceSettingsSync.instance.removeListener(_handleVoiceSettingsSync);
    _pushService.removeListener(_onPushStateChanged);
    _deviceLocationService.removeListener(_onDeviceLocationChanged);
    _matchmakingService.dispose();
    _ayueV3Service.dispose();
    _postsScrollController.removeListener(_onPostsScroll);
    _postsScrollController.dispose();
    super.dispose();
  }
}

class ProfileEditPage extends StatefulWidget {
  final Map<String, dynamic>? userData;
  final String? userId;
  final VoidCallback onProfileUpdated;
  final Map<String, dynamic> initialVoicePatch;

  const ProfileEditPage({
    super.key,
    this.userData,
    this.userId,
    required this.onProfileUpdated,
    this.initialVoicePatch = const <String, dynamic>{},
  });

  @override
  State<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<ProfileEditPage>
    implements AppVoicePageScope {
  final _formKey = GlobalKey<FormState>();
  final _nameFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _ageFocus = FocusNode();
  bool _allowLeave = false;
  bool _confirmingLeave = false;
  String _initialCity = '';
  String _initialDistrict = '';
  final AuthService _authService = AuthService();
  final AyueV3ApiService _ayueV3Service = AyueV3ApiService();
  final DeviceLocationService _deviceLocationService =
      DeviceLocationService.instance;
  bool _isLoading = false;
  bool _isLoadingLocation = true;
  bool _locationLoaded = false;
  String? _locationLoadError;
  File? _newProfileImage;
  Uint8List? _newProfileImageBytes;

  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _ageController;
  late final TextEditingController _userinfoController;
  late final TextEditingController _locationCityController;
  late final TextEditingController _locationDistrictController;
  String? _selectedRegion;
  int _voiceRevision = 0;
  bool _applyingVoicePatch = false;
  late final Future<void> _voiceInitialization;
  final Set<String> _voiceFields = <String>{};
  final GlobalKey _nameVoiceKey = GlobalKey();
  final GlobalKey _phoneVoiceKey = GlobalKey();
  final GlobalKey _ageVoiceKey = GlobalKey();
  final GlobalKey _userinfoVoiceKey = GlobalKey();

  bool get _hasUnsavedChanges =>
      _nameController.text != (widget.userData?['name'] ?? '') ||
      _phoneController.text != (widget.userData?['phone'] ?? '') ||
      _ageController.text != (widget.userData?['age']?.toString() ?? '') ||
      _userinfoController.text != (widget.userData?['userinfo'] ?? '') ||
      _selectedRegion != widget.userData?['region'] ||
      _locationCityController.text != _initialCity ||
      _locationDistrictController.text != _initialDistrict ||
      _newProfileImage != null ||
      _newProfileImageBytes != null;

  Future<void> _confirmLeave() async {
    if (_confirmingLeave || _isLoading) return;
    _confirmingLeave = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('要放棄尚未儲存的修改嗎？'),
        content: const Text('你修改的個人資料還沒有儲存。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('放棄修改'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('繼續編輯'),
          ),
        ],
      ),
    );
    _confirmingLeave = false;
    if (!mounted || discard != true) return;
    setState(() => _allowLeave = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context);
  }

  @override
  AppVoicePageContext get voiceContext =>
      AppVoicePageContext(scope: 'profile', revision: _voiceRevision);

  @override
  void initState() {
    super.initState();
    _deviceLocationService.addListener(_onDeviceLocationChanged);
    _nameController = TextEditingController(
      text: widget.userData?['name'] ?? '',
    );
    _phoneController = TextEditingController(
      text: widget.userData?['phone'] ?? '',
    );
    _ageController = TextEditingController(
      text: widget.userData?['age']?.toString() ?? '',
    );
    _userinfoController = TextEditingController(
      text: widget.userData?['userinfo'] ?? '',
    );
    _locationCityController = TextEditingController();
    _locationDistrictController = TextEditingController();
    _selectedRegion = widget.userData?['region'];
    for (final controller in <TextEditingController>[
      _nameController,
      _phoneController,
      _ageController,
      _userinfoController,
      _locationCityController,
      _locationDistrictController,
    ]) {
      controller.addListener(_noteProfileManualEdit);
    }
    AppVoiceScopeRegistry.instance.register(this);
    _voiceInitialization = _initializeVoiceProfile();
    unawaited(_voiceInitialization);
  }

  Future<void> _initializeVoiceProfile() async {
    await _loadProfileLocation();
    if (!mounted || widget.initialVoicePatch.isEmpty) return;
    await _applyVoiceProfilePatch(widget.initialVoicePatch);
  }

  void _noteProfileManualEdit() {
    if (_applyingVoicePatch) return;
    _voiceRevision++;
    if (mounted) {
      setState(_voiceFields.clear);
    }
    AppVoiceScopeRegistry.instance.changed(this);
  }

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    if (action.baseRevision != _voiceRevision) {
      return const AppVoiceActionResult.failure('個人資料剛剛有變更，請重新提出操作。');
    }
    if (action.intent == 'profile.patch') {
      final changes = action.arguments['changes'];
      if (changes is Map &&
          (changes.containsKey('city') || changes.containsKey('district'))) {
        await _voiceInitialization;
      }
      if (!mounted) {
        return const AppVoiceActionResult.failure('個人資料頁已關閉，沒有套用草稿。');
      }
      if (changes is! Map) {
        return const AppVoiceActionResult.failure('沒有可套用的個人資料。');
      }
      await _applyVoiceProfilePatch(Map<String, dynamic>.from(changes));
      return const AppVoiceActionResult.success('個人資料語音草稿已更新。');
    }
    if (action.intent == 'profile.request_commit') {
      final saved = await _saveProfile();
      return saved
          ? const AppVoiceActionResult.success('個人資料已更新。')
          : const AppVoiceActionResult.failure('個人資料沒有儲存，原本畫面仍然保留。');
    }
    return const AppVoiceActionResult.failure('這個個人資料操作目前不支援。');
  }

  Future<void> _applyVoiceProfilePatch(Map<String, dynamic> changes) async {
    final fields =
        <
          ({
            String name,
            TextEditingController controller,
            String value,
            GlobalKey? key,
          })
        >[];

    void collect(
      String name,
      TextEditingController controller,
      Object? value, {
      GlobalKey? key,
    }) {
      final text = value?.toString().trim() ?? '';
      if (text.isNotEmpty) {
        fields.add((name: name, controller: controller, value: text, key: key));
      }
    }

    if (changes.containsKey('name')) {
      collect('name', _nameController, changes['name'], key: _nameVoiceKey);
    }
    if (changes.containsKey('phone')) {
      final phone = changes['phone']?.toString() ?? '';
      if (RegExp(r'^09\d{8}$').hasMatch(phone)) {
        collect('phone', _phoneController, phone, key: _phoneVoiceKey);
      }
    }
    if (changes.containsKey('age')) {
      final age = int.tryParse(changes['age']?.toString() ?? '');
      if (age != null && age >= 18 && age <= 120) {
        collect('age', _ageController, age, key: _ageVoiceKey);
      }
    }
    if (changes.containsKey('userinfo')) {
      collect(
        'userinfo',
        _userinfoController,
        changes['userinfo'],
        key: _userinfoVoiceKey,
      );
    }
    if (!_deviceLocationService.state.enabled) {
      if (changes.containsKey('city')) {
        collect('city', _locationCityController, changes['city']);
      }
      if (changes.containsKey('district')) {
        collect('district', _locationDistrictController, changes['district']);
      }
    }

    final applied = <String>{};
    _applyingVoicePatch = true;
    try {
      for (final field in fields) {
        if (!mounted) return;
        final target = field.key?.currentContext;
        if (target != null && target.mounted) {
          await Scrollable.ensureVisible(target, alignment: .25);
        }
        if (!mounted) return;
        await AppVoiceInteractionController.instance.typeText(
          field.controller,
          field.value,
          anchorIds: <String>['voice.profile.${field.name}'],
        );
        applied.add(field.name);
      }
      final region = changes['region']?.toString();
      if (region != null && _taiwanCities.contains(region)) {
        await AppVoiceInteractionController.instance.animateTap(
          anchorIds: const <String>['voice.profile.region'],
        );
        _selectedRegion = region;
        applied.add('region');
      }
      if (mounted && applied.isNotEmpty) {
        setState(() {
          _voiceRevision++;
          _voiceFields
            ..clear()
            ..addAll(applied);
        });
      }
    } finally {
      _applyingVoicePatch = false;
    }
    if (mounted) AppVoiceScopeRegistry.instance.changed(this);
  }

  void _onDeviceLocationChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadProfileLocation() async {
    final userId = widget.userId;
    if (userId == null) {
      if (mounted) setState(() => _isLoadingLocation = false);
      return;
    }
    if (mounted) {
      setState(() {
        _isLoadingLocation = true;
        _locationLoadError = null;
      });
    }
    try {
      final location = await _ayueV3Service.getProfileLocation(userId);
      if (!mounted) return;
      _applyingVoicePatch = true;
      _initialCity = location.city;
      _initialDistrict = location.district;
      _locationCityController.text = location.city;
      _locationDistrictController.text = location.district;
      _applyingVoicePatch = false;
      setState(() {
        _locationLoaded = true;
        _isLoadingLocation = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locationLoaded = false;
        _isLoadingLocation = false;
        _locationLoadError = '目前無法讀取所在地，其他個人資料仍可正常儲存。';
      });
    }
  }

  Future<void> _pickImage() async {
    final pickedFile = await pickAvatarImage(context);

    if (pickedFile != null && mounted) {
      if (kIsWeb) {
        final bytes = await pickedFile.readAsBytes();
        if (!mounted) return;
        setState(() {
          _newProfileImageBytes = bytes;
          _voiceRevision++;
        });
      } else {
        setState(() {
          _newProfileImage = File(pickedFile.path);
          _voiceRevision++;
        });
      }
      AppVoiceScopeRegistry.instance.changed(this);
    }
  }

  Future<bool> _saveProfile() async {
    if (_isLoading || widget.userId == null) return false;
    if (!(_formKey.currentState?.validate() ?? false)) {
      final fields = [
        (
          _nameController,
          _nameFocus,
          ProfileFormValidation.name,
          _nameVoiceKey,
        ),
        (
          _phoneController,
          _phoneFocus,
          ProfileFormValidation.phone,
          _phoneVoiceKey,
        ),
        (_ageController, _ageFocus, ProfileFormValidation.age, _ageVoiceKey),
      ];
      for (final (controller, focus, validator, key) in fields) {
        if (validator(controller.text) == null) continue;
        focus.requestFocus();
        final target = key.currentContext;
        if (target != null) {
          await Scrollable.ensureVisible(target, alignment: .2);
        }
        break;
      }
      return false;
    }
    if (mounted) setState(() => _isLoading = true);

    try {
      if (_locationLoaded && !_deviceLocationService.state.enabled) {
        await _ayueV3Service.updateProfileLocation(
          userId: widget.userId!,
          city: _locationCityController.text.trim(),
          district: _locationDistrictController.text.trim(),
        );
      }
      String? photoId = widget.userData?['photo_id'];
      final newProfileImageBytes = _newProfileImageBytes;
      if (_newProfileImage != null || newProfileImageBytes != null) {
        final file = kIsWeb
            ? await _authService.uploadProfilePhotoBytes(
                widget.userId!,
                newProfileImageBytes!,
                filename: 'profile_${widget.userId}.jpg',
              )
            : await _authService.uploadProfilePhoto(
                widget.userId!,
                _newProfileImage!.path,
              );
        photoId = file.$id;
      }

      final profileData = <String, dynamic>{
        'name': _nameController.text.trim(),
        'phone': _phoneController.text.trim(),
        'age': int.parse(_ageController.text.trim()),
        'region': _selectedRegion ?? widget.userData?['region'],
        'photo_id': photoId,
        'userinfo': _userinfoController.text.trim(),
      };
      await _authService.updateUserProfile(
        userId: widget.userId!,
        data: profileData,
      );
      await _ayueV3Service.syncProfileToMongo(
        userId: widget.userId!,
        data: profileData,
      );

      if (mounted) {
        widget.onProfileUpdated();
        final messenger = ScaffoldMessenger.of(context);
        setState(() => _allowLeave = true);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return true;
        Navigator.pop(context);
        messenger.showSnackBar(const SnackBar(content: Text('個人資料已更新。')));
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('更新失敗：$e')));
      }
      return false;
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _allowLeave || (!_isLoading && !_hasUnsavedChanges),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_confirmLeave());
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        extendBodyBehindAppBar: true,
        appBar: AppBar(title: const Text('編輯個人資料')),
        body: DreamyBackground(
          child: SafeArea(
            child: Stack(
              children: [
                AbsorbPointer(
                  absorbing: _isLoading,
                  child: Form(
                    key: _formKey,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    child: ListView(
                      physics: const ClampingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 48, 16, 104),
                      children: [
                        Center(
                          child: Stack(
                            children: [
                              PressableScale(
                                onTap: _pickImage,
                                child: _buildEditableAvatar(),
                              ),
                              Positioned(
                                bottom: 0,
                                right: 0,
                                child: GlowButton(
                                  onPressed: _pickImage,
                                  height: 44,
                                  radius: 22,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: const Icon(Icons.camera_alt, size: 20),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        GlassCard(
                          radius: 28,
                          child: Column(
                            children: [
                              AppVoiceInteractionAnchor(
                                anchorIds: const <String>['voice.profile.name'],
                                textController: _nameController,
                                child: AnimatedInputField(
                                  key: _nameVoiceKey,
                                  controller: _nameController,
                                  focusNode: _nameFocus,
                                  validator: ProfileFormValidation.name,
                                  label: '暱稱',
                                  prefixIcon: Icons.person_outline,
                                  borderColor: _voiceFields.contains('name')
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                  fillColor: _voiceFields.contains('name')
                                      ? Theme.of(context).colorScheme.primary
                                            .withValues(alpha: 0.08)
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 16),
                              AppVoiceInteractionAnchor(
                                anchorIds: const <String>[
                                  'voice.profile.phone',
                                ],
                                textController: _phoneController,
                                child: AnimatedInputField(
                                  key: _phoneVoiceKey,
                                  controller: _phoneController,
                                  focusNode: _phoneFocus,
                                  validator: ProfileFormValidation.phone,
                                  label: '電話',
                                  prefixIcon: Icons.phone_outlined,
                                  keyboardType: TextInputType.phone,
                                  borderColor: _voiceFields.contains('phone')
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                  fillColor: _voiceFields.contains('phone')
                                      ? Theme.of(context).colorScheme.primary
                                            .withValues(alpha: 0.08)
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 16),
                              AppVoiceInteractionAnchor(
                                anchorIds: const <String>['voice.profile.age'],
                                textController: _ageController,
                                child: AnimatedInputField(
                                  key: _ageVoiceKey,
                                  controller: _ageController,
                                  focusNode: _ageFocus,
                                  validator: ProfileFormValidation.age,
                                  label: '年齡',
                                  prefixIcon: Icons.cake_outlined,
                                  keyboardType: TextInputType.number,
                                  borderColor: _voiceFields.contains('age')
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                  fillColor: _voiceFields.contains('age')
                                      ? Theme.of(context).colorScheme.primary
                                            .withValues(alpha: 0.08)
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 16),
                              AppVoiceInteractionAnchor(
                                anchorIds: const <String>[
                                  'voice.profile.region',
                                ],
                                child: _buildRegionDropdown(),
                              ),
                              const SizedBox(height: 16),
                              _buildProfileLocationEditor(),
                              const SizedBox(height: 16),
                              AppVoiceInteractionAnchor(
                                anchorIds: const <String>[
                                  'voice.profile.userinfo',
                                ],
                                textController: _userinfoController,
                                child: AnimatedInputField(
                                  key: _userinfoVoiceKey,
                                  controller: _userinfoController,
                                  label: '自介',
                                  hint: '寫一點只有懂你的人才會懂的事',
                                  prefixIcon: Icons.description_outlined,
                                  maxLines: 5,
                                  maxLength: 500,
                                  borderColor: _voiceFields.contains('userinfo')
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                  fillColor: _voiceFields.contains('userinfo')
                                      ? Theme.of(context).colorScheme.primary
                                            .withValues(alpha: 0.08)
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 12,
                  child: SafeArea(
                    top: false,
                    child: GlowButton(
                      onPressed: _isLoading ? null : _saveProfile,
                      child: _isLoading
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: DreamyColors.brandForeground(context),
                              ),
                            )
                          : const Text('儲存更新'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEditableAvatar() {
    final newProfileImageBytes = _newProfileImageBytes;
    if (_newProfileImage != null || newProfileImageBytes != null) {
      return GlowAvatar(
        size: 124,
        useOtterMascot: false,
        child: kIsWeb
            ? Image.memory(newProfileImageBytes!, fit: BoxFit.cover)
            : Image.file(_newProfileImage!, fit: BoxFit.cover),
      );
    }
    final photoId = widget.userData?['photo_id'];
    if (photoId == null || photoId.toString().isEmpty) {
      return const GlowAvatar(
        size: 124,
        fallbackIcon: Icons.person,
        useOtterMascot: false,
      );
    }
    return GlowAvatar(
      size: 124,
      image: AppImageProvider(photoId.toString()),
      useOtterMascot: false,
    );
  }

  Widget _buildRegionDropdown() {
    return FormField<String>(
      initialValue: _selectedRegion,
      validator: (_) => _selectedRegion == null ? '請選擇地區' : null,
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OtterDropdownField<String>(
            value: _selectedRegion,
            labelText: '地區',
            prefixIcon: Icons.location_on_outlined,
            hintText: '請選擇地區',
            items: _taiwanCities
                .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                .toList(),
            onChanged: (v) {
              field.didChange(v);
              setState(() {
                _selectedRegion = v;
                _voiceFields.clear();
                _voiceRevision++;
              });
              AppVoiceScopeRegistry.instance.changed(this);
            },
          ),
          if (field.errorText != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                field.errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProfileLocationEditor() {
    final deviceState = _deviceLocationService.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '所在地（僅用於附近資訊查詢）',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontSize: AppFontSize.medium,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          deviceState.enabled
              ? '顯示到道路、不包含門牌；精確座標只用於當次附近查詢。'
              : '只儲存城市與行政區，不需要填寫詳細地址。',
          style: TextStyle(
            fontSize: AppFontSize.small,
            color: DreamyColors.textSubColor(context),
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        if (deviceState.enabled) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: DreamyColors.surface2(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: DreamyColors.border(context)),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.my_location_rounded,
                  color: DreamyColors.brand(context),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    deviceState.snapshot?.displayName ?? '正在取得目前位置…',
                    style: TextStyle(
                      color: DreamyColors.textPrimaryColor(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (deviceState.isBusy)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '定位開啟時不會覆寫你原本手動設定的所在地。',
            style: TextStyle(
              color: DreamyColors.textSubColor(context),
              fontSize: AppFontSize.small,
            ),
          ),
        ] else if (_isLoadingLocation)
          const Center(child: CircularProgressIndicator())
        else if (_locationLoadError != null) ...[
          Text(
            _locationLoadError!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _loadProfileLocation,
            icon: const Icon(Icons.refresh),
            label: const Text('重新讀取所在地'),
          ),
        ] else ...[
          AppVoiceInteractionAnchor(
            anchorIds: const <String>['voice.profile.city'],
            textController: _locationCityController,
            child: AnimatedInputField(
              controller: _locationCityController,
              label: '城市／縣市',
              hint: '例如：高雄市',
              prefixIcon: Icons.location_city_outlined,
              maxLength: 20,
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          AppVoiceInteractionAnchor(
            anchorIds: const <String>['voice.profile.district'],
            textController: _locationDistrictController,
            child: AnimatedInputField(
              controller: _locationDistrictController,
              label: '行政區',
              hint: '例如：鹽埕區',
              prefixIcon: Icons.place_outlined,
              maxLength: 20,
              counterText: '',
            ),
          ),
        ],
      ],
    );
  }

  @override
  void dispose() {
    AppVoiceScopeRegistry.instance.unregister(this);
    _deviceLocationService.removeListener(_onDeviceLocationChanged);
    for (final controller in <TextEditingController>[
      _nameController,
      _phoneController,
      _ageController,
      _userinfoController,
      _locationCityController,
      _locationDistrictController,
    ]) {
      controller.removeListener(_noteProfileManualEdit);
    }
    _nameController.dispose();
    _nameFocus.dispose();
    _phoneFocus.dispose();
    _ageFocus.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    _userinfoController.dispose();
    _locationCityController.dispose();
    _locationDistrictController.dispose();
    _ayueV3Service.dispose();
    super.dispose();
  }
}

class ThemeSelectionPage extends StatelessWidget {
  const ThemeSelectionPage({super.key});

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('選擇主題')),
      body: DreamyBackground(
        child: SafeArea(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 76, 16, 28),
            itemCount: ThemeType.values.length,
            itemBuilder: (context, index) {
              final type = ThemeType.values[index];
              final isSelected = themeProvider.currentTheme == type;
              final themeName = themeNames[type] ?? '主題';

              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: GlassCard(
                    radius: 28,
                    border: Border.all(
                      color: isSelected
                          ? Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: 0.55)
                          : Theme.of(
                              context,
                            ).colorScheme.onSurface.withValues(alpha: 0.12),
                      width: isSelected ? 1.6 : 1,
                    ),
                    onTap: () => themeProvider.setTheme(type),
                    child: Row(
                      children: [
                        Container(
                          width: 96,
                          height: 74,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: Theme.of(context).colorScheme.surface,
                          ),
                          child: Icon(
                            AppTheme.getThemeIcon(type),
                            color: Theme.of(context).colorScheme.primary,
                            size: 34,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                themeName,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _getThemeDescription(type),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          Icon(
                            Icons.check_circle,
                            color: Theme.of(context).colorScheme.primary,
                            size: 30,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  String _getThemeDescription(ThemeType type) {
    switch (type) {
      case ThemeType.dark:
        return '黑底、淺色文字與奶油黃重點，適合深夜使用。';
      case ThemeType.light:
        return '白底、淺灰卡片與黑色文字，保留奶油黃品牌重點。';
      case ThemeType.nightBlue:
        return '深藍黑底、藍色重點與 GitHub 風格細框線。';
      case ThemeType.retroAyue:
        return '米白點陣、蜜桃描邊與像素復古字體。';
      case ThemeType.etherealDrift:
        return '天空藍 Glassmorphism、Plus Jakarta Sans、pill 形狀與 tonal diffusion 層次。';
    }
  }
}

class DriftSettingsPage extends StatelessWidget {
  final Map<String, dynamic>? userData;
  final String? userId;
  final bool proactiveCareEnabled;
  final bool isSavingCare;
  final NotificationPreferences notificationPreferences;
  final PushHealth pushHealth;
  final bool isSavingNotifications;
  final ValueChanged<bool> onUpdateProactiveCare;
  final ValueChanged<bool> onUpdateGlobalNotifications;
  final VoidCallback onRepairNotifications;
  final DeviceLocationState deviceLocationState;
  final ValueChanged<bool> onDeviceLocationChanged;
  final VoidCallback onProfileUpdated;
  final VoidCallback onLogout;
  final VoidCallback onShowOnboarding;

  const DriftSettingsPage({
    super.key,
    required this.userData,
    required this.userId,
    required this.proactiveCareEnabled,
    required this.isSavingCare,
    required this.notificationPreferences,
    required this.pushHealth,
    required this.isSavingNotifications,
    required this.onUpdateProactiveCare,
    required this.onUpdateGlobalNotifications,
    required this.onRepairNotifications,
    required this.deviceLocationState,
    required this.onDeviceLocationChanged,
    required this.onProfileUpdated,
    required this.onLogout,
    required this.onShowOnboarding,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          child: ListView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              kDriftContainerPaddingMobile,
              16,
              kDriftContainerPaddingMobile,
              40,
            ),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  DriftGlassCircleButton(
                    onTap: () => Navigator.pop(context),
                    icon: Icons.arrow_back_rounded,
                    size: 40,
                    iconColor: DreamyColors.textPrimaryColor(context),
                  ),
                  _buildDriftTitle(context),
                  const SizedBox(width: 40),
                ],
              ),
              const SizedBox(height: kDriftStackGapLg),
              _buildSettingsCard(context),
              const SizedBox(height: kDriftStackGapLg),
              _buildLogoutCard(context, popFirst: true),
            ],
          ),
        ),
      ),
    );
  }

  // Settings as a bottom-nav tab: centered title, no back button, extra
  // bottom padding so the floating nav bar never covers the logout button.
  Widget buildTab(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          child: ListView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              kDriftContainerPaddingMobile,
              16,
              kDriftContainerPaddingMobile,
              112,
            ),
            children: [
              Center(child: _buildDriftTitle(context)),
              const SizedBox(height: kDriftStackGapLg),
              _buildSettingsCard(context),
              const SizedBox(height: kDriftStackGapLg),
              _buildLogoutCard(context, popFirst: false),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDriftTitle(BuildContext context) {
    return const AyueVoiceScriptEntryTitle();
  }

  Widget _buildLogoutCard(BuildContext context, {bool popFirst = false}) {
    final tokens = OtterTokens.of(context);
    final shape = BorderRadius.circular(kDriftRadiusFull);
    // Gentle warm red-coral tint that harmonizes with Otter surfaces
    final subtleErrorBg = tokens.isDark
        ? const Color(0xFF381E24) // Soft dark burgundy
        : const Color(0xFFFFE8E8); // Soft warm blush
    final subtleErrorBorder = tokens.isDark
        ? const Color(0xFF7A3E45) // Subtle berry border
        : const Color(0xFFE5B0B4); // Gentle blush border
    final subtleErrorText = tokens.isDark
        ? const Color(0xFFE5989B) // Soft rose text
        : const Color(0xFFC45A4E); // Warm rose text

    return PressableScale(
      onTap: () {
        if (popFirst) Navigator.pop(context);
        onLogout();
      },
      pressedScale: 0.96,
      child: Center(
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 26),
          decoration: BoxDecoration(
            borderRadius: shape,
            color: subtleErrorBg,
            border: Border.all(color: subtleErrorBorder, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.logout_rounded, size: 18, color: subtleErrorText),
              const SizedBox(width: 8),
              Text(
                '登出',
                style: TextStyle(
                  color: subtleErrorText,
                  fontSize: AppFontSize.medium,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsCard(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return DriftCard(
      radius: kDriftRadiusLg,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      child: Column(
        children: [
          _driftTile(
            context,
            icon: Icons.person_outline_rounded,
            title: '編輯個人資料',
            subtitle: '讓 阿月看見更立體的你',
            voiceAnchorIds: const <String>['voice.profile.edit'],
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: DreamyColors.brand(context),
            ),
            onTap: () => Navigator.push(
              context,
              AppPageRoute(
                builder: (context) => ProfileEditPage(
                  userData: userData,
                  userId: userId,
                  onProfileUpdated: onProfileUpdated,
                ),
              ),
            ),
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.psychology_alt_outlined,
            title: '阿月記住的事',
            subtitle: '查看並撤銷不正確的長期偏好',
            voiceAnchorIds: const <String>['voice.profile.memory'],
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: DreamyColors.brand(context),
            ),
            onTap: userId == null
                ? null
                : () => Navigator.push<void>(
                    context,
                    AppPageRoute(
                      builder: (_) => AyueMemoryPage(userId: userId!),
                    ),
                  ),
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.calendar_month_outlined,
            title: '行事曆設定',
            subtitle: '阿月讀取權限與 Google 日曆',
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: DreamyColors.brand(context),
            ),
            onTap: userId == null
                ? null
                : () => Navigator.push<void>(
                    context,
                    AppPageRoute(
                      builder: (_) => CalendarSettingsPage(userId: userId!),
                    ),
                  ),
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.my_location_rounded,
            title: '定位',
            subtitle: deviceLocationState.subtitle,
            trailing: AppVoiceInteractionAnchor(
              anchorIds: const <String>['voice.setting.location.enabled'],
              child: Switch(
                value: deviceLocationState.enabled,
                onChanged:
                    userId == null ||
                        deviceLocationState.isBusy ||
                        !deviceLocationState.isSupported
                    ? null
                    : onDeviceLocationChanged,
                activeThumbColor: DreamyColors.brand(context),
                activeTrackColor: DreamyColors.bubbleUser(context),
              ),
            ),
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.notifications_outlined,
            title: '訊息通知',
            subtitle: pushHealth.detail,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (notificationPreferences.globalEnabled && !pushHealth.ready)
                  IconButton(
                    tooltip: '重新授權或註冊通知',
                    onPressed: isSavingNotifications
                        ? null
                        : onRepairNotifications,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                AppVoiceInteractionAnchor(
                  anchorIds: const <String>[
                    'voice.setting.notifications.global',
                  ],
                  child: Switch(
                    value: notificationPreferences.globalEnabled,
                    onChanged: isSavingNotifications
                        ? null
                        : onUpdateGlobalNotifications,
                    activeThumbColor: DreamyColors.brand(context),
                    activeTrackColor: DreamyColors.bubbleUser(context),
                  ),
                ),
              ],
            ),
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.notifications_active_outlined,
            title: '阿月主動關心',
            subtitle: '偶爾接著聊你分享的近況',
            trailing: isSavingCare
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: DreamyColors.brand(context),
                    ),
                  )
                : AppVoiceInteractionAnchor(
                    anchorIds: const <String>[
                      'voice.setting.ai.proactive_care',
                    ],
                    child: Switch(
                      value: proactiveCareEnabled,
                      onChanged: onUpdateProactiveCare,
                      activeThumbColor: DreamyColors.brand(context),
                      activeTrackColor: DreamyColors.bubbleUser(context),
                    ),
                  ),
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.auto_awesome_outlined,
            title: 'Agent額度',
            subtitle: '用量、剩餘額度與代碼',
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push<void>(
              context,
              AppPageRoute<void>(builder: (_) => const AgentQuotaPage()),
            ),
          ),
          _driftDivider(context),
          if (appVoicePlatformSupported()) ...[
            _driftTile(
              context,
              icon: Icons.record_voice_over_outlined,
              title: '阿月語音助理',
              subtitle: appVoiceWakeWordSupported()
                  ? '喊醒詞、功能權限、聲音與語言'
                  : '功能權限、聲音與語言',
              voiceAnchorIds: const <String>['voice.settings.voice'],
              trailing: Icon(
                Icons.chevron_right_rounded,
                color: DreamyColors.brand(context),
              ),
              onTap: () => Navigator.push<void>(
                context,
                AppPageRoute<void>(
                  builder: (_) => VoiceAssistantSettingsPage(
                    proactiveCareEnabled: proactiveCareEnabled,
                  ),
                ),
              ),
            ),
            _driftDivider(context),
          ],
          _driftTile(
            context,
            icon: Icons.blur_on_outlined,
            title: '流體玻璃導覽列',
            subtitle: '啟用毛玻璃背景與果凍滑動效果',
            trailing: AppVoiceInteractionAnchor(
              anchorIds: const <String>['voice.setting.ui.liquid_glass'],
              child: Switch(
                value: themeProvider.enableLiquidGlass,
                onChanged: (value) =>
                    themeProvider.setLiquidGlassEnabled(value),
                activeThumbColor: DreamyColors.brand(context),
                activeTrackColor: DreamyColors.bubbleUser(context),
              ),
            ),
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.dark_mode_outlined,
            title: '深色模式',
            subtitle: themeProvider.otterDarkMode
                ? '深夜療癒（Midnight Navy）'
                : '日間水彩（暖米色）',
            trailing: AppVoiceInteractionAnchor(
              anchorIds: const <String>['voice.setting.ui.dark_mode'],
              child: Switch(
                value: themeProvider.otterDarkMode,
                onChanged: (value) => themeProvider.setOtterDarkMode(value),
                activeThumbColor: DreamyColors.brand(context),
                activeTrackColor: DreamyColors.bubbleUser(context),
              ),
            ),
          ),
          if (isMatchTestAccountId(userId)) ...[
            _driftDivider(context),
            _driftTile(
              context,
              icon: Icons.science_outlined,
              title: '測試工具',
              subtitle: '查看配對對照表與測試帳號',
              trailing: Icon(
                Icons.chevron_right_rounded,
                color: DreamyColors.brand(context),
              ),
              onTap: () => Navigator.push<void>(
                context,
                AppPageRoute(builder: (_) => MatchTestPage(userId: userId!)),
              ),
            ),
          ],
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.block_outlined,
            title: '封鎖名單',
            subtitle: '查看並解除封鎖的使用者',
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: DreamyColors.brand(context),
            ),
            onTap: userId == null
                ? null
                : () => Navigator.push<void>(
                    context,
                    AppPageRoute(
                      builder: (_) => BlockedUsersPage(userId: userId!),
                    ),
                  ),
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.help_outline_rounded,
            title: '使用說明',
            subtitle: '了解怎麼聊天、看牽線邀請與約會卡位置',
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: DreamyColors.brand(context),
            ),
            onTap: onShowOnboarding,
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.info_outline_rounded,
            title: '關於 App',
            subtitle: '認識阿月能陪你做什麼',
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: DreamyColors.brand(context),
            ),
            onTap: () => Navigator.push<void>(
              context,
              AppPageRoute<void>(builder: (_) => const AboutAppPage()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _driftTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? trailing,
    VoidCallback? onTap,
    List<String> voiceAnchorIds = const <String>[],
  }) {
    final tile = PressableScale(
      onTap: onTap,
      pressedScale: 0.98,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: DreamyColors.bubbleUser(context).withValues(alpha: 0.4),
              ),
              child: Icon(icon, color: DreamyColors.brand(context), size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: DreamyColors.textPrimaryColor(context),
                      fontSize: AppFontSize.medium,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: DreamyColors.textSubColor(context),
                      fontSize: AppFontSize.small,
                    ),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
    return voiceAnchorIds.isEmpty
        ? tile
        : AppVoiceInteractionAnchor(anchorIds: voiceAnchorIds, child: tile);
  }

  Widget _driftDivider(BuildContext context) => Container(
    height: 1,
    margin: const EdgeInsets.only(left: 50, right: 8),
    color: DreamyColors.border(context),
  );
}

/// 設定頁的「設定」大標題：長按 2 秒進入阿月語音腳本編輯頁（demo 入口）。
class AyueVoiceScriptEntryTitle extends StatefulWidget {
  const AyueVoiceScriptEntryTitle({super.key});

  @override
  State<AyueVoiceScriptEntryTitle> createState() =>
      _AyueVoiceScriptEntryTitleState();
}

class _AyueVoiceScriptEntryTitleState
    extends State<AyueVoiceScriptEntryTitle> {
  Timer? _holdTimer;

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  void _startHold() {
    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      Navigator.of(context).push<void>(
        AppPageRoute<void>(builder: (_) => const AyueVoiceScriptPage()),
      );
    });
  }

  void _endHold() {
    _holdTimer?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        colors: [DreamyColors.brand(context), DreamyColors.tertiary(context)],
      ).createShader(bounds),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: (details) => _startHold(),
        onLongPressEnd: (details) => _endHold(),
        onLongPressCancel: _endHold,
        child: const Text(
          '設定',
          style: TextStyle(
            color: Colors.white,
            fontSize: AppFontSize.large,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
          ),
        ),
      ),
    );
  }
}
