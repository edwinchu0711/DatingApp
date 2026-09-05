import 'package:dating_app/models/post_model.dart';
import 'package:dating_app/pages/post_detail_page.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _post = PostModel(
  id: 'post-1',
  userId: 'owner',
  userName: '小月',
  caption: '內容',
  imageIds: const [],
  createdAt: DateTime.utc(2026, 9, 5),
  updatedAt: DateTime.utc(2026, 9, 6),
);

void main() {
  testWidgets('owner actions live only in the top-right shared menu', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: PostDetailPage(post: _post, isOwner: true)),
    );
    await tester.pump();

    final menu = tester.widget<OtterActionMenu>(find.byType(OtterActionMenu));
    expect(menu.actions.map((action) => action.label), ['編輯', '刪除']);
    expect(find.text('刪除這篇貼文'), findsNothing);
    expect(find.textContaining('已編輯'), findsOneWidget);
  });

  testWidgets('visitor detail remains read-only', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: PostDetailPage(post: _post, isOwner: false)),
    );
    await tester.pump();

    expect(find.byType(OtterActionMenu), findsNothing);
  });
}
