import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dating_app/widgets/avatar_image_picker.dart';

void main() {
  testWidgets(
    'optional crop returns a decodable square image without uploading',
    (tester) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 40, 20),
        Paint()..color = Colors.red,
      );
      final picture = recorder.endRecording();
      final source = await tester.runAsync(() => picture.toImage(40, 20));
      final data = await tester.runAsync(
        () => source!.toByteData(format: ui.ImageByteFormat.png),
      );
      dynamic result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          AvatarCropPage(bytes: data!.buffer.asUint8List()),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsOneWidget);
      await tester.tap(find.text('確定'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      final codec = await tester.runAsync(
        () => ui.instantiateImageCodec(result),
      );
      final frame = await tester.runAsync(() => codec!.getNextFrame());
      expect(frame!.image.width, 800);
      expect(frame.image.height, 800);
      frame.image.dispose();
      codec!.dispose();
      source!.dispose();
      picture.dispose();
    },
  );
}
