import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/chat_list_page.dart';
import 'package:dating_app/pages/matching_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/cache_bridge_fixture.dart';
import 'support/memory_cache_store.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _owner(String id) => {
  r'$id': id,
  'name': '測試使用者',
  'status': true,
  'emailVerification': false,
  'phoneVerification': false,
  'mfa': false,
  'prefs': <String, dynamic>{},
  'targets': <dynamic>[],
};

class _Auth implements AuthService {
  static const longName = '這是一個長度很長仍應正常顯示而不把未讀資訊擠出畫面的暱稱';
  @override
  Future<models.User?> getCurrentUser() async =>
      models.User.fromMap(_owner('owner'));
  @override
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) async => models.Document.fromMap({r'$id': userId, 'name': longName});
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<void> _frames(WidgetTester tester, [int count = 15]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

void main() {
  prepareCacheBridgeFixture();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppSession.instance.epoch++;
    AppSession.instance.user = _owner('owner');
    AppSession.instance.mode = SessionMode.online;
    AppCache.instance.allow('owner');
  });
  tearDown(() {
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  testWidgets(
    'Drift uses an unread label, and long names fit narrow large-text rows',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getThemeData(ThemeType.etherealDrift),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 740),
              textScaler: TextScaler.linear(1.5),
            ),
            child: ChatListPage(
              authService: _Auth(),
              apiService: MatchmakingApiService(
                client: MockClient(
                  (_) async => _json({
                    'contacts': [
                      {
                        'id': 'other',
                        'role': 'user',
                        'name': _Auth.longName,
                        'latest_message': '今晚聊聊嗎',
                        'unread': true,
                      },
                    ],
                  }),
                ),
              ),
            ),
          ),
        ),
      );
      await _frames(tester);
      expect(find.text('未讀'), findsOneWidget);
      expect(find.text('12:05'), findsNothing);
      expect(find.text('昨天'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    },
  );

  testWidgets(
    'pending-date load failure can retry and only successful emptiness says no news',
    (tester) async {
      var failed = true;
      var calls = 0;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.getThemeData(ThemeType.etherealDrift),
              home: const MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: MatchingPage(),
              ),
            ),
          );
          await _frames(tester);
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('pending-dates-error')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('目前無法讀取約會消息，請再試一次。'), findsOneWidget);
          expect(find.text('還沒有新消息'), findsNothing);
          failed = false;
          await tester.tap(find.text('重試'));
          await _frames(tester);
          expect(calls, greaterThanOrEqualTo(2));
          expect(
            find.byKey(const ValueKey('pending-dates-error')),
            findsNothing,
          );
          expect(find.text('還沒有新消息'), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 300));
        },
        () => MockClient((request) async {
          if (request.url.path == '/api/relationship/date/pending') {
            calls++;
            return failed
                ? _json({'detail': 'unavailable'}, 503)
                : _json({'items': []});
          }
          return _json({
            'hub_room_id': 'ai_room::owner::match_hub',
            'hub_cards': [],
            'pending_action_count': 0,
            'rooms': [],
            'notifications': [],
            'items': [],
          });
        }),
      );
    },
  );
}
