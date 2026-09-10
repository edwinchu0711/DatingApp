import 'package:dating_app/theme/app_typography.dart';
import '../widgets/cached_app_image.dart';
import '../widgets/chat_image_picker_sheet.dart';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/post_model.dart';
import '../services/appwrite_config.dart';
import '../services/image_optimization_service.dart';
import '../services/post_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';

class CreatePostPage extends StatefulWidget {
  final String userId;
  final String userName;
  final String? userPhotoId;
  final PostModel? editingPost;
  final PostService? postService;

  const CreatePostPage({
    super.key,
    required this.userId,
    required this.userName,
    this.userPhotoId,
    this.editingPost,
    this.postService,
  });

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage>
    with WidgetsBindingObserver {
  late final PostService _postService;
  final TextEditingController _captionController = TextEditingController();

  final List<PostMediaDraft> _media = [];
  final Map<String, Uint8List> _webPreviewBytes = {};
  bool _isUploading = false;
  int _uploaded = 0;
  int _total = 0;
  Object? _uploadError;
  List<String> _uploadedIds = [];

  static const int _maxImages = 5;
  bool get _isEditing => widget.editingPost != null;

  @override
  void initState() {
    super.initState();
    _postService = widget.postService ?? PostService();
    final editingPost = widget.editingPost;
    if (editingPost != null) {
      _captionController.text = editingPost.caption ?? '';
      _media.addAll(editingPost.imageIds.map(PostMediaDraft.existing));
    }
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _captionController.dispose();
    super.dispose();
  }

  Future<void> _pickFromWeb() async {
    final files = await ChatImagePickerSheet.pickMany(
      context,
      maxImages: _maxImages - _media.length,
    );
    await _addPickedImages(files);
  }

  Future<void> _addPickedImages(List<XFile> files) async {
    final remaining = _maxImages - _media.length;
    final selected = files
        .where((file) => !_media.any((item) => item.newFile?.path == file.path))
        .take(remaining)
        .toList();
    final previews = <String, Uint8List>{};
    if (kIsWeb) {
      for (final file in selected) {
        previews[file.path] = await file.readAsBytes();
      }
    }
    if (!mounted) return;
    setState(() {
      _media.addAll(selected.map(PostMediaDraft.picked));
      _webPreviewBytes.addAll(previews);
    });
  }

  void _removeImage(int index) {
    final removed = _media[index];
    setState(() {
      _media.removeAt(index);
      final path = removed.newFile?.path;
      if (path != null) _webPreviewBytes.remove(path);
    });
  }

  void _moveImage(int from, int to) {
    if (from == to || from < 0 || from >= _media.length) return;
    final safeTarget = to.clamp(0, _media.length - 1);
    setState(() {
      final item = _media.removeAt(from);
      _media.insert(safeTarget, item);
    });
  }

  Future<void> _publish({List<String>? resumeUploadedIds}) async {
    if (_media.isEmpty) return;
    final newImages = _media
        .map((item) => item.newFile)
        .whereType<XFile>()
        .toList(growable: false);
    setState(() {
      _isUploading = true;
      _uploadError = null;
      _uploaded = resumeUploadedIds?.length ?? 0;
      _total = _isEditing ? newImages.length : _media.length;
    });
    try {
      final caption = _captionController.text.trim();
      final editingPost = widget.editingPost;
      if (editingPost != null) {
        final updated = await _postService.updatePost(
          post: editingPost,
          caption: caption.isEmpty ? null : caption,
          media: List<PostMediaDraft>.unmodifiable(_media),
          onProgress: (u, t) {
            if (!mounted) return;
            setState(() {
              _uploaded = u;
              _total = t;
            });
          },
        );
        if (!mounted) return;
        Navigator.pop(context, updated);
        return;
      }
      await _postService.createPost(
        userId: widget.userId,
        userName: widget.userName,
        userPhotoId: widget.userPhotoId,
        caption: caption.isEmpty ? null : caption,
        images: newImages,
        resumeUploadedIds: resumeUploadedIds,
        onProgress: (u, t) {
          if (!mounted) return;
          setState(() {
            _uploaded = u;
            _total = t;
          });
        },
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } on PostUploadException catch (e) {
      debugPrint('Upload failed exception: $e');
      if (mounted) {
        setState(() {
          _uploadError = e;
          _uploadedIds = List.of(e.uploadedIds);
        });
      }
    } catch (e, stack) {
      debugPrint('Publish error: $e\n$stack');
      if (mounted) {
        setState(() {
          _uploadError = e;
        });
      }
    }
  }

  Future<void> _abandonUpload() async {
    if (!_isEditing && _uploadedIds.isNotEmpty) {
      await _postService.cleanupOrphans(_uploadedIds);
    }
    if (mounted) {
      setState(() {
        _isUploading = false;
        _uploadError = null;
        _uploadedIds = [];
        _uploaded = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: Stack(
          children: [
            SafeArea(
              child: Column(
                children: [
                  _buildAppBar(context),
                  Expanded(
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        kDriftContainerPaddingMobile,
                        8,
                        kDriftContainerPaddingMobile,
                        32,
                      ),
                      children: [
                        _buildUserHeaderCard(context),
                        const SizedBox(height: 12),
                        _buildCaptionCard(context),
                        const SizedBox(height: 12),
                        _buildMediaSection(context),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_isUploading) _buildUploadOverlay(context),
          ],
        ),
      ),
    );
  }

  Widget _buildAppBar(BuildContext context) {
    final canPublish = _media.isNotEmpty && !_isUploading;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Opacity(
            opacity: _isUploading ? 0.4 : 1.0,
            child: DriftGlassCircleButton(
              onTap: _isUploading ? null : () => Navigator.pop(context),
              icon: Icons.close_rounded,
              size: 40,
              iconColor: DreamyColors.textPrimaryColor(context),
            ),
          ),
          ShaderMask(
            shaderCallback: (bounds) => LinearGradient(
              colors: [
                DreamyColors.brand(context),
                DreamyColors.tertiary(context),
              ],
            ).createShader(bounds),
            child: Text(
              _isEditing ? '編輯貼文' : '發布新動態',
              style: TextStyle(
                color: Colors.white,
                fontSize: AppFontSize.large,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          _buildPublishButton(context, canPublish),
        ],
      ),
    );
  }

  Widget _buildPublishButton(BuildContext context, bool canPublish) {
    final brand = DreamyColors.brand(context);
    final tertiary = DreamyColors.tertiary(context);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: canPublish ? 1.0 : 0.45,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: canPublish ? _publish : null,
          borderRadius: BorderRadius.circular(24),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: canPublish
                  ? LinearGradient(
                      colors: [brand, tertiary],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              color: canPublish
                  ? null
                  : DreamyColors.surface2(context).withValues(alpha: 0.6),
              border: Border.all(
                color: canPublish
                    ? Colors.white.withValues(alpha: 0.3)
                    : DreamyColors.border(context).withValues(alpha: 0.3),
                width: 1,
              ),
              boxShadow: canPublish
                  ? DreamyColors.brandShadowFor(context)
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _isEditing ? '儲存' : '發布',
                  style: TextStyle(
                    color: canPublish
                        ? DreamyColors.brandForeground(context)
                        : DreamyColors.textSubColor(context),
                    fontSize: AppFontSize.medium,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.send_rounded,
                  size: 16,
                  color: canPublish
                      ? DreamyColors.brandForeground(context)
                      : DreamyColors.textSubColor(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUploadOverlay(BuildContext context) {
    final value = _total == 0 ? 0.0 : _uploaded / _total;
    final isError = _uploadError != null;
    final uploadFailure = _uploadError;
    final errorMessage =
        uploadFailure is PostUploadException &&
            uploadFailure.cause is ImageOptimizationException
        ? uploadFailure.cause.toString()
        : _isEditing
        ? '貼文未能儲存，原本內容沒有變更；請檢查連線後重試。'
        : '部分相片未能成功送出，請檢查網路連線狀態後重試。';

    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 32),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: DreamyColors.surface(context).withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.2),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: isError
                      ? Colors.redAccent.withValues(alpha: 0.25)
                      : DreamyColors.brand(context).withValues(alpha: 0.25),
                  blurRadius: 32,
                  spreadRadius: 3,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isError) ...[
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: DreamyColors.brand(
                            context,
                          ).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.cloud_upload_rounded,
                          color: DreamyColors.brand(context),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isEditing ? '正在儲存貼文...' : '正在發布貼文...',
                              style: TextStyle(
                                color: DreamyColors.textPrimaryColor(context),
                                fontSize: AppFontSize.medium,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _total == 0
                                  ? '正在更新貼文內容'
                                  : '已處理 $_uploaded / $_total 張相片',
                              style: TextStyle(
                                color: DreamyColors.textSubColor(context),
                                fontSize: AppFontSize.small,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: value > 0 ? value : null,
                      minHeight: 6,
                      color: DreamyColors.brand(context),
                      backgroundColor: DreamyColors.surface2(context),
                    ),
                  ),
                ] else ...[
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.cloud_off_rounded,
                          color: Colors.redAccent,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _isEditing ? '儲存未完成' : '發布未完成',
                          style: TextStyle(
                            color: DreamyColors.textPrimaryColor(context),
                            fontSize: AppFontSize.medium,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    errorMessage,
                    style: TextStyle(
                      color: DreamyColors.textSubColor(context),
                      fontSize: AppFontSize.medium,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _abandonUpload,
                        child: Text(
                          _isEditing ? '返回編輯' : '取消發布',
                          style: TextStyle(
                            color: DreamyColors.textSubColor(context),
                            fontSize: AppFontSize.medium,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () =>
                            _publish(resumeUploadedIds: _uploadedIds),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: DreamyColors.brand(context),
                          foregroundColor: DreamyColors.brandForeground(
                            context,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                        ),
                        child: Text(
                          _isEditing ? '重試儲存' : '重試上傳',
                          style: TextStyle(
                            fontSize: AppFontSize.medium,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUserHeaderCard(BuildContext context) {
    return DriftCard(
      radius: 6,
      padding: const EdgeInsets.all(14),
      fill: DreamyColors.surface(context).withValues(alpha: 0.75),
      child: _buildUserHeader(context),
    );
  }

  Widget _buildCaptionCard(BuildContext context) {
    return DriftCard(
      radius: 6,
      padding: const EdgeInsets.all(16),
      fill: DreamyColors.surface(context).withValues(alpha: 0.75),
      child: _buildCaptionField(context),
    );
  }

  Widget _buildUserHeader(BuildContext context) {
    final userPhotoId = widget.userPhotoId;

    Widget avatarImage;
    if (userPhotoId != null && userPhotoId.isNotEmpty) {
      avatarImage = CachedAppImage(id: userPhotoId, fit: BoxFit.cover);
    } else {
      avatarImage = Image.asset(
        GlowAvatar.kDefaultUserAvatarAsset,
        fit: BoxFit.cover,
      );
    }

    return Row(
      children: [
        GlowAvatar(
          size: 44,
          child: ClipOval(child: SizedBox.expand(child: avatarImage)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.userName,
                style: TextStyle(
                  color: DreamyColors.textPrimaryColor(context),
                  fontSize: AppFontSize.medium,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  VibeTag('個人動態', icon: Icons.public_rounded, filled: false),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCaptionField(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _captionController,
      builder: (ctx, value, _) {
        final length = value.text.length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SystemInputField(
              controller: _captionController,
              maxLength: 2000,
              maxLines: 5,
              minLines: 3,
              hint: '寫下這一刻的想法，或是這些照片背後的故事...',
              fontSize: AppFontSize.medium,
              counterText: '',
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '$length / 2000',
                style: TextStyle(
                  color: length > 1800
                      ? DreamyColors.brand(context)
                      : DreamyColors.textSubColor(
                          context,
                        ).withValues(alpha: 0.5),
                  fontSize: AppFontSize.small,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMediaSection(BuildContext context) {
    return _media.isEmpty
        ? _buildInlinePhotoGridSection(context)
        : _buildSelectedGalleryCard(context);
  }

  Widget _buildInlinePhotoGridSection(BuildContext context) {
    return DriftCard(
      radius: 16,
      padding: const EdgeInsets.all(20),
      fill: DreamyColors.surface(context).withValues(alpha: 0.88),
      border: Border.all(
        color: DreamyColors.brand(context).withValues(alpha: 0.32),
        width: 1.2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            child: Container(
              width: 58,
              height: 58,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: DreamyColors.brand(context).withValues(alpha: 0.13),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.add_photo_alternate_outlined,
                size: 30,
                color: DreamyColors.brand(context),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '加入 1–5 張照片',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: DreamyColors.textPrimaryColor(context),
              fontSize: AppFontSize.medium,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '從相簿挑選這一刻，選好後再一次加入貼文。',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: DreamyColors.textSubColor(context),
              fontSize: AppFontSize.small,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          GlowButton(
            onPressed: _pickFromWeb,
            height: 48,
            radius: 16,
            icon: Icons.photo_library_outlined,
            child: const Text('選擇照片'),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedGalleryCard(BuildContext context) {
    return DriftCard(
      radius: 16,
      padding: const EdgeInsets.all(16),
      fill: DreamyColors.surface(context).withValues(alpha: 0.88),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.photo_library_rounded,
                    size: 18,
                    color: DreamyColors.brand(context),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '相片預覽',
                    style: TextStyle(
                      color: DreamyColors.textPrimaryColor(context),
                      fontSize: AppFontSize.medium,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: DreamyColors.brand(
                        context,
                      ).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${_media.length} / $_maxImages',
                      style: TextStyle(
                        color: DreamyColors.brand(context),
                        fontSize: AppFontSize.small,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 560 ? 5 : 3;
              final count =
                  _media.length + (_media.length < _maxImages ? 1 : 0);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: count,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemBuilder: (ctx, i) => i < _media.length
                    ? _buildImageThumbnailItem(context, i)
                    : _buildAddMoreTile(context),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildImageThumbnailItem(BuildContext context, int index) {
    final item = _media[index];
    final imagePath = item.newFile?.path;
    final webBytes = imagePath == null ? null : _webPreviewBytes[imagePath];

    Widget preview;
    if (item.existingId != null) {
      preview = CachedAppImage(
        id: item.existingId!,
        bucket: AppwriteConfig.postsBucketId,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
      );
    } else if (kIsWeb && webBytes != null) {
      preview = Image.memory(
        webBytes,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
      );
    } else {
      preview = Image.file(
        File(imagePath!),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
      );
    }

    final tile = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: DreamyColors.border(context).withValues(alpha: 0.6),
        ),
        boxShadow: DreamyColors.brandShadowFor(context),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(11), child: preview),
          Positioned(
            left: 6,
            top: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '${index + 1}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: AppFontSize.small,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          // Remove button
          Positioned(
            right: 4,
            top: 4,
            child: DriftGlassCircleButton(
              onTap: () => _removeImage(index),
              icon: Icons.close_rounded,
              size: 24,
              iconColor: Colors.white,
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 5,
            child: Icon(
              Icons.drag_indicator_rounded,
              size: 18,
              color: Colors.white,
              shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
            ),
          ),
        ],
      ),
    );

    return DragTarget<int>(
      onWillAcceptWithDetails: (details) => details.data != index,
      onAcceptWithDetails: (details) => _moveImage(details.data, index),
      builder: (context, candidates, rejected) => LongPressDraggable<int>(
        data: index,
        feedback: Material(
          color: Colors.transparent,
          child: SizedBox(width: 96, height: 96, child: tile),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: tile),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: candidates.isEmpty
                ? null
                : Border.all(color: DreamyColors.brand(context), width: 2),
          ),
          child: tile,
        ),
      ),
    );
  }

  Widget _buildAddMoreTile(BuildContext context) {
    return InkWell(
      onTap: _pickFromWeb,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: DreamyColors.surface2(context).withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: DreamyColors.brand(context).withValues(alpha: 0.4),
            width: 1.5,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.add_rounded,
              size: 28,
              color: DreamyColors.brand(context),
            ),
            const SizedBox(height: 4),
            Text(
              '新增相片',
              style: TextStyle(
                color: DreamyColors.brand(context),
                fontSize: AppFontSize.small,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
