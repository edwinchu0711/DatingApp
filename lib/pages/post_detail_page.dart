import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/post_model.dart';
import '../services/auth_service.dart';
import '../services/post_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';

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
  final PostService? postService;

  const PostDetailPage({
    super.key,
    required this.post,
    this.isOwner = false,
    this.onDeleted,
    this.postService,
  });

  @override
  State<PostDetailPage> createState() => _PostDetailPageState();
}

class _PostDetailPageState extends State<PostDetailPage> {
  late final PostService _postService;
  final AuthService _authService = AuthService();
  final PageController _pageController = PageController();

  int _currentPage = 0;
  bool _isLoadingImages = true;
  bool _isDeleting = false;
  List<Uint8List> _imageBytesList = [];

  @override
  void initState() {
    super.initState();
    _postService = widget.postService ?? PostService();
    _loadImages();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadImages() async {
    try {
      final results = await Future.wait(
        widget.post.imageIds.map((id) => _postService.getImageBytes(id)),
      );
      if (!mounted) return;
      setState(() {
        _imageBytesList = results.map((b) => Uint8List.fromList(b)).toList();
        _isLoadingImages = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _imageBytesList = [];
        _isLoadingImages = false;
      });
    }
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
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          '刪除後無法復原，照片與貼文內容會一起移除。',
          style: TextStyle(
            color: DreamyColors.textPrimaryColor(
              context,
            ).withValues(alpha: 0.8),
            fontSize: 14,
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
      await _postService.deletePost(
        post: widget.post,
        userId: widget.post.userId,
      );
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
    final post = widget.post;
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
                            if (widget.isOwner) ...[
                              const SizedBox(height: 24),
                              _buildDeleteAction(context),
                            ],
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
    final post = widget.post;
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
                  : FutureBuilder<List<int>>(
                      future: _authService.getProfilePhotoBytes(
                        post.userPhotoId!,
                      ),
                      builder: (ctx, snap) {
                        if (snap.hasData) {
                          return CircleAvatar(
                            radius: 18,
                            backgroundImage: MemoryImage(
                              Uint8List.fromList(snap.data!),
                            ),
                          );
                        }
                        return const CircleAvatar(
                          radius: 18,
                          backgroundImage: AssetImage(
                            'assets/images/NavBar 使用者主頁.webp',
                          ),
                        );
                      },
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
                    fontSize: 15,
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
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          if (widget.isOwner) ...[
            const SizedBox(width: 8),
            DriftGlassCircleButton(
              onTap: _isDeleting ? () {} : _confirmDelete,
              icon: Icons.delete_outline_rounded,
              size: 38,
              iconColor: Theme.of(context).colorScheme.error,
            ),
          ],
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
              if (_isLoadingImages)
                Container(
                  color: DreamyColors.surface2(context),
                  child: const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                PageView.builder(
                  controller: _pageController,
                  itemCount: imageCount,
                  onPageChanged: (i) => setState(() => _currentPage = i),
                  itemBuilder: (ctx, i) {
                    if (i < _imageBytesList.length &&
                        _imageBytesList[i].isNotEmpty) {
                      return _KeepAliveImagePage(
                        child: Image.memory(
                          _imageBytesList[i],
                          fit: BoxFit.cover,
                          width: double.infinity,
                          height: double.infinity,
                          gaplessPlayback: true,
                        ),
                      );
                    }
                    return _KeepAliveImagePage(
                      child: Container(
                        color: DreamyColors.surface2(context),
                        child: Icon(
                          Icons.broken_image_outlined,
                          size: 48,
                          color: DreamyColors.textPrimaryColor(
                            context,
                          ).withValues(alpha: 0.4),
                        ),
                      ),
                    );
                  },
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
                        fontSize: 12,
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
    final caption = widget.post.caption;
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
                fontSize: 15,
                height: 1.65,
                letterSpacing: 0.3,
              ),
            )
          else
            Text(
              '沒有內文說明',
              style: TextStyle(
                color: textPrimary.withValues(alpha: 0.5),
                fontSize: 14,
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
                '發布於 ${_formatFullDate(widget.post.createdAt)}',
                style: TextStyle(
                  color: textPrimary.withValues(alpha: 0.5),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDeleteAction(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 14),
          side: BorderSide(
            color: Theme.of(context).colorScheme.error.withValues(alpha: 0.5),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        onPressed: _isDeleting ? null : _confirmDelete,
        icon: Icon(
          Icons.delete_outline_rounded,
          color: Theme.of(context).colorScheme.error,
        ),
        label: Text(
          '刪除這篇貼文',
          style: TextStyle(
            color: Theme.of(context).colorScheme.error,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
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
