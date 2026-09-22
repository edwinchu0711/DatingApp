import 'package:dating_app/pages/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _profile = <String, dynamic>{
  'name': '小晴',
  'phone': '0912345678',
  'age': 25,
  'region': '台北市',
  'userinfo': '',
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('invalid age stays editable and performs no profile writes', (
    tester,
  ) async {
    final requests = <http.Request>[];
    var updated = false;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: ProfileEditPage(
              userId: 'profile-validation',
              userData: _profile,
              onProfileUpdated: () => updated = true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final age = find.byType(TextFormField).at(2);
        await tester.ensureVisible(age);
        await tester.enterText(age, 'abc');
        await tester.tap(find.text('儲存更新'));
        await tester.pumpAndSettle();

        expect(find.text('年齡需介於 18-120'), findsOneWidget);
        expect(find.text('abc'), findsOneWidget);
        expect(find.text('個人資料已更新。'), findsNothing);
        expect(updated, isFalse);
        expect(requests.where((request) => request.method != 'GET'), isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        requests.add(request);
        return http.Response(
          '{"user_location":{"city":"","district":""}}',
          200,
        );
      }),
    );
  });

  testWidgets('leaving a changed profile lets the user keep or discard edits', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ProfileEditPage(
                    userData: _profile,
                    onProfileUpdated: () {},
                  ),
                ),
              ),
              child: const Text('開啟資料'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('開啟資料'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '新的暱稱');
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('要放棄尚未儲存的修改嗎？'), findsOneWidget);
    await tester.tap(find.text('繼續編輯'));
    await tester.pumpAndSettle();
    expect(find.text('新的暱稱'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('放棄修改'));
    await tester.pumpAndSettle();
    expect(find.text('開啟資料'), findsOneWidget);
    expect(find.byType(ProfileEditPage), findsNothing);
  });
}
