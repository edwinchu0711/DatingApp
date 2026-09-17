import 'package:dating_app/theme/app_typography.dart';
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
/// the browser file picker ([ImagePicker]); pickMany preserves post multi-select.
class ChatImagePickerSheet extends StatefulWidget {
  final ValueChanged<XFile>? onImagePicked;
  final VoidCallback? onClose;
  final int maxSelection;
  final ValueChanged<List<XFile>>? onImagesPicked;
  final String actionLabel;
  final ScrollController? galleryScrollController;

  const ChatImagePickerSheet({
    super.key,
    this.onImagePicked,
    this.onClose,
    this.maxSelection = 1,
    this.onImagesPicked,
    this.actionLabel = '點選照片傳送',
    this.galleryScrollController,
  });

  /// Returns the picked image in a readable source format, or null on cancel.
  static Future<XFile?> pick(BuildContext context) async {
    if (kIsWeb) {
      return ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
    }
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

  static Future<List<XFile>> pickMany(
    BuildContext context, {
    int maxImages = 5,
  }) async {
    if (maxImages <= 0) return [];
    if (kIsWeb) {
      if (maxImages == 1) {
        final file = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 90,
        );
        return file == null ? [] : [file];
      }
      final files = await ImagePicker().pickMultiImage(
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
        limit: maxImages,
      );
      return files.take(maxImages).toList();
    }
    return await showModalBottomSheet<List<XFile>>(
          context: context,
          backgroundColor: Colors.transparent,
          barrierColor: Colors.black.withValues(alpha: 0.58),
          isScrollControlled: true,
          builder: (sheetContext) => DraggableScrollableSheet(
            initialChildSize: 0.78,
            minChildSize: 0.65,
            maxChildSize: 0.94,
            expand: false,
            builder: (context, scrollController) => ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(26),
              ),
              child: ColoredBox(
                color: DreamyColors.surface(sheetContext),
                child: ChatImagePickerSheet(
                  maxSelection: maxImages,
                  actionLabel: '最多再選 $maxImages 張',
                  galleryScrollController: scrollController,
                  onImagesPicked: (files) => Navigator.pop(sheetContext, files),
                ),
              ),
            ),
          ),
        ) ??
        [];
  }

  /// Reads the newest visible images from the system photo library without
  /// opening the gallery picker. This supports position-based voice requests
  /// only; no image bytes or paths are sent to an AI service.
  static Future<List<XFile>> pickRecent({
    int count = 3,
    List<int>? positions,
  }) async {
    if (kIsWeb) throw UnsupportedError('recent_photos_not_supported_on_web');
    final safeCount = count.clamp(1, 5);
    final requestedPositions = positions
        ?.where((position) => position >= 1 && position <= 20)
        .toSet()
        .take(5)
        .toList(growable: false);
    if (positions != null &&
        (requestedPositions == null ||
            requestedPositions.isEmpty ||
            requestedPositions.length != positions.length)) {
      throw ArgumentError.value(positions, 'positions');
    }
    final fetchCount = requestedPositions == null
        ? safeCount
        : requestedPositions.reduce(
            (left, right) => left > right ? left : right,
          );
    final permission = await PhotoManager.requestPermissionExtend();
    if (!permission.hasAccess) throw StateError('photo_permission_denied');
    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      hasAll: true,
      filterOption: FilterOptionGroup(
        orders: const <OrderOption>[
          OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      ),
    );
    if (albums.isEmpty) return const <XFile>[];
    final album =
        albums.where((item) => item.isAll).firstOrNull ?? albums.first;
    final assets = await album.getAssetListPaged(page: 0, size: fetchCount);
    assets.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
    if (requestedPositions != null && assets.length < fetchCount) {
      throw StateError('photo_position_unavailable');
    }
    final selectedAssets = requestedPositions == null
        ? assets.take(safeCount)
        : requestedPositions.map((position) => assets[position - 1]);
    final files = <XFile>[];
    for (final asset in selectedAssets) {
      final rawFile = await asset.file ?? await asset.originFile;
      if (rawFile == null) continue;
      final file = await _readableFormat(rawFile);
      files.add(XFile(file.path, name: file.uri.pathSegments.last));
    }
    return files;
  }

  static Future<File> _readableFormat(File file) async {
    final path = file.path.toLowerCase();
    final isHeic = path.endsWith('.heic') || path.endsWith('.heif');
    if (!isHeic) return file;
    try {
      final targetPath =
          '${Directory.systemTemp.path}/img_${DateTime.now().microsecondsSinceEpoch}.jpg';
      final converted = await FlutterImageCompress.compressAndGetFile(
        file.path,
        targetPath,
        format: CompressFormat.jpeg,
        quality: 90,
      );
      if (converted != null) return File(converted.path);
    } catch (error) {
      debugPrint('Recent photo HEIC conversion error: $error');
    }
    throw StateError('photo_format_unreadable');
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
  final Map<String, XFile> _selected = {};
  int _albumGeneration = 0;
  int _page = 0;
  bool _hasMore = true;
  bool _loadingMore = false;
  bool _picking = false;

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
      final generation = ++_albumGeneration;
      final ps = await PhotoManager.requestPermissionExtend();
      if (!ps.hasAccess) {
        if (mounted) {
          setState(() {
            _hasPhotoPermission = false;
            _isLoadingAssets = false;
          });
        }
        return;
      }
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

      if (!mounted || generation != _albumGeneration) return;
      setState(() {
        _page = 0;
        _hasMore = assets.length == 150;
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
    final generation = ++_albumGeneration;
    setState(() {
      _selectedAlbum = album;
      _isLoadingAssets = true;
    });
    try {
      final assets = await album.getAssetListPaged(page: 0, size: 150);
      assets.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
      if (!mounted) return;
      setState(() {
        if (generation != _albumGeneration) return;
        _page = 0;
        _hasMore = assets.length == 150;
        _assets = assets;
        _isLoadingAssets = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingAssets = false);
    }
  }

  Future<void> _loadMore() async {
    final album = _selectedAlbum;
    if (album == null || !_hasMore || _loadingMore || _isLoadingAssets) return;
    final generation = _albumGeneration;
    _loadingMore = true;
    try {
      final next = await album.getAssetListPaged(page: _page + 1, size: 150);
      if (!mounted || generation != _albumGeneration) return;
      setState(() {
        _page++;
        _hasMore = next.length == 150;
        _assets.addAll(next);
      });
    } finally {
      _loadingMore = false;
    }
  }

  Future<void> _pickAsset(AssetEntity entity) async {
    if (_picking) return;
    if (_selected.containsKey(entity.id)) {
      setState(() => _selected.remove(entity.id));
      return;
    }
    if (_selected.length >= widget.maxSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('最多選擇 ${widget.maxSelection} 張照片')),
      );
      return;
    }
    _picking = true;
    try {
      final rawFile = await entity.file ?? await entity.originFile;
      if (rawFile == null) throw StateError('無法讀取照片，請先下載原始照片');
      final file = await ChatImagePickerSheet._readableFormat(rawFile);
      final picked = XFile(file.path, name: file.uri.pathSegments.last);
      if (!mounted) return;
      if (widget.onImagesPicked != null) {
        setState(() => _selected[entity.id] = picked);
      } else if (widget.onImagePicked != null) {
        widget.onImagePicked!(picked);
      } else {
        Navigator.pop(context, picked);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('無法讀取這張照片，請換一張或稍後重試')));
      }
    } finally {
      _picking = false;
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
                        fontSize: AppFontSize.medium,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                    Text(
                      '共 ${_albums.length} 個相簿',
                      style: TextStyle(
                        color: DreamyColors.textSubColor(context),
                        fontSize: AppFontSize.small,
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
                            fontSize: AppFontSize.medium,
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
                                fontSize: AppFontSize.small,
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
    final isMultiSelect = widget.onImagesPicked != null;
    final content = Column(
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
                          fontSize: AppFontSize.medium,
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
              Flexible(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        widget.actionLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: DreamyColors.textSubColor(context),
                          fontSize: AppFontSize.small,
                        ),
                      ),
                    ),
                    if (widget.onClose != null) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        color: DreamyColors.textSubColor(context),
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        onPressed: widget.onClose,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Divider(
          height: 1,
          color: DreamyColors.border(context).withValues(alpha: 0.5),
        ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (notice) {
              if (notice.metrics.extentAfter < 200) _loadMore();
              return false;
            },
            child: _buildPhotoGrid(context),
          ),
        ),
        if (isMultiSelect)
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton.icon(
                onPressed: _selected.isEmpty
                    ? null
                    : () {
                        widget.onImagesPicked!(_selected.values.toList());
                        if (mounted) setState(_selected.clear);
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: DreamyColors.brand(context),
                  foregroundColor: DreamyColors.brandForeground(context),
                  disabledBackgroundColor: DreamyColors.surface2(context),
                  disabledForegroundColor: DreamyColors.textSubColor(context),
                  side: BorderSide(
                    color: _selected.isEmpty
                        ? DreamyColors.border(context)
                        : DreamyColors.brand(context),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 20),
                label: Text('加入 ${_selected.length} 張照片'),
              ),
            ),
          ),
      ],
    );
    return SafeArea(
      top: false,
      child: isMultiSelect ? content : SizedBox(height: 280, child: content),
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
                fontSize: AppFontSize.medium,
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
            fontSize: AppFontSize.medium,
          ),
        ),
      );
    }
    return GridView.builder(
      controller: widget.galleryScrollController,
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
                if (_selected.containsKey(asset.id))
                  const Positioned(
                    top: 4,
                    right: 4,
                    child: Icon(Icons.check_circle, color: Colors.white),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
