import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../widgets/custom_widgets/dreamy_colors.dart';

/// Inline album-grid photo picker, matching the post-composer UX.
///
/// Can be embedded inline in a chat screen or shown via bottom sheet.
///
/// On web, photo_manager has no implementation, so the picker falls back to
/// the browser file picker ([ImagePicker]) — one image at a time.
class ChatImagePickerSheet extends StatefulWidget {
  final ValueChanged<XFile>? onImagePicked;
  final VoidCallback? onClose;

  const ChatImagePickerSheet({
    super.key,
    this.onImagePicked,
    this.onClose,
  });

  /// Returns the picked image (already converted to JPEG), or null on cancel.
  static Future<XFile?> pick(BuildContext context) {
    return showModalBottomSheet<XFile>(
      context: context,
      backgroundColor: DreamyColors.surface(context),
      barrierColor: Colors.black54,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const ChatImagePickerSheet(),
    );
  }

  @override
  State<ChatImagePickerSheet> createState() => _ChatImagePickerSheetState();
}

class _ChatImagePickerSheetState extends State<ChatImagePickerSheet>
    with WidgetsBindingObserver {
  List<AssetPathEntity> _albums = [];
  AssetPathEntity? _selectedAlbum;
  List<AssetEntity> _assets = [];
  bool _isLoadingAssets = true;
  bool _hasPhotoPermission = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (kIsWeb) {
      _pickFromWeb();
    } else {
      _loadPhotos();
    }
  }

  Future<void> _pickFromWeb() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
      if (!mounted) return;
      if (picked != null) {
        if (widget.onImagePicked != null) {
          widget.onImagePicked!(picked);
        } else {
          Navigator.pop(context, picked);
        }
      } else {
        if (widget.onClose != null) {
          widget.onClose!();
        } else {
          Navigator.pop(context);
        }
      }
    } catch (e) {
      debugPrint('Chat image pick error: $e');
      if (!mounted) return;
      if (widget.onClose != null) {
        widget.onClose!();
      } else {
        Navigator.pop(context);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_hasPhotoPermission) {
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
      final ps = await PhotoManager.requestPermissionExtend();
      final albums = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        hasAll: true,
        filterOption: FilterOptionGroup(
          orders: [
            const OrderOption(type: OrderOptionType.createDate, asc: false),
          ],
        ),
      );
      if (albums.isEmpty) {
        if (mounted) {
          setState(() {
            _hasPhotoPermission = ps.isAuth;
            _assets = [];
            _isLoadingAssets = false;
          });
        }
        return;
      }

      albums.sort((a, b) {
        final pa = _getAlbumPriority(a);
        final pb = _getAlbumPriority(b);
        if (pa != pb) return pa.compareTo(pb);
        return a.name.compareTo(b.name);
      });

      final firstAlbum = albums.first;
      final assets = await firstAlbum.getAssetListPaged(page: 0, size: 150);
      assets.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));

      if (!mounted) return;
      setState(() {
        _hasPhotoPermission = true;
        _albums = albums;
        _selectedAlbum = firstAlbum;
        _assets = assets;
        _isLoadingAssets = false;
      });
    } catch (e) {
      debugPrint('Chat image picker load error: $e');
      if (mounted) setState(() => _isLoadingAssets = false);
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
    try {
      final assets = await album.getAssetListPaged(page: 0, size: 150);
      assets.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
      if (!mounted) return;
      setState(() {
        _assets = assets;
        _isLoadingAssets = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingAssets = false);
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
      debugPrint('Chat image HEIC conversion error: $e');
    }
    return file;
  }

  Future<void> _pickAsset(AssetEntity entity) async {
    try {
      final rawFile = await entity.file ?? await entity.originFile;
      if (rawFile == null) {
        if (mounted) {
          if (widget.onClose != null) {
            widget.onClose!();
          } else {
            Navigator.pop(context);
          }
        }
        return;
      }
      final file = await _ensureJpgFormat(rawFile);
      final path = file.path;
      final rawName =
          entity.title ??
          (path.contains('/') ? path.split('/').last : 'photo.jpg');
      final name = rawName.replaceAll(
        RegExp(r'\.heic$', caseSensitive: false),
        '.jpg',
      );
      if (mounted) {
        final xfile = XFile(path, name: name.isNotEmpty ? name : 'photo.jpg');
        if (widget.onImagePicked != null) {
          widget.onImagePicked!(xfile);
        } else {
          Navigator.pop(context, xfile);
        }
      }
    } catch (e) {
      debugPrint('Chat image pick failed: $e');
      if (mounted) {
        if (widget.onClose != null) {
          widget.onClose!();
        } else {
          Navigator.pop(context);
        }
      }
    }
  }

  void _showAlbumPickerSheet() {
    showModalBottomSheet<void>(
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
                        subtitle: FutureBuilder<int>(
                          future: album.assetCountAsync,
                          builder: (context, snapshot) {
                            final countText = snapshot.hasData
                                ? '${snapshot.data} 張照片'
                                : '載入中...';
                            return Text(
                              countText,
                              style: TextStyle(
                                color: DreamyColors.textSubColor(context),
                                fontSize: 12,
                              ),
                            );
                          },
                        ),
                        trailing: isSelected
                            ? Icon(
                                Icons.check_circle_rounded,
                                color: DreamyColors.brand(context),
                                size: 22,
                              )
                            : null,
                        onTap: () {
                          Navigator.pop(ctx);
                          _switchAlbum(album);
                        },
                      ),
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

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SizedBox(
        height: 280,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: DreamyColors.border(context),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  InkWell(
                    onTap: _albums.length > 1 ? _showAlbumPickerSheet : null,
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Text(
                            _selectedAlbum?.name ?? '相簿相片',
                            style: TextStyle(
                              color: DreamyColors.textPrimaryColor(context),
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (_albums.length > 1) ...[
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
                  Row(
                    children: [
                      Text(
                        '點選照片傳送',
                        style: TextStyle(
                          color: DreamyColors.textSubColor(context),
                          fontSize: 12.5,
                        ),
                      ),
                      if (widget.onClose != null) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          color: DreamyColors.textSubColor(context),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          onPressed: widget.onClose,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: DreamyColors.border(context).withValues(alpha: 0.5),
            ),
            Expanded(
              child: _buildPhotoGrid(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhotoGrid(BuildContext context) {
    if (!_hasPhotoPermission) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
      );
    }
    if (_isLoadingAssets) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_assets.isEmpty) {
      return Center(
        child: Text(
          '此相簿中尚無照片',
          style: TextStyle(
            color: DreamyColors.textSubColor(context),
            fontSize: 13,
          ),
        ),
      );
    }
    return GridView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(10),
      itemCount: _assets.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 5,
        mainAxisSpacing: 5,
      ),
      itemBuilder: (ctx, index) {
        final asset = _assets[index];
        return GestureDetector(
          onTap: () => _pickAsset(asset),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image(
              image: AssetEntityImageProvider(
                asset,
                isOriginal: false,
                thumbnailSize: const ThumbnailSize.square(350),
              ),
              fit: BoxFit.cover,
            ),
          ),
        );
      },
    );
  }
}
