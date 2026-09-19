import 'package:dating_app/theme/app_typography.dart';
import 'cached_app_image.dart';
import '../services/appwrite_config.dart';

import 'package:flutter/material.dart';
import 'package:appwrite/models.dart' as models;

import '../models/post_model.dart';
import '../navigation/app_page_route.dart';
import '../pages/post_detail_page.dart';
import '../services/post_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import 'custom_widgets.dart';

Future<void> showPostDetailModal(
  BuildContext context, {
  required PostModel post,
  required bool isOwner,
  required VoidCallback onDeleted,
  ValueChanged<PostModel>? onUpdated,
  required PostService postService,
  Future<models.Document> Function(String userId)? profileLoader,
}) async {
  await Navigator.push(
    context,
    AppPageRoute(
      builder: (ctx) => PostDetailPage(
        post: post,
        isOwner: isOwner,
        onDeleted: onDeleted,
        onUpdated: onUpdated,
        postService: postService,
        profileLoader: profileLoader,
      ),
    ),
  );
}

class _PostDetailModal extends StatefulWidget {
  final PostModel post;
  final List<List<int>> imageBytesList;
  final bool isOwner;
  final VoidCallback onDeleted;
  final PostService postService;

  const _PostDetailModal({
    required this.post,
    required this.imageBytesList,
    required this.isOwner,
    required this.onDeleted,
    required this.postService,
  });

  @override
  State<_PostDetailModal> createState() => _PostDetailModalState();
}

class _PostDetailModalState extends State<_PostDetailModal> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  bool _isDeleting = false;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final imageCount = post.imageIds.length;
    final screenH = MediaQuery.of(context).size.height;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 380, maxHeight: screenH * 0.88),
          child: SingleChildScrollView(
            child: DriftCard(
              radius: 28,
              fill: DreamyColors.surface2(context),
              padding: EdgeInsets.zero,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHeader(context),
                  const SizedBox(height: 8),
                  _buildCarousel(context, imageCount),
                  if (imageCount > 1) ...[
                    const SizedBox(height: 8),
                    _buildDots(imageCount),
                  ],
                  if (post.caption != null && post.caption!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _buildCaption(context),
                  ],
                  if (widget.isOwner) ...[
                    const SizedBox(height: 12),
                    _buildDeleteButton(context),
                  ],
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final post = widget.post;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
      child: Row(
        children: [
          if (post.userPhotoId != null)
            // avatar via FutureBuilder omitted (use placeholder icon)
            const Icon(Icons.account_circle, size: 32, color: kDriftPrimary)
          else
            const Icon(Icons.account_circle, size: 32, color: kDriftPrimary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  post.userName,
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    fontSize: AppFontSize.medium,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  relativeTime(post.createdAt),
                  style: TextStyle(
                    color: DreamyColors.textSubColor(context),
                    fontSize: AppFontSize.small,
                  ),
                ),
              ],
            ),
          ),
          DriftGlassCircleButton(
            onTap: () => Navigator.pop(context),
            icon: Icons.close_rounded,
            size: 28,
            iconColor: DreamyColors.textPrimaryColor(context),
          ),
        ],
      ),
    );
  }

  Widget _buildCarousel(BuildContext context, int imageCount) {
    return SizedBox(
      width: double.infinity,
      height: 300, // 4:5 relative to ~240 width inside padding
      child: PageView.builder(
        controller: _pageController,
        itemCount: imageCount,
        onPageChanged: (i) => setState(() => _currentPage = i),
        itemBuilder: (ctx, i) {
          if (i < widget.imageBytesList.length &&
              widget.imageBytesList[i].isNotEmpty) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image(
                image: AppImageProvider(
                  widget.post.imageIds[i],
                  bucket: AppwriteConfig.postsBucketId,
                ),
                gaplessPlayback: true,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
              ),
            );
          }
          return ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Container(
              color: DreamyColors.surface(context),
              child: Icon(
                Icons.broken_image_outlined,
                size: 48,
                color: DreamyColors.textSubColor(context),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDots(int imageCount) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(imageCount, (i) {
        final active = i == _currentPage;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: active ? 16 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: active
                ? DreamyColors.brand(context)
                : DreamyColors.surface2(context).withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(3),
          ),
        );
      }),
    );
  }

  Widget _buildCaption(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(
        widget.post.caption!,
        style: TextStyle(
          color: DreamyColors.textPrimaryColor(context),
          fontSize: AppFontSize.medium,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _buildDeleteButton(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _isDeleting ? null : _confirmDelete,
          icon: Icon(
            Icons.delete_outline,
            color: Theme.of(context).colorScheme.error,
          ),
          label: Text(
            '刪除貼文',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DreamyColors.surface(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('確定要刪除這篇貼文嗎？'),
        content: const Text('刪除後無法復原，照片與貼文會一起移除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _isDeleting = true);
    try {
      await widget.postService.deletePost(
        post: widget.post,
        userId: widget.post.userId,
      );
      if (!mounted) return;
      Navigator.pop(context); // close modal
      widget.onDeleted();
    } catch (_) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: DreamyColors.surface(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: const Text('刪除沒能完成'),
          content: const Text('請稍後再試一次。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('好'),
            ),
          ],
        ),
      );
    }
  }
}
