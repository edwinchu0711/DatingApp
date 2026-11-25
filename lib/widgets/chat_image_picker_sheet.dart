import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Photo picker providing single/multi photo selection via the system Photo Picker ([ImagePicker]).
///
/// Complies with Google Play Photo & Video Permissions Policy by delegating directly to the
/// OS-level photo picker without requesting broad READ_MEDIA_IMAGES / READ_EXTERNAL_STORAGE permissions.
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
    return ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 90,
    );
  }

  static Future<List<XFile>> pickMany(
    BuildContext context, {
    int maxImages = 5,
  }) async {
    if (maxImages <= 0) return [];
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

  /// Automatic silent photo reading without user interaction is not permitted under Google Play's
  /// photo permission policy. Throws [UnsupportedError] to prompt the user to select photos directly.
  static Future<List<XFile>> pickRecent({
    int count = 3,
    List<int>? positions,
  }) async {
    throw UnsupportedError('recent_photos_not_supported_without_storage_permission');
  }

  @override
  State<ChatImagePickerSheet> createState() => _ChatImagePickerSheetState();
}

class _ChatImagePickerSheetState extends State<ChatImagePickerSheet> {
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openPicker();
    });
  }

  Future<void> _openPicker() async {
    if (_picking || !mounted) return;
    _picking = true;
    try {
      if (widget.maxSelection > 1) {
        final files = await ChatImagePickerSheet.pickMany(
          context,
          maxImages: widget.maxSelection,
        );
        if (!mounted) return;
        if (files.isNotEmpty) {
          if (widget.onImagesPicked != null) {
            widget.onImagesPicked!(files);
          } else if (widget.onImagePicked != null) {
            widget.onImagePicked!(files.first);
          }
        } else {
          widget.onClose?.call();
        }
      } else {
        final file = await ChatImagePickerSheet.pick(context);
        if (!mounted) return;
        if (file != null) {
          if (widget.onImagePicked != null) {
            widget.onImagePicked!(file);
          } else if (widget.onImagesPicked != null) {
            widget.onImagesPicked!([file]);
          }
        } else {
          widget.onClose?.call();
        }
      }
    } catch (e) {
      debugPrint('Error picking image: $e');
      if (mounted) widget.onClose?.call();
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ElevatedButton.icon(
              onPressed: _picking ? null : _openPicker,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(widget.actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
