import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:dating_app/pages/match_test_page.dart';
import 'package:dating_app/services/match_test_service.dart';
import 'package:dating_app/theme/app_theme.dart';

void main() {
  test('only the fixed match test cohort can see the settings entry', () {
    expect(isMatchTestAccountId('seed_user_01'), isTrue);
    expect(isMatchTestAccountId('seed_user_04'), isTrue);
    expect(isMatchTestAccountId('match_test_30'), isTrue);
    expect(isMatchTestAccountId('real_user'), isFalse);
  });

  testWidgets('shows exact next login and the full account tab', (
    tester,
  ) async {
    final service = MatchTestService(
      baseUrl: 'https://example.test',
      client: MockClient((request) async {
        expect(request.url.path, '/api/demo/match-test');
        expect(request.url.queryParameters['user_id'], 'seed_user_01');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'shared_password': '12345678',
              'accounts': [
                {
                  'user_id': 'seed_user_01',
                  'email': '1@gmail.com',
                  'display_name': '小安',
                  'topic': '既有測試帳號',
                  'current_context': '想喝咖啡',
                },
                {
                  'user_id': 'match_test_01',
                  'email': 'matchtest01@gmail.com',
                  'display_name': '咖啡小伴1',
                  'topic': '咖啡',
                  'current_context': '想一起喝咖啡',
                },
              ],
              'proposals': [
                {
                  'match_id': 'm1',
                  'status': 'pending',
                  'status_label': '等待接收者回覆',
                  'from': {
                    'user_id': 'seed_user_01',
                    'email': '1@gmail.com',
                    'display_name': '小安',
                  },
                  'to': {
                    'user_id': 'match_test_01',
                    'email': 'matchtest01@gmail.com',
                    'display_name': '咖啡小伴1',
                  },
                  'waiting_for': {
                    'user_id': 'match_test_01',
                    'email': 'matchtest01@gmail.com',
                    'display_name': '咖啡小伴1',
                  },
                },
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeProvider(),
        child: MaterialApp(
          theme: AppTheme.getThemeData(ThemeType.light),
          home: MatchTestPage(userId: 'seed_user_01', service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('小安 → 咖啡小伴1'), findsOneWidget);
    expect(find.text('接下來請登入：matchtest01@gmail.com'), findsOneWidget);
    expect(find.textContaining('共同密碼：12345678'), findsOneWidget);

    await tester.tap(find.text('測試帳號'));
    await tester.pumpAndSettle();
    expect(find.text('共 2 個可登入測試帳號。\n共同密碼：12345678'), findsOneWidget);
    expect(find.text('既有測試帳號（1）'), findsOneWidget);
    expect(find.text('咖啡（1）'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });
}
