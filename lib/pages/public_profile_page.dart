import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/post_model.dart';
import '../services/auth_service.dart';
import '../services/post_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import 'post_detail_page.dart';

class PublicProfilePage extends StatefulWidget {
  final String userId;
  final String userName;
  final String? userPhotoId;

  const PublicProfilePage({
    super.key,
    required this.userId,
    required this.userName,
    this.userPhotoId,
  });

  @override
  State<PublicProfilePage> createState() => _PublicProfilePageState();
}

class _PublicProfilePageState extends State<PublicProfilePage> {
  final AuthService _authService = AuthService();
  final PostService _postService = PostService();
  final ScrollController _scrollController = ScrollController();

  bool _isLoadingPosts = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _loadError = false;

  Map<String, dynamic>? _userProfileData;
  List<PostModel> _posts = [];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadProfileData();
    _loadPosts();
  }

  @override
  void dispose() {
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

  Future<void> _loadProfileData() async {
    try {
      final doc = await _authService.getUserProfile(widget.userId);
      if (!mounted) return;
      setState(() {
        _userProfileData = doc.data;
      });
    } catch (_) {
      // Ignore if fail, fallbacks will handle
    }
  }

  Future<void> _loadPosts() async {
    try {
      final page = await _postService.listPosts(
        userId: widget.userId,
        limit: 12,
        offset: 0,
      );
      if (!mounted) return;
      setState(() {
        _posts = page.items;
        _hasMore = page.hasMore;
        _isLoadingPosts = false;
        _loadError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingPosts = false;
        _loadError = true;
      });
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
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
    }
  }

  Future<void> _openPost(PostModel post) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => PostDetailPage(
          post: post,
          isOwner: false,
          onDeleted: () {},
          postService: _postService,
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
            ListView(
              controller: _scrollController,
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
              ],
            ),
            _buildTopNavBar(context),
          ],
        ),
      ),
    );
  }

  Widget _buildTopNavBar(BuildContext context) {
    final textColor = DreamyColors.textPrimaryColor(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            DriftGlassCircleButton(
              onTap: () => Navigator.pop(context),
              icon: Icons.arrow_back_rounded,
              size: 40,
              iconColor: textColor,
            ),
          ],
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
                : FutureBuilder<List<int>>(
                    future: _authService.getProfilePhotoBytes(photoId),
                    builder: (ctx, snap) {
                      if (snap.hasData) {
                        return Image.memory(
                          Uint8List.fromList(snap.data!),
                          fit: BoxFit.cover,
                          width: double.infinity,
                          height: double.infinity,
                        );
                      }
                      return Container(
                        color: DreamyColors.surface2(context),
                        child: const Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      );
                    },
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
                        : FutureBuilder<List<int>>(
                            future: _authService.getProfilePhotoBytes(photoId),
                            builder: (ctx, snap) {
                              if (snap.hasData) {
                                return CircleAvatar(
                                  radius: 36,
                                  backgroundImage: MemoryImage(
                                    Uint8List.fromList(snap.data!),
                                  ),
                                );
                              }
                              return const CircleAvatar(
                                radius: 36,
                                backgroundImage: AssetImage(
                                  'assets/images/NavBar 使用者主頁.webp',
                                ),
                              );
                            },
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
                          fontSize: 22,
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
              fontSize: 12,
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
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: textPrimary,
            fontSize: 13,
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
                  fontSize: 16,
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
              fontSize: 14,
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
                      fontSize: 12,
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
                fontSize: 16,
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
              fontSize: 12,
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
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: TypingIndicator(label: '讀取動態中')),
      );
    }
    if (_loadError) {
      return DreamyEmptyState(
        icon: Icons.wifi_off_rounded,
        title: '讀不到動態',
        message: '點一下重新載入',
        actionLabel: '重新載入',
        onAction: _loadPosts,
      );
    }
    if (_posts.isEmpty) {
      return const DreamyEmptyState(
        icon: Icons.photo_library_outlined,
        title: '對方還沒有發布動態',
        message: '有新動態會顯示在這裡喔',
      );
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 4 / 5,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: _posts.length,
      itemBuilder: (ctx, i) {
        final post = _posts[i];
        final hasMultipleImages = post.imageIds.length > 1;

        return GestureDetector(
          onTap: () => _openPost(post),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: FutureBuilder<List<int>>(
                      future: _postService.getImageBytes(post.imageIds.first),
                      builder: (ctx, snap) {
                        if (snap.hasData) {
                          return Image.memory(
                            Uint8List.fromList(snap.data!),
                            fit: BoxFit.cover,
                            width: double.infinity,
                            height: double.infinity,
                          );
                        }
                        return Container(
                          decoration: BoxDecoration(
                            color: DreamyColors.surface2(context),
                          ),
                          child: const Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (hasMultipleImages)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.collections_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
