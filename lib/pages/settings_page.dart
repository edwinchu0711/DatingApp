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
import '../services/notification_api_service.dart';
import '../services/push_notification_service.dart';
import '../theme/app_theme.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/app_onboarding_dialog.dart';
import '../widgets/post_detail_modal.dart';
import '../widgets/profile_post_grid.dart';
import 'create_post_page.dart';
import 'ayue_memory_page.dart';
import 'blocked_users_page.dart';
import 'login_page.dart';
import 'match_test_page.dart';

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

class SettingsPage extends StatefulWidget {
  final bool settingsTab;

  const SettingsPage({super.key, this.settingsTab = false});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();
  final AyueV3ApiService _ayueV3Service = AyueV3ApiService();
  final PushNotificationService _pushService = PushNotificationService.instance;
  final DeviceLocationService _deviceLocationService =
      DeviceLocationService.instance;

  bool _isLoading = true;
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

  final PostService _postService = PostService();
  final ScrollController _postsScrollController = ScrollController();
  List<PostModel> _posts = [];
  bool _isLoadingPosts = true;
  bool _isLoadingMorePosts = false;
  bool _hasMorePosts = true;
  bool _postsLoadError = false;

  @override
  void initState() {
    super.initState();
    _pushService.addListener(_onPushStateChanged);
    _deviceLocationService.addListener(_onDeviceLocationChanged);
    _loadUserData();
    _postsScrollController.addListener(_onPostsScroll);
  }

  void _onDeviceLocationChanged() {
    if (mounted) setState(() {});
  }

  void _onPushStateChanged() {
    if (!mounted) return;
    setState(() {
      _notificationPreferences = _pushService.preferences;
      _pushHealth = _pushService.health;
    });
  }

  Future<void> _loadPosts() async {
    try {
      final page = await _postService.listPosts(
        userId: _userId ?? '',
        limit: 12,
      );
      if (!mounted) return;
      setState(() {
        _posts = page.items;
        _hasMorePosts = page.hasMore;
        _isLoadingPosts = false;
        _postsLoadError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingPosts = false;
        _postsLoadError = true;
      });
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
        _hasMorePosts = page.hasMore;
        _isLoadingMorePosts = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMorePosts = false);
    }
  }

  void _onPostsScroll() {
    if (_postsScrollController.position.pixels <
            _postsScrollController.position.maxScrollExtent - 200 &&
        !_isLoadingMorePosts &&
        _hasMorePosts) {
      _loadMorePosts();
    }
  }

  Future<void> _refreshPosts() async {
    setState(() {
      _isLoadingPosts = true;
      _hasMorePosts = true;
    });
    await _loadPosts();
  }

  Future<void> _loadUserData() async {
    try {
      final user = await _authService.getCurrentUser();
      if (user == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _userId = user.$id;
      await _deviceLocationService.bindUser(user.$id);

      final results = await Future.wait<Object?>([
        _loadPosts(),
        _authService.getUserProfile(user.$id),
        _matchmakingService
            .getMatchingAnalysis(user.$id)
            .then<Object?>((analysis) => analysis, onError: (Object _) => null),
        _pushService.loadPreferences(notify: false),
      ]);
      await _pushService.refreshHealth();
      if (!mounted) return;
      final profile = results[1] as models.Document?;
      final analysis = results[2] as MatchingAnalysis?;
      final notificationPreferences =
          results[3] as NotificationPreferences? ??
          const NotificationPreferences();
      setState(() {
        _userData = profile?.data;
        _proactiveCareEnabled = analysis?.proactiveCareEnabled ?? true;
        _notificationPreferences = notificationPreferences;
        _pushHealth = _pushService.health;
        _isLoading = false;
      });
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
    await _pushService.unregisterCurrentUser();
    await _authService.logout();
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const LoginPage()),
        (route) => false,
      );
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(enabled ? '阿月會偶爾接著聊你的近況。' : '已暫停阿月主動關心。')),
        );
      }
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
    if (widget.settingsTab) return _buildSettingsTab(context);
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
          // Top floating header.
          Positioned(
            top: topPadding + 11,
            left: kDriftContainerPaddingMobile,
            right: kDriftContainerPaddingMobile,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: DreamyColors.isLight(context)
                      ? Colors.white.withValues(alpha: 0.35)
                      : DreamyColors.surface2(context).withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.4),
                    width: 1,
                  ),
                ),
                child: ShaderMask(
                  shaderCallback: (bounds) => LinearGradient(
                    colors: [
                      DreamyColors.brand(context),
                      DreamyColors.tertiary(context),
                    ],
                  ).createShader(bounds),
                  child: const Text(
                    '個人頁面',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Floating name + region.
          Positioned(
            left: kDriftContainerPaddingMobile,
            bottom: 12,
            right: 110,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    fontSize: 20,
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
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Floating edit / camera actions.
          Positioned(
            right: kDriftContainerPaddingMobile,
            bottom: 12,
            child: Row(
              children: [
                DriftGlassCircleButton(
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
                  icon: Icons.edit_rounded,
                  size: 38,
                ),
                const SizedBox(width: 8),
                DriftGlassCircleButton(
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
                  icon: Icons.camera_alt_rounded,
                  size: 44,
                  filled: true,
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
            fontSize: 18,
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
            fontSize: 15,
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
    final published = await Navigator.push<bool>(
      context,
      AppPageRoute(
        builder: (context) => CreatePostPage(
          userId: _userId ?? '',
          userName: name,
          userPhotoId: photoId,
        ),
      ),
    );
    if (published == true) await _refreshPosts();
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
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.01,
                ),
              ),
              DriftGlassCircleButton(
                onTap: _openCreatePost,
                icon: Icons.add_rounded,
                size: 34,
                filled: true,
                iconColor: DreamyColors.textPrimaryColor(context),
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
        else if (_postsLoadError)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kDriftContainerPaddingMobile,
            ),
            child: DreamyEmptyState(
              icon: Icons.wifi_off_rounded,
              title: '讀不到動態',
              message: '點一下重新載入',
              actionLabel: '重新載入',
              onAction: _loadPosts,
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
        ProfilePostGrid(posts: _posts, onPostTap: _openPostDetail),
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
        setState(() => _posts.removeWhere((p) => p.id == post.id));
      },
      onUpdated: (updated) {
        if (!mounted) return;
        setState(() {
          final index = _posts.indexWhere((item) => item.id == updated.id);
          if (index >= 0) _posts[index] = updated;
        });
      },
      postService: _postService,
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
            subtitle: '讓 AI 看見更立體的你',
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
            icon: Icons.my_location_rounded,
            title: '定位',
            subtitle: _deviceLocationService.state.subtitle,
            trailing: Switch(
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
                Switch(
                  value: _notificationPreferences.globalEnabled,
                  onChanged: _isSavingNotifications
                      ? null
                      : _updateGlobalNotifications,
                  activeThumbColor: DreamyColors.brand(context),
                ),
              ],
            ),
          ),
          _settingTile(
            icon: Icons.notifications_active_outlined,
            title: 'AI 主動關心',
            subtitle: '偶爾接著聊你分享的近況',
            trailing: _isSavingCare
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Switch(
                    value: _proactiveCareEnabled,
                    onChanged: _updateProactiveCare,
                    activeThumbColor: DreamyColors.brand(context),
                    activeTrackColor: DreamyColors.brand(
                      context,
                    ).withValues(alpha: 0.36),
                  ),
          ),
          _settingTile(
            icon: Icons.smart_toy_outlined,
            title: 'AI 戀愛顧問',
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
            trailing: Switch(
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
          if (DreamyColors.isEtherealDrift(context))
            _settingTile(
              icon: Icons.dark_mode_outlined,
              title: '深色模式',
              subtitle: themeProvider.otterDarkMode
                  ? '深夜療癒（Midnight Navy）'
                  : '日間水彩（暖米色）',
              trailing: Switch(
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
            icon: Icons.warning_amber_outlined,
            title: '安全與隱私',
            subtitle: '管理帳號與互動安全',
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
            subtitle: 'AI 深夜配對',
            onTap: () {},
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
  }) {
    return PressableScale(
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
                  fontSize: 15,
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

  const ProfileEditPage({
    super.key,
    this.userData,
    this.userId,
    required this.onProfileUpdated,
  });

  @override
  State<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<ProfileEditPage> {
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
    _loadProfileLocation();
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
      _locationCityController.text = location.city;
      _locationDistrictController.text = location.district;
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
        setState(() => _newProfileImageBytes = bytes);
      } else {
        setState(() => _newProfileImage = File(pickedFile.path));
      }
    }
  }

  Future<void> _saveProfile() async {
    if (widget.userId == null) return;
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

      await _authService.updateUserProfile(
        userId: widget.userId!,
        data: {
          'name': _nameController.text.trim(),
          'phone': _phoneController.text.trim(),
          'age': int.tryParse(_ageController.text) ?? widget.userData?['age'],
          'region': _selectedRegion ?? widget.userData?['region'],
          'photo_id': photoId,
          'userinfo': _userinfoController.text.trim(),
        },
      );

      if (mounted) {
        widget.onProfileUpdated();
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('個人資料已更新。')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('更新失敗：$e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('編輯個人資料')),
      body: DreamyBackground(
        child: SafeArea(
          child: Stack(
            children: [
              ListView(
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
                            padding: const EdgeInsets.symmetric(horizontal: 12),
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
                        AnimatedInputField(
                          controller: _nameController,
                          label: '暱稱',
                          prefixIcon: Icons.person_outline,
                        ),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          controller: _phoneController,
                          label: '電話',
                          prefixIcon: Icons.phone_outlined,
                          keyboardType: TextInputType.phone,
                        ),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          controller: _ageController,
                          label: '年齡',
                          prefixIcon: Icons.cake_outlined,
                          keyboardType: TextInputType.number,
                        ),
                        const SizedBox(height: 16),
                        _buildRegionDropdown(),
                        const SizedBox(height: 16),
                        _buildProfileLocationEditor(),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          controller: _userinfoController,
                          label: '自介',
                          hint: '寫一點只有懂你的人才會懂的事',
                          prefixIcon: Icons.description_outlined,
                          maxLines: 5,
                          maxLength: 500,
                        ),
                      ],
                    ),
                  ),
                ],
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
    return OtterDropdownField<String>(
      value: _selectedRegion,
      labelText: '地區',
      prefixIcon: Icons.location_on_outlined,
      hintText: '請選擇地區',
      items: _taiwanCities
          .map((v) => DropdownMenuItem(value: v, child: Text(v)))
          .toList(),
      onChanged: (v) => setState(() => _selectedRegion = v),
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
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          deviceState.enabled
              ? '顯示到道路、不包含門牌；精確座標只用於當次附近查詢。'
              : '只儲存城市與行政區，不需要填寫詳細地址。',
          style: TextStyle(
            fontSize: 12.5,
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
              fontSize: 12,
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
          AnimatedInputField(
            controller: _locationCityController,
            label: '城市／縣市',
            hint: '例如：高雄市',
            prefixIcon: Icons.location_city_outlined,
            maxLength: 20,
            counterText: '',
          ),
          const SizedBox(height: 12),
          AnimatedInputField(
            controller: _locationDistrictController,
            label: '行政區',
            hint: '例如：鹽埕區',
            prefixIcon: Icons.place_outlined,
            maxLength: 20,
            counterText: '',
          ),
        ],
      ],
    );
  }

  @override
  void dispose() {
    _deviceLocationService.removeListener(_onDeviceLocationChanged);
    _nameController.dispose();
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
    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        colors: [DreamyColors.brand(context), DreamyColors.tertiary(context)],
      ).createShader(bounds),
      child: const Text(
        '設定',
        style: TextStyle(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
        ),
      ),
    );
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
                  fontSize: 14,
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
            subtitle: '讓 AI 看見更立體的你',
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
            icon: Icons.my_location_rounded,
            title: '定位',
            subtitle: deviceLocationState.subtitle,
            trailing: Switch(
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
                Switch(
                  value: notificationPreferences.globalEnabled,
                  onChanged: isSavingNotifications
                      ? null
                      : onUpdateGlobalNotifications,
                  activeThumbColor: DreamyColors.brand(context),
                  activeTrackColor: DreamyColors.bubbleUser(context),
                ),
              ],
            ),
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.notifications_active_outlined,
            title: 'AI 主動關心',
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
                : Switch(
                    value: proactiveCareEnabled,
                    onChanged: onUpdateProactiveCare,
                    activeThumbColor: DreamyColors.brand(context),
                    activeTrackColor: DreamyColors.bubbleUser(context),
                  ),
          ),
          _driftDivider(context),
          _driftTile(
            context,
            icon: Icons.blur_on_outlined,
            title: '流體玻璃導覽列',
            subtitle: '啟用毛玻璃背景與果凍滑動效果',
            trailing: Switch(
              value: themeProvider.enableLiquidGlass,
              onChanged: (value) => themeProvider.setLiquidGlassEnabled(value),
              activeThumbColor: DreamyColors.brand(context),
              activeTrackColor: DreamyColors.bubbleUser(context),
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
            trailing: Switch(
              value: themeProvider.otterDarkMode,
              onChanged: (value) => themeProvider.setOtterDarkMode(value),
              activeThumbColor: DreamyColors.brand(context),
              activeTrackColor: DreamyColors.bubbleUser(context),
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
            icon: Icons.warning_amber_outlined,
            title: '安全與隱私',
            subtitle: '管理帳號與互動安全',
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
            subtitle: 'AI 深夜配對',
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: DreamyColors.brand(context),
            ),
            onTap: () {},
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
  }) {
    return PressableScale(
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
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: DreamyColors.textSubColor(context),
                      fontSize: 11.5,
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
  }

  Widget _driftDivider(BuildContext context) => Container(
    height: 1,
    margin: const EdgeInsets.only(left: 50, right: 8),
    color: DreamyColors.border(context),
  );
}
