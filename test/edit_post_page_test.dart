import 'package:dating_app/models/post_model.dart';
import 'package:dating_app/pages/create_post_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('post composer reuses its layout in edit mode', (tester) async {
    final post = PostModel(
      id: 'post-1',
      userId: 'owner',
      userName: '小月',
      caption: '原本內文',
      imageIds: const [],
      createdAt: DateTime.utc(2026, 9, 5),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CreatePostPage(
          userId: 'owner',
          userName: '小月',
          editingPost: post,
        ),
      ),
    );

    expect(find.text('編輯貼文'), findsOneWidget);
    expect(find.text('儲存'), findsOneWidget);
    expect(find.text('原本內文'), findsOneWidget);
  });
}
