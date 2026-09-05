import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dating_app/services/image_optimization_service.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List webpBytes() => Uint8List.fromList(<int>[
  0x52,
  0x49,
  0x46,
  0x46,
  0,
  0,
  0,
  0,
  0x57,
  0x45,
  0x42,
  0x50,
]);

void main() {
  test('content images are bounded, renamed, and validated as WebP', () async {
    late int capturedWidth;
    late int capturedHeight;
    late int capturedQuality;
    final service = ImageOptimizationService(
      sizeReader: (_) async => const ui.Size(4000, 2000),
      compressor:
          (
            _, {
            required int width,
            required int height,
            required int quality,
          }) async {
            capturedWidth = width;
            capturedHeight = height;
            capturedQuality = quality;
            return webpBytes();
          },
    );

    final image = await service.optimize(
      Uint8List.fromList(<int>[1, 2, 3]),
      profile: ImageOptimizationProfile.content,
      filename: 'holiday.photo.jpeg',
    );

    expect(capturedWidth, 1920);
    expect(capturedHeight, 960);
    expect(capturedQuality, 82);
    expect(image.filename, 'holiday.photo.webp');
    expect(image.mimeType, 'image/webp');
    expect(ImageOptimizationService.isWebp(image.bytes), isTrue);
  });

  test('avatar images are never upscaled', () async {
    late int capturedWidth;
    late int capturedHeight;
    final service = ImageOptimizationService(
      sizeReader: (_) async => const ui.Size(500, 700),
      compressor:
          (
            _, {
            required int width,
            required int height,
            required int quality,
          }) async {
            capturedWidth = width;
            capturedHeight = height;
            return webpBytes();
          },
    );

    await service.optimize(
      Uint8List.fromList(<int>[1]),
      profile: ImageOptimizationProfile.avatar,
      filename: 'avatar.png',
    );

    expect(capturedWidth, 500);
    expect(capturedHeight, 700);
  });

  test(
    'invalid converter output is rejected instead of uploaded as original',
    () {
      final service = ImageOptimizationService(
        sizeReader: (_) async => const ui.Size(100, 100),
        compressor:
            (
              _, {
              required int width,
              required int height,
              required int quality,
            }) async => Uint8List.fromList(<int>[1, 2, 3]),
      );

      expect(
        () => service.optimize(
          Uint8List.fromList(<int>[1]),
          profile: ImageOptimizationProfile.content,
          filename: 'bad.jpg',
        ),
        throwsA(isA<ImageOptimizationException>()),
      );
    },
  );
}
