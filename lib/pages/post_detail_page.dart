import 'package:dating_app/theme/app_typography.dart';
import '../services/appwrite_config.dart';
import '../widgets/cached_app_image.dart';

import 'package:flutter/material.dart';

import '../models/post_model.dart';
import '../navigation/app_page_route.dart';
import '../services/post_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import 'create_post_page.dart';

String relativeTime(DateTime created, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final diff = ref.difference(created);
  if (diff.inSeconds < 60) return '剛剛';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分鐘前';
  if (diff.inHours < 24) return '${diff.inHours} 小時前';
  if (diff.inDays < 7) return '${diff.inDays} 天前';
  final y = created.year.toString();
  final m = created.month.toString().padLeft(2, '0');
  final d = created.day.toString().padLeft(2, '0');
  return '$y/$m/$d';
}

class PostDetailPage extends StatefulWidget {
  final PostModel post;
  final bool isOwner;
  final VoidCallback? onDeleted;
  final ValueChanged<PostModel>? onUpdated;
  final PostService? postService;

  const PostDetailPage({
    super.key,
    required this.post,
    this.isOwner = false,
    this.onDeleted,
    this.onUpdated,
    this.postService,
  });

  @override
  State<PostDetailPage> createState() => _PostDetailPageState();
}

class _PostDetailPageState extends State<PostDetailPage> {
  late final PostService _postService;
  late PostModel _post;
  final PageController _pageController = PageController();

  int _currentPage = 0;
  bool _isDeleting = false;

  @override
  void initState() {
    super.initState();
    _postService = widget.postService ?? PostService();
    _post = widget.post;
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DreamyColors.surface(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          '確定要刪除這篇貼文嗎？',
          style: TextStyle(
            color: DreamyColors.textPrimaryColor(context),
            fontSize: AppFontSize.large,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          '刪除後無法復原，照片與貼文內容會一起移除。',
          style: TextStyle(
            color: DreamyColors.textPrimaryColor(
              context,
            ).withValues(alpha: 0.8),
            fontSize: AppFontSize.medium,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              '取消',
              style: TextStyle(
                color: DreamyColors.textPrimaryColor(
                  context,
                ).withValues(alpha: 0.6),
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('刪除', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    setState(() => _isDeleting = true);

    try {
      await _postService.deletePost(post: _post, userId: _post.userId);
      if (!mounted) return;
      Navigator.pop(context);
      widget.onDeleted?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('刪除失敗，請稍後再試')));
    }
  }

  Future<void> _editPost() async {
    if (_isDeleting) return;
    final updated = await Navigator.push<PostModel>(
      context,
      AppPageRoute(
        builder: (_) => CreatePostPage(
          userId: _post.userId,
          userName: _post.userName,
          userPhotoId: _post.userPhotoId,
          editingPost: _post,
          postService: _postService,
        ),
      ),
    );
    if (!mounted || updated == null) return;
    setState(() => _post = updated);
    widget.onUpdated?.call(updated);
  }

  String _formatFullDate(DateTime dateTime) {
    final y = dateTime.year;
    final m = dateTime.month.toString().padLeft(2, '0');
    final d = dateTime.day.toString().padLeft(2, '0');
    final hh = dateTime.hour.toString().padLeft(2, '0');
    final mm = dateTime.minute.toString().padLeft(2, '0');
    return '$y/$m/$d $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final post = _post;
    final imageCount = post.imageIds.length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DreamyBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Top Integrated Author & Navigation Header
              _buildTopAuthorHeader(context),

              // Scrollable Content
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildImageSection(context, imageCount),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: kDriftContainerPaddingMobile,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildCaptionSection(context),
                            const SizedBox(height: 40),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopAuthorHeader(BuildContext context) {
    final post = _post;
    final textPrimary = DreamyColors.textPrimaryColor(context);
    final brand = DreamyColors.brand(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: DreamyColors.surface(context).withValues(alpha: 0.9),
      ),
      child: Row(
        children: [
          DriftGlassCircleButton(
            onTap: () => Navigator.pop(context),
            icon: Icons.arrow_back_rounded,
            size: 38,
            iconColor: textPrimary,
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: brand.withValues(alpha: 0.4)),
            ),
            child: CircleAvatar(
              radius: 18,
              backgroundColor: DreamyColors.surface2(context),
              backgroundImage: post.userPhotoId == null
                  ? const AssetImage('assets/images/NavBar 使用者主頁.webp')
                  : null,
              child: post.userPhotoId == null
                  ? null
                  : CircleAvatar(
                      radius: 18,
                      backgroundImage: const AssetImage(
                        GlowAvatar.kDefaultUserAvatarAsset,
                      ),
                      foregroundImage: AppImageProvider(post.userPhotoId!),
                      onForegroundImageError: (_, _) {},
                    ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  post.userName,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: AppFontSize.medium,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  relativeTime(post.createdAt),
                  style: TextStyle(
                    color: textPrimary.withValues(alpha: 0.55),
                    fontSize: AppFontSize.small,
                  ),
                ),
              ],
            ),
          ),
          if (widget.isOwner)
            OtterActionMenu(
              tooltip: '貼文選項',
              icon: Icons.more_vert_rounded,
              iconColor: textPrimary,
              actions: [
                OtterActionMenuAction(
                  value: 'edit',
                  label: '編輯',
                  icon: Icons.edit_outlined,
                  onTap: _isDeleting ? null : _editPost,
                ),
                OtterActionMenuAction(
                  value: 'delete',
                  label: '刪除',
                  icon: Icons.delete_outline_rounded,
                  destructive: true,
                  onTap: _isDeleting ? null : _confirmDelete,
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildImageSection(BuildContext context, int imageCount) {
    if (imageCount == 0) return const SizedBox.shrink();

    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 380,
          child: Stack(
            children: [
              PageView.builder(
                controller: _pageController,
                itemCount: imageCount,
                onPageChanged: (i) => setState(() => _currentPage = i),
                itemBuilder: (ctx, i) => _KeepAliveImagePage(
                  child: CachedAppImage(
                    id: _post.imageIds[i],
                    bucket: AppwriteConfig.postsBucketId,
                    width: double.infinity,
                    height: double.infinity,
                  ),
                ),
              ),
              if (imageCount > 1)
                Positioned(
                  top: 12,
                  right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                    ),
                    child: Text(
                      '${_currentPage + 1} / $imageCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: AppFontSize.small,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (imageCount > 1) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(imageCount, (i) {
              final active = i == _currentPage;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: active ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: active
                      ? DreamyColors.brand(context)
                      : DreamyColors.surface2(context).withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }

  Widget _buildCaptionSection(BuildContext context) {
    final textPrimary = DreamyColors.textPrimaryColor(context);
    final caption = _post.caption;
    final hasCaption = caption != null && caption.trim().isNotEmpty;

    return DriftGlassPanel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasCaption)
            Text(
              caption,
              style: TextStyle(
                color: textPrimary,
                fontSize: AppFontSize.medium,
                height: 1.65,
                letterSpacing: 0.3,
              ),
            )
          else
            Text(
              '沒有內文說明',
              style: TextStyle(
                color: textPrimary.withValues(alpha: 0.5),
                fontSize: AppFontSize.medium,
                fontStyle: FontStyle.italic,
              ),
            ),
          const SizedBox(height: 16),
          Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.schedule_rounded,
                size: 14,
                color: textPrimary.withValues(alpha: 0.45),
              ),
              const SizedBox(width: 6),
              Text(
                '發布於 ${_formatFullDate(_post.createdAt)}${_post.updatedAt.isAfter(_post.createdAt.add(const Duration(seconds: 1))) ? ' · 已編輯' : ''}',
                style: TextStyle(
                  color: textPrimary.withValues(alpha: 0.5),
                  fontSize: AppFontSize.small,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KeepAliveImagePage extends StatefulWidget {
  final Widget child;
  const _KeepAliveImagePage({required this.child});

  @override
  State<_KeepAliveImagePage> createState() => _KeepAliveImagePageState();
}

class _KeepAliveImagePageState extends State<_KeepAliveImagePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
