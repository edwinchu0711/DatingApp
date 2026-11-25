import 'package:dating_app/theme/app_typography.dart';
import '../widgets/cached_app_image.dart';
import '../widgets/chat_image_picker_sheet.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/post_model.dart';
import '../services/appwrite_config.dart';
import '../services/image_optimization_service.dart';
import '../services/post_service.dart';
import '../services/app_voice/app_voice_draft_store.dart';
import '../services/app_voice/app_voice_interaction.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_scope.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';

typedef RecentPostPhotoPicker = Future<List<XFile>> Function(int count);
typedef PositionedPostPhotoPicker =
    Future<List<XFile>> Function(List<int> positions);

class CreatePostPage extends StatefulWidget {
  final String userId;
  final String userName;
  final String? userPhotoId;
  final PostModel? editingPost;
  final PostService? postService;
  final String? initialCaption;
  final bool skipDraftRestore;
  final RecentPostPhotoPicker? recentPhotoPicker;
  final PositionedPostPhotoPicker? positionedPhotoPicker;
  final int? initialRecentPhotoCount;
  final List<int>? initialRecentPhotoPositions;
  final ValueChanged<AppVoiceActionResult>? onInitialRecentPhotoResult;

  const CreatePostPage({
    super.key,
    required this.userId,
    required this.userName,
    this.userPhotoId,
    this.editingPost,
    this.postService,
    this.initialCaption,
    this.skipDraftRestore = false,
    this.recentPhotoPicker,
    this.positionedPhotoPicker,
    this.initialRecentPhotoCount,
    this.initialRecentPhotoPositions,
    this.onInitialRecentPhotoResult,
  });

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage>
    with WidgetsBindingObserver
    implements AppVoicePageScope {
  late final PostService _postService;
  final TextEditingController _captionController = TextEditingController();

  final List<PostMediaDraft> _media = [];
  final Map<String, Uint8List> _webPreviewBytes = {};
  bool _isUploading = false;
  int _uploaded = 0;
  int _total = 0;
  Object? _uploadError;
  List<String> _uploadedIds = [];
  Timer? _draftSaveDebounce;
  Future<void> _draftSaveQueue = Future<void>.value();
  int _voiceRevision = 0;
  bool _applyingVoiceDraft = false;

  static const int _maxImages = 5;
  bool get _isEditing => widget.editingPost != null;

  @override
  AppVoicePageContext get voiceContext => AppVoicePageContext(
    scope: 'post',
    revision: _voiceRevision,
    mediaCount: _media.length,
    canPublish: _media.isNotEmpty && !_isUploading,
  );

  @override
  void initState() {
    super.initState();
    _postService = widget.postService ?? PostService();
    final editingPost = widget.editingPost;
    if (editingPost != null) {
      _captionController.text = editingPost.caption ?? '';
      _media.addAll(editingPost.imageIds.map(PostMediaDraft.existing));
    } else if (widget.initialCaption?.trim().isNotEmpty == true) {
      _captionController.text = widget.initialCaption!.trim();
    }
    _captionController.addListener(_onDraftChanged);
    AppVoiceScopeRegistry.instance.register(this);
    if (!_isEditing &&
        !widget.skipDraftRestore &&
        widget.initialCaption?.trim().isNotEmpty != true) {
      unawaited(_restoreDraft().whenComplete(_selectInitialRecentPhotos));
    } else if (!_isEditing) {
      _scheduleDraftSave();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_selectInitialRecentPhotos());
      });
    }
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppVoiceScopeRegistry.instance.unregister(this);
    _draftSaveDebounce?.cancel();
    _captionController.removeListener(_onDraftChanged);
    _captionController.dispose();
    super.dispose();
  }

  void _onDraftChanged() {
    if (_applyingVoiceDraft) return;
    _voiceRevision++;
    AppVoiceScopeRegistry.instance.changed(this);
    _scheduleDraftSave();
  }

  void _markDraftChanged() {
    _voiceRevision++;
    AppVoiceScopeRegistry.instance.changed(this);
    _scheduleDraftSave();
  }

  Future<void> _restoreDraft() async {
    final draft = await AppVoicePostDraftStore.load(widget.userId);
    if (!mounted || draft == null) return;
    _applyingVoiceDraft = true;
    setState(() {
      _captionController.text = draft.caption;
      _media.addAll(draft.images.map(PostMediaDraft.picked));
      _voiceRevision++;
    });
    _applyingVoiceDraft = false;
    AppVoiceScopeRegistry.instance.changed(this);
  }

  void _scheduleDraftSave() {
    if (_isEditing) return;
    _draftSaveDebounce?.cancel();
    _draftSaveDebounce = Timer(const Duration(milliseconds: 500), () {
      final files = _media
          .map((item) => item.newFile)
          .whereType<XFile>()
          .toList(growable: false);
      final caption = _captionController.text;
      _draftSaveQueue = _draftSaveQueue
          .then(
            (_) => AppVoicePostDraftStore.save(
              userId: widget.userId,
              caption: caption,
              images: files,
            ).then((_) {}),
          )
          .catchError((Object _) {});
    });
  }

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    if (action.baseRevision != _voiceRevision) {
      return const AppVoiceActionResult.failure('貼文草稿剛剛有變更，請重新提出操作。');
    }
    if (action.intent == 'post.select_recent_photos') {
      final rawPositions = action.arguments['positions'];
      final positions = rawPositions is List
          ? rawPositions
                .whereType<int>()
                .where((position) => position >= 1 && position <= 20)
                .toSet()
                .take(_maxImages)
                .toList(growable: false)
          : const <int>[];
      if (rawPositions is List && positions.length != rawPositions.length) {
        return const AppVoiceActionResult.failure('照片序號無效，請說第一到第二十張。');
      }
      final requested = action.arguments['count'];
      final parsedCount = requested is int
          ? requested
          : int.tryParse(requested?.toString() ?? '');
      final count = (positions.isNotEmpty ? positions.length : parsedCount ?? 3)
          .clamp(1, _maxImages)
          .toInt();
      return _selectRecentPhotos(
        count,
        positions: positions.isEmpty ? null : positions,
      );
    }
    if (action.intent == 'post.request_publish') {
      if (_media.isEmpty) {
        return const AppVoiceActionResult.failure('請先選擇一到五張圖片。');
      }
      if (_isUploading) {
        return const AppVoiceActionResult.failure('貼文正在上傳，請稍候。');
      }
      final published = await _publish();
      return published
          ? const AppVoiceActionResult.success('發布完成了。')
          : const AppVoiceActionResult.failure('發布沒有完成，草稿仍然保留。');
    }
    if ({
      'post.open_draft',
      'post.replace_caption',
      'post.append_caption',
    }.contains(action.intent)) {
      final caption = action.arguments['caption']?.toString().trim() ?? '';
      if (caption.isEmpty) {
        return const AppVoiceActionResult.failure('貼文內容是空的。');
      }
      final nextCaption = action.intent == 'post.append_caption'
          ? '${_captionController.text.trim()}\n\n$caption'.trim()
          : caption;
      _applyingVoiceDraft = true;
      final interaction = AppVoiceInteractionController.instance;
      if (interaction.animationsEnabled) {
        await interaction.waitForAnchor('voice.post.caption');
      }
      await interaction.typeText(
        _captionController,
        nextCaption,
        anchorIds: const <String>['voice.post.caption'],
        tapFirst: true,
      );
      if (!mounted) {
        _applyingVoiceDraft = false;
        return const AppVoiceActionResult.failure('貼文頁已關閉，草稿沒有繼續修改。');
      }
      setState(() => _voiceRevision++);
      _applyingVoiceDraft = false;
      AppVoiceScopeRegistry.instance.changed(this);
      _scheduleDraftSave();
      return const AppVoiceActionResult.success('貼文草稿已更新。');
    }
    return const AppVoiceActionResult.failure('這個貼文操作目前不支援。');
  }

  Future<void> _selectInitialRecentPhotos() async {
    final count = widget.initialRecentPhotoCount;
    final positions = widget.initialRecentPhotoPositions;
    final callback = widget.onInitialRecentPhotoResult;
    if (!mounted || (count == null && positions == null) || callback == null) {
      return;
    }
    callback(
      await _selectRecentPhotos(
        (positions?.length ?? count ?? 1).clamp(1, _maxImages).toInt(),
        positions: positions,
      ),
    );
  }

  Future<AppVoiceActionResult> _selectRecentPhotos(
    int count, {
    List<int>? positions,
  }) async {
    await AppVoiceInteractionController.instance.animateTap(
      anchorIds: const <String>['voice.post.photos'],
    );
    if (kIsWeb) {
      return const AppVoiceActionResult.failure('Web 版不能自動讀取最近照片，請手動選擇。');
    }
    final remaining = _maxImages - _media.length;
    if (remaining <= 0) {
      return const AppVoiceActionResult.failure('這篇貼文已經有五張圖片。');
    }
    try {
      final before = _media.length;
      final requestedCount = count.clamp(1, remaining).toInt();
      final requestedPositions = positions
          ?.where((position) => position >= 1 && position <= 20)
          .toSet()
          .take(requestedCount)
          .toList(growable: false);
      final files = requestedPositions != null && requestedPositions.isNotEmpty
          ? widget.positionedPhotoPicker == null
                ? await ChatImagePickerSheet.pickRecent(
                    positions: requestedPositions,
                  )
                : await widget.positionedPhotoPicker!(requestedPositions)
          : widget.recentPhotoPicker == null
          ? await ChatImagePickerSheet.pickRecent(count: requestedCount)
          : await widget.recentPhotoPicker!(requestedCount);
      if (files.isEmpty) {
        return const AppVoiceActionResult.failure('相簿裡沒有可讀取的最近照片。');
      }
      await _addPickedImages(files);
      final added = _media.length - before;
      if (added <= 0) {
        return const AppVoiceActionResult.failure('最近的照片已經在這篇草稿裡。');
      }
      final selection = requestedPositions == null || requestedPositions.isEmpty
          ? '最近的 $added 張照片'
          : '第 ${requestedPositions.join('、')} 張照片';
      return AppVoiceActionResult.success('已從相簿選取$selection。若要發布，仍需說「確認發布」。');
    } catch (error) {
      final value = error.toString();
      if (value.contains('photo_permission_denied')) {
        return const AppVoiceActionResult.failure('需要先在系統視窗允許相簿照片權限。');
      }
      if (value.contains('recent_photos_not_supported')) {
        return const AppVoiceActionResult.failure('為遵守相簿隱私政策，請直接點擊「選擇照片」挑選。');
      }
      if (value.contains('photo_position_unavailable')) {
        return const AppVoiceActionResult.failure('相簿中沒有這個序號的照片。');
      }
      return const AppVoiceActionResult.failure('目前無法讀取最近照片，請稍後再試。');
    }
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
    _markDraftChanged();
  }

  void _removeImage(int index) {
    final removed = _media[index];
    setState(() {
      _media.removeAt(index);
      final path = removed.newFile?.path;
      if (path != null) _webPreviewBytes.remove(path);
    });
    _markDraftChanged();
  }

  void _moveImage(int from, int to) {
    if (from == to || from < 0 || from >= _media.length) return;
    final safeTarget = to.clamp(0, _media.length - 1);
    setState(() {
      final item = _media.removeAt(from);
      _media.insert(safeTarget, item);
    });
    _markDraftChanged();
  }

  Future<bool> _publish({List<String>? resumeUploadedIds}) async {
    if (_media.isEmpty) return false;
    _draftSaveDebounce?.cancel();
    await _draftSaveQueue;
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
        if (!mounted) return true;
        await AppVoicePostDraftStore.clear(widget.userId);
        if (!mounted) return true;
        Navigator.pop(context, updated);
        return true;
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
      if (!mounted) return true;
      await AppVoicePostDraftStore.clear(widget.userId);
      if (!mounted) return true;
      Navigator.pop(context, true);
      return true;
    } on PostUploadException catch (e) {
      debugPrint('Upload failed exception: $e');
      if (mounted) {
        setState(() {
          _uploadError = e;
          _uploadedIds = List.of(e.uploadedIds);
        });
        _scheduleDraftSave();
      }
    } catch (e, stack) {
      debugPrint('Publish error: $e\n$stack');
      if (mounted) {
        setState(() {
          _uploadError = e;
        });
        _scheduleDraftSave();
      }
    }
    return false;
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
            AppVoiceInteractionAnchor(
              anchorIds: const <String>[
                'voice.post.caption',
                'voice.intent.post.open_draft',
                'voice.intent.post.replace_caption',
                'voice.intent.post.append_caption',
              ],
              textController: _captionController,
              child: SystemInputField(
                controller: _captionController,
                maxLength: 2000,
                maxLines: 5,
                minLines: 3,
                hint: '寫下這一刻的想法，或是這些照片背後的故事...',
                fontSize: AppFontSize.medium,
                counterText: '',
              ),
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
          AppVoiceInteractionAnchor(
            anchorIds: const <String>[
              'voice.post.photos',
              'voice.intent.post.select_recent_photos',
            ],
            child: GlowButton(
              onPressed: _pickFromWeb,
              height: 48,
              radius: 16,
              icon: Icons.photo_library_outlined,
              child: const Text('選擇照片'),
            ),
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
    return AppVoiceInteractionAnchor(
      anchorIds: const <String>['voice.post.photos'],
      child: InkWell(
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
      ),
    );
  }
}
