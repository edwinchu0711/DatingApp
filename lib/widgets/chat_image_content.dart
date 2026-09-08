import 'cached_app_image.dart';
import '../services/appwrite_config.dart';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/chat_media.dart';
import '../services/chat_image_cache.dart';

/// Chat bubble media content for user-to-user image messages.
///
/// Remote images are downloaded through the Appwrite Storage SDK so the
/// session token is attached (the raw view URL requires auth). Local images
/// (pending sends) are rendered straight from the file.
class ChatImageContent extends StatelessWidget {
  final ChatMedia media;
  final String caption;
  final Color textColor;
  final bool isPending;

  const ChatImageContent({
    super.key,
    required this.media,
    required this.caption,
    required this.textColor,
    this.isPending = false,
  });

  void _openFullScreen(BuildContext context, ImageProvider imageProvider) {
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.9),
        pageBuilder: (ctx, anim1, anim2) {
          return _FullScreenImageViewer(imageProvider: imageProvider);
        },
        transitionsBuilder: (ctx, anim1, anim2, child) {
          return FadeTransition(opacity: anim1, child: child);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fileId = media.appwriteFileId;
    final mediaQuery = MediaQuery.of(context);
    final screenWidth = mediaQuery.size.width;
    final screenHeight = mediaQuery.size.height;

    final maxWidth = screenWidth * 0.65;
    final maxHeight = screenHeight * 0.40;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: fileId != null && fileId.isNotEmpty
                  ? _RemoteImage(
                      fileId: fileId,
                      isPending: isPending,
                      onTap: (provider) => _openFullScreen(context, provider),
                    )
                  : _LocalImage(
                      media: media,
                      isPending: isPending,
                      onTap: (provider) => _openFullScreen(context, provider),
                    ),
            ),
            if (caption.trim().isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Text(
                  caption,
                  style: TextStyle(color: textColor, height: 1.4),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RemoteImage extends StatefulWidget {
  final String fileId;
  final bool isPending;
  final void Function(ImageProvider provider)? onTap;

  const _RemoteImage({
    required this.fileId,
    required this.isPending,
    this.onTap,
  });

  @override
  State<_RemoteImage> createState() => _RemoteImageState();
}

class _RemoteImageState extends State<_RemoteImage> {
  double _ratio = 1.25;
  AppImageProvider? _provider;
  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;
  int _imageGeneration = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveImage();
  }

  @override
  void didUpdateWidget(covariant _RemoteImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolveImage();
  }

  void _resolveImage() {
    final provider = AppImageProvider(
      widget.fileId,
      bucket: AppwriteConfig.chatAttachmentsBucketId,
    );
    if (_provider?.resource == provider.resource) return;
    _removeImageListener();
    _provider = provider;
    _ratio = ChatImageCacheService.aspectRatioOf(widget.fileId) ?? 1.25;
    final generation = ++_imageGeneration;
    final stream = provider.resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener(
      (info, synchronousCall) {
        try {
          if (!mounted || generation != _imageGeneration) return;
          final ratio = info.image.width / info.image.height;
          if (!ratio.isFinite || ratio <= 0 || ratio == _ratio) return;
          // A warm ImageStream can deliver its frame while dependencies are
          // being resolved, before this widget's next build. Async first-frame
          // delivery must explicitly rebuild the surrounding AspectRatio.
          if (synchronousCall) {
            _ratio = ratio;
          } else {
            setState(() => _ratio = ratio);
          }
        } finally {
          // Each stream listener owns its ImageInfo reference. The Image
          // widget below retains its own reference for painting and preview.
          info.dispose();
        }
      },
      // The Image widget's existing errorBuilder presents the fallback.
      onError: (Object error, StackTrace? stackTrace) {},
    );
    _imageStream = stream;
    _imageListener = listener;
    stream.addListener(listener);
  }

  void _removeImageListener() {
    final listener = _imageListener;
    if (listener != null) _imageStream?.removeListener(listener);
    _imageStream = null;
    _imageListener = null;
  }

  @override
  void dispose() {
    _imageGeneration++;
    _removeImageListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider!;
    return GestureDetector(
      onTap: widget.isPending ? null : () => widget.onTap?.call(provider),
      child: Stack(
        children: [
          AspectRatio(
            aspectRatio: _ratio,
            child: Image(
              image: provider,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              semanticLabel: '聊天圖片',
              errorBuilder: (_, _, _) => const _ImageFallback(),
            ),
          ),
          if (widget.isPending) const Positioned.fill(child: _PendingOverlay()),
        ],
      ),
    );
  }
}

class _LocalImage extends StatelessWidget {
  final ChatMedia media;
  final bool isPending;
  final void Function(ImageProvider provider)? onTap;

  const _LocalImage({required this.media, required this.isPending, this.onTap});

  @override
  Widget build(BuildContext context) {
    final path = media.uri.path;
    final isBlob =
        (kIsWeb && media.uri.scheme == 'blob') ||
        media.uri.scheme == 'http' ||
        media.uri.scheme == 'https';
    if (isBlob) {
      final ImageProvider imageProvider =
          media.uri.scheme == 'http' || media.uri.scheme == 'https'
          ? AppImageProvider(media.uri.toString(), url: true)
          : NetworkImage(media.uri.toString());
      return GestureDetector(
        onTap: isPending ? null : () => onTap?.call(imageProvider),
        child: Stack(
          children: [
            Image(
              image: imageProvider,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (context, error, stackTrace) =>
                  const _ImageFallback(),
            ),
            if (isPending) const Positioned.fill(child: _PendingOverlay()),
          ],
        ),
      );
    }
    final file = path.isNotEmpty ? File(path) : null;
    if (file == null || !file.existsSync()) {
      return const AspectRatio(
        aspectRatio: 1.25,
        child: ColoredBox(
          color: Color(0x14000000),
          child: Center(child: Icon(Icons.broken_image_outlined)),
        ),
      );
    }
    final imageProvider = FileImage(file);
    return GestureDetector(
      onTap: isPending ? null : () => onTap?.call(imageProvider),
      child: Stack(
        children: [
          Image(
            image: imageProvider,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) =>
                const _ImageFallback(),
          ),
          if (isPending) const Positioned.fill(child: _PendingOverlay()),
        ],
      ),
    );
  }
}

class _FullScreenImageViewer extends StatelessWidget {
  final ImageProvider imageProvider;

  const _FullScreenImageViewer({required this.imageProvider});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: Center(
                child: Image(image: imageProvider, fit: BoxFit.contain),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 28),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black45,
                    shape: const CircleBorder(),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingOverlay extends StatelessWidget {
  const _PendingOverlay();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.35),
      child: const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback();

  @override
  Widget build(BuildContext context) {
    return const AspectRatio(
      aspectRatio: 1.25,
      child: ColoredBox(
        color: Color(0x14000000),
        child: Center(child: Icon(Icons.broken_image_outlined)),
      ),
    );
  }
}
