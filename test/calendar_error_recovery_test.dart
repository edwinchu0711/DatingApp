import 'dart:convert';

import 'package:dating_app/pages/ayue_calendar_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/google_calendar_connection_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_google_calendar_gateway.dart';
import 'support/memory_cache_store.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final previousCache = AppCache.instanceForTesting;
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppCache.instance.allow('calendar-recovery');
    AppSession.instance.user = {r'$id': 'calendar-recovery'};
    AppSession.instance.mode = SessionMode.online;
    GoogleCalendarConnectionController.instanceForTesting =
        GoogleCalendarConnectionController(
          gateway: FakeGoogleCalendarGateway(),
        );
    addTearDown(() {
      AppCache.instanceForTesting = previousCache;
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
      GoogleCalendarConnectionController.instanceForTesting = null;
    });
  });

  testWidgets('load failure is not empty and retry preserves stale events', (
    tester,
  ) async {
    var fail = true;
    final api = AyueV3ApiService(
      agentJwtProvider: () async => null,
      client: MockClient((request) async {
        if (fail) throw http.ClientException('offline');
        if (request.url.path.endsWith('/settings')) {
          return http.Response('{"mediator_calendar_access":true}', 200);
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'events': [
                {
                  'event_id': 'dinner',
                  'title': '晚餐',
                  'source_type': 'personal',
                  'status': 'confirmed',
                  'start_at': '2026-10-01T19:00:00+08:00',
                  'revision': 1,
                },
              ],
            }),
          ),
          200,
        );
      }),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AyueCalendarPage(userId: 'calendar-recovery', api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('目前無法讀取行程，請檢查連線後重試。'), findsOneWidget);
    expect(find.text('接下來 90 天還沒有行程。'), findsNothing);

    fail = false;
    await tester.tap(find.text('重新載入'));
    await tester.pumpAndSettle();
    expect(find.text('晚餐'), findsOneWidget);
    expect(find.text('重新載入'), findsNothing);

    fail = true;
    await tester.tap(find.byTooltip('重新載入行程'));
    await tester.pumpAndSettle();
    expect(find.text('晚餐'), findsOneWidget);
    expect(find.text('行程更新失敗，先顯示上次儲存的內容。'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('blank calendar title shows a recoverable inline error', (
    tester,
  ) async {
    var writes = 0;
    final api = AyueV3ApiService(
      agentJwtProvider: () async => null,
      client: MockClient((request) async {
        if (request.method != 'GET') writes++;
        return http.Response(
          request.url.path.endsWith('/settings')
              ? '{"mediator_calendar_access":true}'
              : '{"events":[]}',
          200,
        );
      }),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AyueCalendarPage(userId: 'calendar-recovery', api: api),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FloatingActionButton, '新增行程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('建立'));
    await tester.pumpAndSettle();
    expect(find.text('請填寫行程標題'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(writes, 0);
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.labelText == '標題',
      ),
      '散步',
    );
    await tester.pump();
    expect(find.text('請填寫行程標題'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
