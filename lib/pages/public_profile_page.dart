import 'package:dating_app/theme/app_typography.dart';
import 'dart:async';
import '../services/app_session.dart';
import '../services/profile_cache_repository.dart';
import '../widgets/cached_app_image.dart';

import 'package:flutter/material.dart';

import '../models/post_model.dart';
import '../navigation/app_page_route.dart';
import '../services/auth_service.dart';
import '../services/post_cache_repository.dart';
import '../services/post_service.dart';
import '../services/app_voice/app_voice_interaction.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_scope.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/profile_post_grid.dart';
import 'post_detail_page.dart';

class PublicProfilePage extends StatefulWidget {
  final String userId;
  final String userName;
  final String? userPhotoId;
  final AuthService? authService;
  final PostService? postService;

  const PublicProfilePage({
    super.key,
    required this.userId,
    required this.userName,
    this.userPhotoId,
    this.authService,
    this.postService,
  });

  @override
  State<PublicProfilePage> createState() => _PublicProfilePageState();
}

class _PublicProfilePageState extends State<PublicProfilePage>
    implements AppVoiceTargetScope {
  late final AuthService _authService = widget.authService ?? AuthService();
  late final PostService _postService = widget.postService ?? PostService();
  final ScrollController _scrollController = ScrollController();

  final int _profileEpoch = AppSession.instance.epoch;
  StreamSubscription<ProfileUpdate>? _profileSubscription;
  StreamSubscription<PostUpdate>? _postSubscription;
  bool _isLoadingPosts = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _loadError = false;

  Map<String, dynamic>? _userProfileData;
  List<PostModel> _posts = [];
  static int _voiceSurfaceSequence = 0;
  late final String _voiceSurface =
      'surface-public-profile-${++_voiceSurfaceSequence}';
  int _voiceRevision = 1;
  String? _selectedPostRef;
  ModalRoute<dynamic>? _route;
  bool _tickerModeEnabled = true;

  @override
  bool get isCurrent =>
      mounted &&
      _route?.isCurrent == true &&
      _tickerModeEnabled &&
      AppSession.instance.epoch == _profileEpoch &&
      AppSession.instance.userId != null;

  String _voicePostLabel(PostModel post, int index) {
    final caption = post.caption?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    if (caption.isEmpty) return '第${index + 1}篇貼文';
    final preview = caption.length > 80
        ? '${caption.substring(0, 80)}…'
        : caption;
    return '第${index + 1}篇：$preview';
  }

  List<AppVoiceTarget> _voicePostTargets() => <AppVoiceTarget>[
    for (final (index, post) in _posts.take(20).indexed)
      AppVoiceTarget(
        key: post.id,
        kind: 'post',
        label: _voicePostLabel(post, index),
        localId: post.id,
        revision: _voiceRevision,
        actions: const <String>['post.open'],
      ).withRef('$_voiceSurface-$_voiceRevision-${index + 1}'),
  ];

  Map<String, dynamic> _voiceScreenContent() => <String, dynamic>{
    'kind': 'public_profile',
    'content_permission': 'chat_list',
    'title': '$_displayName 的個人頁面',
    'item_count': _posts.length + 1,
    'truncated': _hasMore || _posts.length > 20,
    'items': <Map<String, dynamic>>[
      <String, dynamic>{
        'title': _displayName,
        'summary': '所在地：$_region；年齡：$_age；性別：$_gender；自我介紹：$_bio',
      },
      for (final (index, post) in _posts.take(19).indexed)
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
    return AppVoicePageContext(
      scope: 'public_profile',
      revision: _voiceRevision,
      screen: <String, dynamic>{
        'surface_id': _voiceSurface,
        'ready': !_isLoadingPosts && isCurrent,
        'items': <Map<String, dynamic>>[
          for (final target in targets) target.toJson(),
        ],
        'selected_ref':
            targets
                .where((target) => target.ref == _selectedPostRef)
                .firstOrNull
                ?.ref ??
            '',
        'available_actions': const <String>['post.open', 'ui.target.select'],
        'truncated': _hasMore || _posts.length > targets.length,
        'content': _voiceScreenContent(),
      },
    );
  }

  @override
  AppVoiceTarget? resolveTarget(String ref) => !isCurrent || _isLoadingPosts
      ? null
      : _voicePostTargets().where((target) => target.ref == ref).firstOrNull;

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    if (action.scope != 'public_profile' ||
        action.baseRevision != _voiceRevision) {
      return const AppVoiceActionResult.failure(
        '這個人的個人頁面已更新，請重新讀取畫面。',
        errorCode: 'stale_target',
      );
    }
    final target = resolveTarget(
      action.arguments['target_ref']?.toString() ?? '',
    );
    if (target == null) {
      return const AppVoiceActionResult.failure(
        '貼文項目已失效，請重新讀取畫面。',
        errorCode: 'stale_target',
      );
    }
    final post = _posts.where((post) => post.id == target.localId).firstOrNull;
    if (post == null) {
      return const AppVoiceActionResult.failure(
        '找不到這篇貼文。',
        errorCode: 'stale_target',
      );
    }
    if (action.intent == 'ui.target.select') {
      setState(() => _selectedPostRef = target.ref);
      AppVoiceScopeRegistry.instance.changed(this);
      return AppVoiceActionResult.success('已選取${target.label}。');
    }
    if (action.intent != 'post.open') {
      return const AppVoiceActionResult.failure(
        '這個人的個人頁面不支援這項操作。',
        errorCode: 'unsupported',
      );
    }
    unawaited(_openPost(post));
    return AppVoiceActionResult.success('${target.label}已開啟。');
  }

  void _voiceChanged() {
    _voiceRevision++;
    _selectedPostRef = null;
    AppVoiceScopeRegistry.instance.changed(this);
  }

  @override
  void initState() {
    super.initState();
    AppVoiceScopeRegistry.instance.register(this);
    _scrollController.addListener(_onScroll);
    _profileSubscription = AuthService.profileUpdates.listen((update) {
      if (!mounted ||
          update.epoch != _profileEpoch ||
          update.owner != AppSession.instance.userId ||
          update.userId != widget.userId) {
        return;
      }
      setState(() => _userProfileData = update.document.data);
      _voiceChanged();
    });
    _postSubscription = PostCacheRepository.instance.updates.listen(
      _onPostUpdate,
    );
    _loadProfileData();
    _loadPosts();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _tickerModeEnabled = TickerMode.valuesOf(context).enabled;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppVoiceScopeRegistry.instance.navigationChanged();
    });
  }

  void _onPostUpdate(PostUpdate update) {
    if (!mounted ||
        update.ownerId != AppSession.instance.userId ||
        AppSession.instance.epoch != _profileEpoch ||
        update.subjectId != widget.userId ||
        update.snapshot == null) {
      return;
    }
    final snapshot = update.snapshot!;
    setState(() {
      _posts = List<PostModel>.of(snapshot.items);
      _hasMore = snapshot.hasMore;
      _isLoadingPosts = false;
      _loadError = false;
    });
    _voiceChanged();
  }

  @override
  void dispose() {
    AppVoiceScopeRegistry.instance.unregister(this);
    _profileSubscription?.cancel();
    _postSubscription?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 200 &&
        !_isLoadingMore &&
        _hasMore) {
      _loadMorePosts();
    }
  }

  Future<void> _loadProfileData({bool forceRefresh = false}) async {
    try {
      final doc = await _authService.getUserProfile(
        widget.userId,
        forceRefresh: forceRefresh,
      );
      if (!mounted || AppSession.instance.epoch != _profileEpoch) return;
      setState(() {
        _userProfileData = doc.data;
      });
      _voiceChanged();
    } catch (_) {
      // Ignore if fail, fallbacks will handle
    }
  }

  Future<void> _loadPosts({bool forceRefresh = false}) async {
    try {
      final page = await _postService.listPosts(
        userId: widget.userId,
        limit: 12,
        offset: 0,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _posts = page.items;
        _hasMore = page.hasMore;
        _isLoadingPosts = false;
        _loadError = false;
      });
      _voiceChanged();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingPosts = false;
        _loadError = true;
      });
      _voiceChanged();
    }
  }

  Future<void> _loadMorePosts() async {
    setState(() => _isLoadingMore = true);
    try {
      final page = await _postService.listPosts(
        userId: widget.userId,
        limit: 12,
        offset: _posts.length,
      );
      if (!mounted) return;
      setState(() {
        _posts.addAll(page.items);
        _hasMore = page.hasMore;
        _isLoadingMore = false;
      });
      _voiceChanged();
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
    }
  }

  Future<void> _openPost(PostModel post) async {
    await Navigator.push(
      context,
      AppPageRoute(
        builder: (ctx) => PostDetailPage(
          post: post,
          isOwner: false,
          onDeleted: () {},
          postService: _postService,
          profileLoader: (userId) => _authService.getUserProfile(userId),
        ),
      ),
    );
  }

  String get _displayName {
    final name = _userProfileData?['name'] as String?;
    if (name != null && name.trim().isNotEmpty) {
      return name;
    }
    return widget.userName;
  }

  String? get _photoId {
    final pid = _userProfileData?['photo_id'] as String?;
    if (pid != null && pid.trim().isNotEmpty) {
      return pid;
    }
    return widget.userPhotoId;
  }

  String get _region {
    final r = _userProfileData?['region'] as String?;
    if (r != null && r.trim().isNotEmpty) {
      return r;
    }
    return '未設定地區';
  }

  String get _age {
    final a = _userProfileData?['age'];
    if (a != null) {
      return '$a 歲';
    }
    return '未填寫年齡';
  }

  String get _gender {
    final g = _userProfileData?['gender'] as String?;
    if (g != null && g.trim().isNotEmpty) {
      return g;
    }
    return '保密';
  }

  String get _bio {
    final interest = _userProfileData?['interest'] as String?;
    if (interest != null && interest.trim().isNotEmpty) {
      return interest;
    }
    final bio = _userProfileData?['bio'] as String?;
    if (bio != null && bio.trim().isNotEmpty) {
      return bio;
    }
    return '這個人很神秘，還沒有留下自我介紹...';
  }

  List<String> get _tags {
    final text = _bio;
    if (text.startsWith('這個人很神秘')) return [];
    final rawList = text.split(RegExp(r'[,，\n\s]+'));
    final tags = rawList
        .where((t) => t.trim().isNotEmpty && t.trim().length <= 12)
        .take(6)
        .toList();
    return tags;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: Stack(
          children: [
            RefreshIndicator(
              onRefresh: () async {
                await Future.wait([
                  _loadProfileData(forceRefresh: true),
                  _loadPosts(forceRefresh: true),
                ]);
              },
              child: ListView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: ClampingScrollPhysics(),
                ),
                padding: EdgeInsets.zero,
                children: [
                  _buildHeroHeader(context),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: kDriftContainerPaddingMobile,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildQuickInfoRow(context),
                        const SizedBox(height: 20),
                        _buildBioSection(context),
                        const SizedBox(height: 24),
                        _buildPostsHeader(context),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildPostsContent(context),
                  if (_isLoadingMore)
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
                  const SizedBox(height: 40),
                ],
              ),
            ),
            _buildTopNavBar(context),
          ],
        ),
      ),
    );
  }

  Widget _buildTopNavBar(BuildContext context) {
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 8,
      left: 16,
      child: AppVoiceInteractionAnchor(
        anchorIds: const <String>['voice.navigation.back'],
        child: DriftGlassCircleButton(
          onTap: () => Navigator.pop(context),
          icon: Icons.arrow_back_rounded,
          size: 40,
          iconColor: DreamyColors.textPrimaryColor(context),
        ),
      ),
    );
  }

  Widget _buildHeroHeader(BuildContext context) {
    final photoId = _photoId;
    final primaryColor = DreamyColors.brand(context);
    final textPrimary = DreamyColors.textPrimaryColor(context);

    return SizedBox(
      height: 340,
      child: Stack(
        children: [
          // Background Hero Photo
          Positioned.fill(
            child: photoId == null
                ? Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          DreamyColors.surface2(context),
                          DreamyColors.surface(context),
                        ],
                      ),
                    ),
                    child: Center(
                      child: Icon(
                        Icons.person_rounded,
                        size: 96,
                        color: primaryColor.withValues(alpha: 0.3),
                      ),
                    ),
                  )
                : CachedAppImage(
                    id: photoId,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                  ),
          ),
          // Gradient Scrim Overlay
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.5),
                    Colors.black.withValues(alpha: 0.1),
                    DreamyColors.background(context).withValues(alpha: 0.85),
                    DreamyColors.background(context),
                  ],
                  stops: const [0.0, 0.35, 0.8, 1.0],
                ),
              ),
            ),
          ),
          // Hero Info Footer
          Positioned(
            left: kDriftContainerPaddingMobile,
            right: kDriftContainerPaddingMobile,
            bottom: 12,
            child: Row(
              children: [
                // Avatar with Glow Border
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [primaryColor, DreamyColors.tertiary(context)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: primaryColor.withValues(alpha: 0.3),
                        blurRadius: 12,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: CircleAvatar(
                    radius: 36,
                    backgroundColor: DreamyColors.surface2(context),
                    backgroundImage: photoId == null
                        ? const AssetImage('assets/images/NavBar 使用者主頁.webp')
                        : null,
                    child: photoId == null
                        ? null
                        : CircleAvatar(
                            radius: 36,
                            backgroundImage: const AssetImage(
                              GlowAvatar.kDefaultUserAvatarAsset,
                            ),
                            foregroundImage: AppImageProvider(photoId),
                            onForegroundImageError: (_, _) {},
                          ),
                  ),
                ),
                const SizedBox(width: 16),
                // Name & Gender/Age Badges
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _displayName,
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: AppFontSize.large,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          _buildChipBadge(
                            context,
                            icon: _gender == '女'
                                ? Icons.female_rounded
                                : (_gender == '男'
                                      ? Icons.male_rounded
                                      : Icons.person_outline_rounded),
                            label: '$_gender · $_age',
                          ),
                          _buildChipBadge(
                            context,
                            icon: Icons.location_on_outlined,
                            label: _region,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChipBadge(
    BuildContext context, {
    required IconData icon,
    required String label,
  }) {
    final textPrimary = DreamyColors.textPrimaryColor(context);
    final brand = DreamyColors.brand(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: brand.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: brand),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: textPrimary,
              fontSize: AppFontSize.small,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickInfoRow(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DreamyColors.surface(context).withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildInfoItem(
              context,
              icon: Icons.location_on_outlined,
              title: '地區',
              value: _region,
            ),
          ),
          Container(
            height: 30,
            width: 1,
            color: Colors.white.withValues(alpha: 0.1),
          ),
          Expanded(
            child: _buildInfoItem(
              context,
              icon: Icons.cake_outlined,
              title: '年齡',
              value: _age,
            ),
          ),
          Container(
            height: 30,
            width: 1,
            color: Colors.white.withValues(alpha: 0.1),
          ),
          Expanded(
            child: _buildInfoItem(
              context,
              icon: Icons.wc_outlined,
              title: '性別',
              value: _gender,
            ),
          ),
          Container(
            height: 30,
            width: 1,
            color: Colors.white.withValues(alpha: 0.1),
          ),
          Expanded(
            child: _buildInfoItem(
              context,
              icon: Icons.photo_library_outlined,
              title: '動態',
              value: '${_posts.length} 則',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoItem(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String value,
  }) {
    final brand = DreamyColors.brand(context);
    final textPrimary = DreamyColors.textPrimaryColor(context);

    return Column(
      children: [
        Icon(icon, size: 18, color: brand),
        const SizedBox(height: 4),
        Text(
          title,
          style: TextStyle(
            color: textPrimary.withValues(alpha: 0.6),
            fontSize: AppFontSize.small,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: textPrimary,
            fontSize: AppFontSize.medium,
            fontWeight: FontWeight.w600,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildBioSection(BuildContext context) {
    final textPrimary = DreamyColors.textPrimaryColor(context);
    final brand = DreamyColors.brand(context);
    final tags = _tags;

    return DriftGlassPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_outlined, size: 18, color: brand),
              const SizedBox(width: 8),
              Text(
                '關於我',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: AppFontSize.medium,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _bio,
            style: TextStyle(
              color: textPrimary.withValues(alpha: 0.9),
              fontSize: AppFontSize.medium,
              height: 1.5,
            ),
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: tags.map((tag) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: brand.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: brand.withValues(alpha: 0.25)),
                  ),
                  child: Text(
                    '# $tag',
                    style: TextStyle(
                      color: brand,
                      fontSize: AppFontSize.small,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPostsHeader(BuildContext context) {
    final textPrimary = DreamyColors.textPrimaryColor(context);
    final brand = DreamyColors.brand(context);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Icon(Icons.grid_on_rounded, size: 18, color: brand),
            const SizedBox(width: 8),
            Text(
              '個人動態',
              style: TextStyle(
                color: textPrimary,
                fontSize: AppFontSize.medium,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          decoration: BoxDecoration(
            color: DreamyColors.surface2(context),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '${_posts.length} 則',
            style: TextStyle(
              color: textPrimary.withValues(alpha: 0.7),
              fontSize: AppFontSize.small,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPostsContent(BuildContext context) {
    if (_isLoadingPosts) {
      return const Padding(
        padding: EdgeInsets.symmetric(
          horizontal: kDriftContainerPaddingMobile,
          vertical: 32,
        ),
        child: Center(child: TypingIndicator(label: '讀取動態中')),
      );
    }
    if (_loadError) {
      return Padding(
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
      );
    }
    if (_posts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: kDriftContainerPaddingMobile),
        child: DreamyEmptyState(
          icon: Icons.photo_library_outlined,
          title: '對方還沒有發布動態',
          message: '有新動態會顯示在這裡喔',
        ),
      );
    }
    return ProfilePostGrid(
      posts: _posts,
      onPostTap: _openPost,
      voiceAnchorIdBuilder: (post) =>
          _voicePostTargets()
              .where((target) => target.localId == post.id)
              .firstOrNull
              ?.ref ??
          '',
    );
  }
}
