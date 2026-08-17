import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../models/post_model.dart';
import '../services/auth_service.dart';
import '../services/post_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';

class CreatePostPage extends StatefulWidget {
  final String userId;
  final String userName;
  final String? userPhotoId;

  const CreatePostPage({
    super.key,
    required this.userId,
    required this.userName,
    this.userPhotoId,
  });

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage>
    with WidgetsBindingObserver {
  final PostService _postService = PostService();
  final AuthService _authService = AuthService();
  final TextEditingController _captionController = TextEditingController();

  final List<XFile> _selectedImages = [];
  final List<String> _selectedAssetIds = [];
  final Map<String, Uint8List> _webPreviewBytes = {};
  List<AssetPathEntity> _albums = [];
  AssetPathEntity? _selectedAlbum;
  List<AssetEntity> _assets = [];
  bool _isLoadingAssets = true;
  bool _hasPhotoPermission = false;
  bool _isUploading = false;
  int _uploaded = 0;
  int _total = 0;
  Object? _uploadError;
  List<String> _uploadedIds = [];

  static const int _maxImages = 5;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (kIsWeb) {
      _isLoadingAssets = false;
    } else {
      _loadPhotos();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _captionController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !kIsWeb) {
      _loadPhotos();
    }
  }

  int _getAlbumPriority(AssetPathEntity album) {
    final name = album.name.toLowerCase();
    if (album.isAll) return 0;
    if (name.contains('camera') ||
        name.contains('相機') ||
        name.contains('dcim')) {
      return 1;
    }
    if (name.contains('screenshot') ||
        name.contains('截圖') ||
        name.contains('螢幕')) {
      return 2;
    }
    if (name.contains('download') || name.contains('下載')) {
      return 3;
    }
    return 10;
  }

  Future<void> _loadPhotos() async {
    if (!mounted) return;
    setState(() => _isLoadingAssets = true);
    try {
      final PermissionState ps = await PhotoManager.requestPermissionExtend();

      final albums = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        hasAll: true,
        filterOption: FilterOptionGroup(
          orders: [
            const OrderOption(type: OrderOptionType.createDate, asc: false),
          ],
        ),
      );

      if (albums.isNotEmpty) {
        _hasPhotoPermission = true;

        // Sort albums by priority: Recents -> Camera -> Screenshots -> Downloads -> Others
        albums.sort((a, b) {
          final pA = _getAlbumPriority(a);
          final pB = _getAlbumPriority(b);
          if (pA != pB) return pA.compareTo(pB);
          return a.name.compareTo(b.name);
        });

        _albums = albums;

        // Default to Recents / All Photos album (the first album in sorted list)
        _selectedAlbum = albums.first;

        final assets = await _selectedAlbum!.getAssetListPaged(
          page: 0,
          size: 150,
        );
        assets.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));

        if (mounted) {
          setState(() {
            _assets = assets;
            _isLoadingAssets = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _hasPhotoPermission = ps.isAuth;
            _assets = [];
            _isLoadingAssets = false;
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading assets: $e');
      if (mounted) {
        setState(() {
          _isLoadingAssets = false;
        });
      }
    }
  }

  Future<void> _pickFromWeb() async {
    final remaining = _maxImages - _selectedImages.length;
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('最多只能選擇 5 張相片'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    try {
      final picked = await ImagePicker().pickMultiImage(
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
        limit: remaining,
      );
      if (picked.isEmpty || !mounted) return;
      final newImages = picked.take(remaining).toList();
      final bytes = <String, Uint8List>{};
      for (final f in newImages) {
        try {
          bytes[f.path] = await f.readAsBytes();
        } catch (e) {
          debugPrint('Web image read error: $e');
        }
      }
      if (!mounted) return;
      setState(() {
        _selectedImages.addAll(newImages);
        for (final entry in bytes.entries) {
          _webPreviewBytes[entry.key] = entry.value;
        }
      });
    } catch (e) {
      debugPrint('Web multi-pick error: $e');
    }
  }

  Future<void> _openSettingsAndRetry() async {
    await PhotoManager.openSetting();
    await _loadPhotos();
  }

  Future<void> _switchAlbum(AssetPathEntity album) async {
    setState(() {
      _selectedAlbum = album;
      _isLoadingAssets = true;
    });
    Navigator.pop(context);
    try {
      final assets = await album.getAssetListPaged(page: 0, size: 150);
      assets.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
      if (mounted) {
        setState(() {
          _assets = assets;
          _isLoadingAssets = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingAssets = false;
        });
      }
    }
  }

  Future<File> _ensureJpgFormat(File file) async {
    final path = file.path.toLowerCase();
    final isHeic = path.endsWith('.heic') || path.endsWith('.heif');
    if (!isHeic && (path.endsWith('.jpg') || path.endsWith('.jpeg'))) {
      return file;
    }

    try {
      final tempDir = Directory.systemTemp;
      final targetPath =
          '${tempDir.path}/img_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final XFile? compressedFile =
          await FlutterImageCompress.compressAndGetFile(
            file.path,
            targetPath,
            format: CompressFormat.jpeg,
            quality: 90,
          );
      if (compressedFile != null) {
        return File(compressedFile.path);
      }
    } catch (e) {
      debugPrint('Image compression / HEIC conversion error: $e');
    }
    return file;
  }

  Future<void> _toggleAssetSelection(AssetEntity entity) async {
    final existingIndex = _selectedAssetIds.indexOf(entity.id);
    if (existingIndex != -1) {
      setState(() {
        _selectedAssetIds.removeAt(existingIndex);
        if (existingIndex < _selectedImages.length) {
          _selectedImages.removeAt(existingIndex);
        }
      });
    } else {
      if (_selectedImages.length >= _maxImages) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('最多只能選擇 $_maxImages 張相片'),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
        return;
      }
      final rawFile = await entity.file ?? await entity.originFile;
      if (rawFile != null) {
        final file = await _ensureJpgFormat(rawFile);
        final path = file.path;
        final rawName =
            entity.title ??
            (path.contains('/') ? path.split('/').last : 'photo.jpg');
        final name = rawName.replaceAll(
          RegExp(r'\.heic$', caseSensitive: false),
          '.jpg',
        );
        setState(() {
          _selectedAssetIds.add(entity.id);
          _selectedImages.add(
            XFile(path, name: name.isNotEmpty ? name : 'photo.jpg'),
          );
        });
      }
    }
  }

  void _removeImage(int index) {
    final removed = _selectedImages[index];
    setState(() {
      _selectedImages.removeAt(index);
      if (index < _selectedAssetIds.length) {
        _selectedAssetIds.removeAt(index);
      }
      _webPreviewBytes.remove(removed.path);
    });
  }

  Future<void> _publish({List<String>? resumeUploadedIds}) async {
    if (_selectedImages.isEmpty) return;
    setState(() {
      _isUploading = true;
      _uploadError = null;
      _uploaded = resumeUploadedIds?.length ?? 0;
      _total = _selectedImages.length;
    });
    try {
      await _postService.createPost(
        userId: widget.userId,
        userName: widget.userName,
        userPhotoId: widget.userPhotoId,
        caption: _captionController.text.trim().isEmpty
            ? null
            : _captionController.text.trim(),
        images: _selectedImages,
        resumeUploadedIds: resumeUploadedIds,
        onProgress: (u, t) => setState(() {
          _uploaded = u;
          _total = t;
        }),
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
    if (_uploadedIds.isNotEmpty) {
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
    final canPublish = _selectedImages.isNotEmpty && !_isUploading;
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
            child: const Text(
              '發布新動態',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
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
                  '發布',
                  style: TextStyle(
                    color: canPublish
                        ? DreamyColors.brandForeground(context)
                        : DreamyColors.textSubColor(context),
                    fontSize: 14,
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
                              '正在發布貼文...',
                              style: TextStyle(
                                color: DreamyColors.textPrimaryColor(context),
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '已處理 $_uploaded / $_total 張相片',
                              style: TextStyle(
                                color: DreamyColors.textSubColor(context),
                                fontSize: 12.5,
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
                          '發布未完成',
                          style: TextStyle(
                            color: DreamyColors.textPrimaryColor(context),
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '部分相片未能成功送出，請檢查網路連線狀態後重試。',
                    style: TextStyle(
                      color: DreamyColors.textSubColor(context),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _abandonUpload,
                        child: Text(
                          '取消發布',
                          style: TextStyle(
                            color: DreamyColors.textSubColor(context),
                            fontSize: 13.5,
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
                        child: const Text(
                          '重試上傳',
                          style: TextStyle(
                            fontSize: 13.5,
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
      avatarImage = FutureBuilder<List<int>>(
        future: _authService.getProfilePhotoBytes(userPhotoId),
        builder: (ctx, snap) {
          if (snap.hasData && snap.data != null) {
            return Image.memory(
              Uint8List.fromList(snap.data!),
              fit: BoxFit.cover,
            );
          }
          return Image.asset(
            GlowAvatar.kDefaultUserAvatarAsset,
            fit: BoxFit.cover,
          );
        },
      );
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
                  fontSize: 16,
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
            TextField(
              controller: _captionController,
              maxLength: 2000,
              maxLines: 5,
              minLines: 3,
              keyboardType: TextInputType.multiline,
              style: TextStyle(
                color: DreamyColors.textPrimaryColor(context),
                fontSize: 15,
                height: 1.5,
              ),
              decoration: InputDecoration(
                hintText: '寫下這一刻的想法，或是這些照片背後的故事...',
                hintStyle: TextStyle(
                  color: DreamyColors.textSubColor(
                    context,
                  ).withValues(alpha: 0.6),
                  fontSize: 14.5,
                ),
                // Override the global theme's `filled: true` + 999-radius
                // pill shape, which paints a white oval behind the field.
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                counterText: '',
                contentPadding: EdgeInsets.zero,
                isCollapsed: true,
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
                  fontSize: 11.5,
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
    return Column(
      children: [
        if (_selectedImages.isNotEmpty) ...[
          _buildSelectedGalleryCard(context),
          const SizedBox(height: 12),
        ],
        _buildInlinePhotoGridSection(context),
      ],
    );
  }

  void _showAlbumPickerSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: DreamyColors.surface(context),
      barrierColor: Colors.black54,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: DreamyColors.border(context),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '選擇相簿',
                      style: TextStyle(
                        color: DreamyColors.textPrimaryColor(context),
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                    Text(
                      '共 ${_albums.length} 個相簿',
                      style: TextStyle(
                        color: DreamyColors.textSubColor(context),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                color: DreamyColors.border(context).withValues(alpha: 0.5),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: _albums.length,
                  itemBuilder: (context, index) {
                    final album = _albums[index];
                    final isSelected = album.id == _selectedAlbum?.id;

                    return FutureBuilder<int>(
                      future: album.assetCountAsync,
                      builder: (context, snapshot) {
                        final countText = snapshot.hasData
                            ? '${snapshot.data} 張照片'
                            : '載入中...';

                        return Container(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? DreamyColors.brand(
                                    context,
                                  ).withValues(alpha: 0.12)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            leading: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? DreamyColors.brand(
                                        context,
                                      ).withValues(alpha: 0.2)
                                    : DreamyColors.surface2(context),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                album.isAll
                                    ? Icons.photo_library_outlined
                                    : Icons.folder_open_rounded,
                                size: 20,
                                color: isSelected
                                    ? DreamyColors.brand(context)
                                    : DreamyColors.textSubColor(context),
                              ),
                            ),
                            title: Text(
                              album.name,
                              style: TextStyle(
                                color: isSelected
                                    ? DreamyColors.brand(context)
                                    : DreamyColors.textPrimaryColor(context),
                                fontSize: 15,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                            subtitle: Text(
                              countText,
                              style: TextStyle(
                                color: DreamyColors.textSubColor(context),
                                fontSize: 12,
                              ),
                            ),
                            trailing: isSelected
                                ? Icon(
                                    Icons.check_circle_rounded,
                                    color: DreamyColors.brand(context),
                                    size: 22,
                                  )
                                : null,
                            onTap: () => _switchAlbum(album),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInlinePhotoGridSection(BuildContext context) {
    return DriftCard(
      radius: 6,
      padding: const EdgeInsets.all(12),
      fill: DreamyColors.surface(context).withValues(alpha: 0.75),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                onTap: kIsWeb
                    ? _pickFromWeb
                    : (_albums.length > 1
                          ? () => _showAlbumPickerSheet(context)
                          : null),
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Text(
                        kIsWeb ? '選擇相片' : (_selectedAlbum?.name ?? '相簿相片'),
                        style: TextStyle(
                          color: DreamyColors.textPrimaryColor(context),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (!kIsWeb && _albums.length > 1) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: DreamyColors.textSubColor(context),
                          size: 20,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Text(
                '已選擇 ${_selectedImages.length} / $_maxImages 張',
                style: TextStyle(
                  color: DreamyColors.textSubColor(context),
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (kIsWeb)
            SizedBox(
              height: 160,
              child: Center(
                child: ElevatedButton.icon(
                  onPressed: _pickFromWeb,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    _selectedImages.isEmpty ? '選擇相片' : '繼續選擇相片',
                  ),
                ),
              ),
            )
          else if (!_hasPhotoPermission)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.photo_library_outlined,
                      size: 40,
                      color: DreamyColors.textSubColor(context),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '需要讀取相簿權限以選擇相片',
                      style: TextStyle(
                        color: DreamyColors.textSubColor(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      onPressed: _openSettingsAndRetry,
                      icon: const Icon(Icons.settings_outlined, size: 16),
                      label: const Text('點擊開啟相簿權限'),
                    ),
                  ],
                ),
              ),
            )
          else if (_isLoadingAssets)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_assets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 30),
              child: Center(
                child: Text(
                  '此相簿中尚無照片',
                  style: TextStyle(
                    color: DreamyColors.textSubColor(context),
                    fontSize: 13,
                  ),
                ),
              ),
            )
          else
            SizedBox(
              height: 380,
              child: GridView.builder(
                physics: const BouncingScrollPhysics(),
                shrinkWrap: false,
                itemCount: _assets.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 5,
                  mainAxisSpacing: 5,
                ),
                itemBuilder: (ctx, index) {
                  final asset = _assets[index];
                  final selectedIndex = _selectedAssetIds.indexOf(asset.id);
                  final isSelected = selectedIndex != -1;

                  return GestureDetector(
                    onTap: () => _toggleAssetSelection(asset),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image(
                            image: AssetEntityImageProvider(
                              asset,
                              isOriginal: false,
                              thumbnailSize: const ThumbnailSize.square(350),
                            ),
                            fit: BoxFit.cover,
                          ),
                          if (isSelected)
                            Container(
                              color: Colors.black.withValues(alpha: 0.35),
                            ),
                          Positioned(
                            top: 6,
                            right: 6,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: isSelected
                                    ? LinearGradient(
                                        colors: [
                                          DreamyColors.brand(context),
                                          DreamyColors.tertiary(context),
                                        ],
                                      )
                                    : null,
                                color: isSelected
                                    ? null
                                    : Colors.black.withValues(alpha: 0.3),
                                border: Border.all(
                                  color: Colors.white,
                                  width: isSelected ? 1.5 : 1.2,
                                ),
                              ),
                              child: Center(
                                child: isSelected
                                    ? Text(
                                        '${selectedIndex + 1}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSelectedGalleryCard(BuildContext context) {
    return DriftCard(
      radius: 6,
      padding: const EdgeInsets.all(16),
      fill: DreamyColors.surface(context).withValues(alpha: 0.75),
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
                      fontSize: 15,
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
                      '${_selectedImages.length} / $_maxImages',
                      style: TextStyle(
                        color: DreamyColors.brand(context),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 130,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount:
                  _selectedImages.length +
                  (_selectedImages.length < _maxImages ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (ctx, i) {
                if (i < _selectedImages.length) {
                  return _buildImageThumbnailItem(context, i);
                } else {
                  return _buildAddMoreTile(context);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageThumbnailItem(BuildContext context, int index) {
    final imagePath = _selectedImages[index].path;
    final webBytes = _webPreviewBytes[imagePath];
    return Container(
      width: 104,
      height: 130,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: DreamyColors.border(context).withValues(alpha: 0.6),
        ),
        boxShadow: DreamyColors.brandShadowFor(context),
      ),
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: kIsWeb && webBytes != null
                ? Image.memory(
                    webBytes,
                    fit: BoxFit.cover,
                    width: 104,
                    height: 130,
                    errorBuilder: (context, error, stackTrace) => Container(
                      color: DreamyColors.surface2(context),
                      width: 104,
                      height: 130,
                      child: Icon(
                        Icons.broken_image_rounded,
                        color: DreamyColors.textSubColor(context),
                      ),
                    ),
                  )
                : Image.file(
                    File(imagePath),
                    fit: BoxFit.cover,
                    width: 104,
                    height: 130,
                    errorBuilder: (context, error, stackTrace) => Container(
                      color: DreamyColors.surface2(context),
                      width: 104,
                      height: 130,
                      child: Icon(
                        Icons.broken_image_rounded,
                        color: DreamyColors.textSubColor(context),
                      ),
                    ),
                  ),
          ),
          // Index badge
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
                  fontSize: 11,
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
        ],
      ),
    );
  }

  Widget _buildAddMoreTile(BuildContext context) {
    return InkWell(
      onTap: kIsWeb
          ? _pickFromWeb
          : () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('請直接點選下方相片牆加入相片'),
                  behavior: SnackBarBehavior.floating,
                  duration: Duration(seconds: 2),
                ),
              );
            },
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 104,
        height: 130,
        decoration: BoxDecoration(
          color: DreamyColors.surface2(context).withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(6),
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
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
