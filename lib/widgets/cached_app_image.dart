import 'package:dating_app/theme/app_typography.dart';
import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/app_session.dart';
import '../services/appwrite_config.dart';
import '../services/image_cache_repository.dart';

class AppImageProvider extends ImageProvider<ImageResource> {
  final ImageResource resource;
  AppImageProvider(
    String id, {
    String bucket = AppwriteConfig.bucketId,
    bool url = false,
  }) : resource = ImageCacheRepository.instance.resource(
         id,
         bucket: bucket,
         url: url,
       );
  @override
  Future<ImageResource> obtainKey(ImageConfiguration configuration) {
    ImageCacheRepository.instance.used(resource);
    return SynchronousFuture(resource);
  }

  @override
  ImageStreamCompleter loadImage(
    ImageResource key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(key, decode),
    scale: 1,
    informationCollector: () => [DiagnosticsProperty('image', key.id)],
  );
  Future<ui.Codec> _load(ImageResource key, ImageDecoderCallback decode) async {
    final bytes = await ImageCacheRepository.instance.load(key);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }
}

class CachedAppImage extends StatelessWidget {
  final String id;
  final String bucket;
  final bool url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? fallback;
  final String? semanticLabel;
  const CachedAppImage({
    super.key,
    required this.id,
    this.bucket = AppwriteConfig.bucketId,
    this.url = false,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.fallback,
    this.semanticLabel,
  });
  @override
  Widget build(BuildContext context) => Image(
    image: AppImageProvider(id, bucket: bucket, url: url),
    width: width,
    height: height,
    fit: fit,
    gaplessPlayback: true,
    semanticLabel: semanticLabel,
    errorBuilder: (_, _, _) =>
        fallback ??
        SizedBox(
          width: width,
          height: height,
          child: const Icon(Icons.broken_image_outlined),
        ),
  );
}

class OfflineNotice extends StatelessWidget {
  const OfflineNotice({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppSession.instance,
    builder: (_, _) => AppSession.instance.readOnly
        ? Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: const SafeArea(
              top: false,
              bottom: false,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.cloud_off_outlined, size: 16),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '離線唯讀 · 顯示已儲存內容，連線後自動更新',
                        style: TextStyle(fontSize: AppFontSize.small),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        : const SizedBox.shrink(),
  );
}
