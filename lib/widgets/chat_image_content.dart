import 'dart:io';
import 'dart:typed_data';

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
  late final Future<List<int>> _future = ChatImageCacheService().getImageBytes(
    widget.fileId,
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<int>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          final imageProvider = MemoryImage(Uint8List.fromList(snapshot.data!));
          // The aspect ratio is read synchronously from the size cache so the
          // bubble layout never changes after first build. Unknown sizes fall
          // back to the same 1.25 placeholder ratio forever, and the image is
          // cropped to fit — no layout shift when decoding finishes.
          final ratio = ChatImageCacheService.aspectRatioOf(widget.fileId) ??
              1.25;
          return GestureDetector(
            onTap: widget.isPending
                ? null
                : () => widget.onTap?.call(imageProvider),
            child: Stack(
              children: [
                AspectRatio(
                  aspectRatio: ratio,
                  child: Image(
                    image: imageProvider,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    semanticLabel: '聊天圖片',
                    frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                      if (wasSynchronouslyLoaded || frame != null) {
                        return child;
                      }
                      return const ColoredBox(
                        color: Color(0x14000000),
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      );
                    },
                    errorBuilder: (context, error, stackTrace) =>
                        const _ImageFallback(),
                  ),
                ),
                if (widget.isPending)
                  const Positioned.fill(child: _PendingOverlay()),
              ],
            ),
          );
        }
        return const AspectRatio(
          aspectRatio: 1.25,
          child: ColoredBox(
            color: Color(0x14000000),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        );
      },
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
    final isBlob = kIsWeb && media.uri.scheme == 'blob';
    if (isBlob) {
      final imageProvider = NetworkImage(media.uri.toString());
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
