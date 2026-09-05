import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/widgets/session_boundary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('offline mode no longer inserts a top status banner', (
    tester,
  ) async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = <String, dynamic>{'\$id': 'owner'};
    AppSession.instance.mode = SessionMode.offline;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });

    await tester.pumpWidget(
      const MaterialApp(home: SessionBoundary(child: Text('主畫面'))),
    );

    expect(find.text('主畫面'), findsOneWidget);
    expect(find.textContaining('離線唯讀'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
