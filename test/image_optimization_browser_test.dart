@TestOn('browser')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dating_app/services/image_optimization_service.dart';
import 'package:dating_app/services/image_size_reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('real browser pipeline decodes and encodes WebP bytes', () async {
    final source = Uint8List.sublistView(
      Uint8List.fromList(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAABAAAAAICAYAAADwdn+XAAAAGElEQVR4nGN8EF3x'
          'n4ECwESJ5lEDBosBAIUpAsL9I7yzAAAAAElFTkSuQmCC',
        ),
      ),
    );
    final size = await readImageSize(
      source,
    ).timeout(const Duration(seconds: 5));
    expect(size, isNotNull);

    final optimized =
        await ImageOptimizationService(sizeReader: (_) async => size)
            .optimize(
              source,
              profile: ImageOptimizationProfile.content,
              filename: 'browser-source.webp',
            )
            .timeout(const Duration(seconds: 20));

    expect(optimized.filename, 'browser-source.webp');
    expect(optimized.mimeType, 'image/webp');
    expect(ImageOptimizationService.isWebp(optimized.bytes), isTrue);
    expect(optimized.bytes, isNotEmpty);
  });
}
