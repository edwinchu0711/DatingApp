import 'cached_app_image.dart';
import 'package:flutter/material.dart';

import '../models/chat_media.dart';

class ChatGifContent extends StatelessWidget {
  final ChatMedia media;
  final String caption;
  final Color textColor;

  const ChatGifContent({
    super.key,
    required this.media,
    required this.caption,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = media.width != null && media.height != null
        ? (media.width! / media.height!).clamp(0.7, 1.8).toDouble()
        : 1.25;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: ratio,
            child: Image(
              image: AppImageProvider(media.uri.toString(), url: true),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              semanticLabel: media.altText.isEmpty ? null : media.altText,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return const ColoredBox(
                  color: Color(0x14000000),
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              },
              errorBuilder: (context, error, stackTrace) => const ColoredBox(
                color: Color(0x14000000),
                child: Center(child: Icon(Icons.broken_image_outlined)),
              ),
            ),
          ),
        ),
        if (caption.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(caption, style: TextStyle(color: textColor, height: 1.4)),
        ],
      ],
    );
  }
}
