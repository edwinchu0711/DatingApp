import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'image_size_reader.dart';
import 'image_webp_compressor.dart';

enum ImageOptimizationProfile { avatar, content }

extension ImageOptimizationProfileLimits on ImageOptimizationProfile {
  int get maxLongEdge => switch (this) {
    ImageOptimizationProfile.avatar => 1024,
    ImageOptimizationProfile.content => 1920,
  };
}

class OptimizedImage {
  final Uint8List bytes;
  final String filename;
  final String mimeType;

  const OptimizedImage({
    required this.bytes,
    required this.filename,
    this.mimeType = 'image/webp',
  });
}

class ImageOptimizationException implements Exception {
  final String message;

  const ImageOptimizationException(this.message);

  @override
  String toString() => message;
}

typedef WebpCompressor =
    Future<Uint8List> Function(
      Uint8List bytes, {
      required int width,
      required int height,
      required int quality,
    });

typedef ImageSizeReader = Future<ui.Size?> Function(Uint8List bytes);

class ImageOptimizationService {
  static const int quality = 82;
  static final ImageOptimizationService instance = ImageOptimizationService();

  final WebpCompressor _compressor;
  final ImageSizeReader _sizeReader;

  ImageOptimizationService({
    WebpCompressor? compressor,
    ImageSizeReader? sizeReader,
  }) : _compressor = compressor ?? compressWebp,
       _sizeReader = sizeReader ?? readImageSize;

  Future<OptimizedImage> optimize(
    Uint8List source, {
    required ImageOptimizationProfile profile,
    required String filename,
  }) async {
    if (source.isEmpty) {
      throw const ImageOptimizationException('這張照片內容是空的，請重新選擇。');
    }

    try {
      final size = await _sizeReader(source);
      if (size == null || size.width <= 0 || size.height <= 0) {
        throw const ImageOptimizationException('無法讀取這張照片，請換一張後再試。');
      }
      final target = _boundedSize(size, profile.maxLongEdge);
      final converted = await _compressor(
        source,
        width: target.width.round().clamp(1, profile.maxLongEdge).toInt(),
        height: target.height.round().clamp(1, profile.maxLongEdge).toInt(),
        quality: quality,
      );
      if (!isWebp(converted)) {
        throw const ImageOptimizationException('這張照片無法轉成 WebP，請換一張後再試。');
      }
      return OptimizedImage(
        bytes: converted,
        filename: _webpFilename(filename),
      );
    } on ImageOptimizationException {
      rethrow;
    } catch (error) {
      debugPrint('Image WebP conversion failed: $error');
      throw const ImageOptimizationException('這張照片無法轉成 WebP，請換一張後再試。');
    }
  }

  static ui.Size _boundedSize(ui.Size source, int maxLongEdge) {
    final longEdge = source.width > source.height
        ? source.width
        : source.height;
    if (longEdge <= maxLongEdge) return source;
    final scale = maxLongEdge / longEdge;
    return ui.Size(source.width * scale, source.height * scale);
  }

  static bool isWebp(List<int> bytes) {
    if (bytes.length < 12) return false;
    return bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50;
  }

  static String _webpFilename(String value) {
    final normalized = value.trim().isEmpty ? 'image' : value.trim();
    final stem = normalized.replaceFirst(RegExp(r'\.[^.]+$'), '');
    return '$stem.webp';
  }
}
