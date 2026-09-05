import 'package:dating_app/pages/create_post_page.dart';
import 'package:dating_app/widgets/chat_image_picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'post composer uses a compact photo card instead of inline album',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: CreatePostPage(userId: 'owner', userName: '小月'),
        ),
      );
      await tester.pump();

      expect(find.text('加入 1–5 張照片'), findsOneWidget);
      expect(find.text('選擇照片'), findsOneWidget);
      expect(find.byType(ChatImagePickerSheet), findsNothing);
    },
  );
}
