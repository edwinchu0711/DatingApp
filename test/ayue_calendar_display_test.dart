import 'dart:convert';

import 'package:dating_app/pages/ayue_calendar_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/google_calendar_api_service.dart';
import 'package:dating_app/services/google_calendar_connection_controller.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/memory_cache_store.dart';
import 'support/fake_google_calendar_gateway.dart';

void main() {
  setUp(() {
    GoogleCalendarConnectionController.instanceForTesting =
        GoogleCalendarConnectionController(
          gateway: FakeGoogleCalendarGateway(),
        );
  });

  tearDown(() {
    GoogleCalendarConnectionController.instanceForTesting = null;
  });

  test('calendar event model reads the typed all-day flag', () {
    final event = AyueCalendarEvent.fromJson({
      'event_id': 'all-day-1',
      'title': '旅行',
      'start_at': '2026-09-04T00:00:00+08:00',
      'end_at': '2026-09-06T00:00:00+08:00',
      'all_day': true,
    });

    expect(event.allDay, isTrue);
  });

  group('calendarEventScheduleLabel', () {
    test('renders a single all-day event without midnight times', () {
      expect(
        calendarEventScheduleLabel(
          start: DateTime(2026, 9, 4),
          end: DateTime(2026, 9, 5),
          allDay: true,
        ),
        '9/4 全天',
      );
    });

    test('renders the inclusive range for a multi-day all-day event', () {
      expect(
        calendarEventScheduleLabel(
          start: DateTime(2026, 9, 4),
          end: DateTime(2026, 9, 7),
          allDay: true,
        ),
        '9/4–9/6 全天',
      );
    });

    test('keeps both dates for a timed event crossing midnight', () {
      expect(
        calendarEventScheduleLabel(
          start: DateTime(2026, 9, 4, 22),
          end: DateTime(2026, 9, 5, 2),
          allDay: false,
        ),
        '9/4 22:00–9/5 02:00',
      );
    });
  });

  testWidgets(
    'calendar shows compact connection and Ayue permission status only',
    (tester) async {
      final previousCache = AppCache.instanceForTesting;
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      final cache = AppCache(store: MemoryCacheStore());
      AppCache.instanceForTesting = cache;
      AppSession.instance.user = <String, dynamic>{'\$id': 'owner'};
      AppSession.instance.mode = SessionMode.offline;
      addTearDown(() {
        AppCache.instanceForTesting = previousCache;
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      await cache.save('owner', 'calendar', '90-days', <String, dynamic>{
        'events': <Map<String, dynamic>>[
          <String, dynamic>{
            'event_id': 'event-1',
            'source_type': 'personal',
            'status': 'confirmed',
            'title': '晚餐',
            'start_at': '2026-09-05T18:00:00+08:00',
            'end_at': '2026-09-05T19:00:00+08:00',
            'all_day': false,
            'timezone': 'Asia/Taipei',
            'location': '',
            'notes': '',
            'participants': <String>[],
            'revision': 1,
          },
        ],
      });

      await tester.pumpWidget(
        const MaterialApp(home: AyueCalendarPage(userId: 'owner')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.text('Google 日曆：未連接  ·  阿月讀取：已允許'), findsOneWidget);
      expect(find.text('連接 Google 日曆'), findsNothing);
      expect(find.widgetWithText(TextButton, '取消'), findsOneWidget);
      final cancel = tester.widget<TextButton>(
        find.widgetWithText(TextButton, '取消'),
      );
      expect(cancel.onPressed, isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      final snapshot = await cache.load('owner', 'calendar', '90-days');
      await cache.save('owner', 'calendar', '90-days', <String, dynamic>{
        ...snapshot!,
        'mediator_access': false,
      });
      await tester.pumpWidget(
        const MaterialApp(home: AyueCalendarPage(userId: 'owner')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Google 日曆：未連接  ·  阿月讀取：未允許'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'calendar event editor matches shared date controls and resolves Google places',
    (tester) async {
      final previousCache = AppCache.instanceForTesting;
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      final cache = AppCache(store: MemoryCacheStore());
      final requests = <http.Request>[];
      AppCache.instanceForTesting = cache;
      AppSession.instance.user = <String, dynamic>{'\$id': 'owner'};
      AppSession.instance.mode = SessionMode.online;
      cache.allow('owner');
      addTearDown(() {
        AppCache.instanceForTesting = previousCache;
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            const MaterialApp(home: AyueCalendarPage(userId: 'owner')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FloatingActionButton, '新增行程'));
          await tester.pumpAndSettle();

          expect(find.text('新增行程'), findsNWidgets(2));
          expect(find.text('日期 *'), findsOneWidget);
          expect(find.text('開始時間 *'), findsOneWidget);
          expect(find.text('結束時間 *'), findsOneWidget);
          expect(find.byType(OtterDropdownField<int>), findsNWidgets(2));
          expect(
            find.byKey(const ValueKey('date-place-search-location')),
            findsOneWidget,
          );

          Finder input(String label) => find.byWidgetPredicate(
            (widget) =>
                widget is TextField && widget.decoration?.labelText == label,
          );

          await tester.enterText(input('標題'), '看電影');
          await tester.enterText(input('地點'), '信義威');
          await tester.tap(
            find.byKey(const ValueKey('date-place-search-location')),
          );
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 500)),
          );
          await tester.pump();
          expect(
            requests.map((request) => '${request.method} ${request.url.path}'),
            contains('POST /api/places/autocomplete'),
          );
          expect(find.text('Google Places API (New) 地點建議'), findsOneWidget);
          await tester.tap(find.text('信義威秀'));
          await tester.pumpAndSettle();
          expect(
            tester.widget<TextField>(input('地點')).controller?.text,
            '信義威秀\n台北市信義區',
          );

          await tester.tap(find.text('建立'));
          await tester.pumpAndSettle();
          final createRequest = requests.singleWhere(
            (request) =>
                request.method == 'POST' &&
                request.url.path == '/api/calendar/events',
          );
          final body = jsonDecode(createRequest.body) as Map<String, dynamic>;
          expect(body['title'], '看電影');
          expect(body['location'], '信義威秀\n台北市信義區');
        },
        () => MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET' &&
              request.url.path == '/api/calendar/events') {
            return http.Response('{"events":[]}', 200);
          }
          if (request.method == 'GET' &&
              request.url.path == '/api/calendar/settings') {
            return http.Response('{"mediator_calendar_access":true}', 200);
          }
          if (request.method == 'POST' &&
              request.url.path == '/api/places/autocomplete') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'suggestions': [
                    {
                      'place_id': 'ChIJplace',
                      'name': '信義威秀',
                      'address': '台北市信義區',
                      'description': '信義威秀，台北市信義區',
                    },
                  ],
                }),
              ),
              200,
            );
          }
          if (request.method == 'POST' &&
              request.url.path == '/api/places/details') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'place': {'name': '信義威秀', 'address': '台北市信義區'},
                }),
              ),
              200,
            );
          }
          if (request.method == 'POST' &&
              request.url.path == '/api/calendar/events') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'event': {
                    'event_id': 'event-new',
                    'source_type': 'personal',
                    'status': 'confirmed',
                    'title': '看電影',
                    'start_at': '2026-09-12T19:00:00+08:00',
                    'end_at': '2026-09-12T20:00:00+08:00',
                    'timezone': 'Asia/Taipei',
                    'location': '信義威秀\n台北市信義區',
                    'notes': '',
                    'revision': 1,
                  },
                }),
              ),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'personal calendar events can be edited without using shared-date APIs',
    (tester) async {
      final previousCache = AppCache.instanceForTesting;
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      final cache = AppCache(store: MemoryCacheStore());
      final requests = <http.Request>[];
      AppCache.instanceForTesting = cache;
      AppSession.instance.user = <String, dynamic>{r'\$id': 'owner'};
      AppSession.instance.mode = SessionMode.online;
      cache.allow('owner');
      addTearDown(() {
        AppCache.instanceForTesting = previousCache;
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });

      Map<String, dynamic> event({String title = '晚餐', int revision = 1}) =>
          <String, dynamic>{
            'event_id': 'personal-edit-1',
            'source_type': 'personal',
            'status': 'confirmed',
            'title': title,
            'start_at': '2026-09-20T18:00:00+08:00',
            'end_at': '2026-09-20T19:00:00+08:00',
            'all_day': false,
            'timezone': 'Asia/Taipei',
            'location': '原本地點',
            'notes': '原本備註',
            'participants': <String>[],
            'revision': revision,
          };

      final api = AyueV3ApiService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET' &&
              request.url.path == '/api/calendar/events') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(<String, dynamic>{
                  'events': [event()],
                }),
              ),
              200,
            );
          }
          if (request.method == 'GET' &&
              request.url.path == '/api/calendar/settings') {
            return http.Response('{"mediator_calendar_access":true}', 200);
          }
          if (request.method == 'PATCH' &&
              request.url.path == '/api/calendar/events/personal-edit-1') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(<String, dynamic>{
                  'event': event(title: '看電影', revision: 2),
                }),
              ),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AyueCalendarPage(userId: 'owner', api: api),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(OutlinedButton, '編輯'), findsOneWidget);

      await tester.tap(find.widgetWithText(OutlinedButton, '編輯'));
      await tester.pumpAndSettle();
      expect(find.text('編輯行程'), findsOneWidget);
      final titleInput = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.labelText == '標題',
      );
      await tester.enterText(titleInput, '看電影');
      await tester.tap(find.widgetWithText(FilledButton, '儲存'));
      await tester.pumpAndSettle();

      final updateRequest = requests.firstWhere(
        (request) =>
            request.method == 'PATCH' &&
            request.url.path == '/api/calendar/events/personal-edit-1',
      );
      final body = jsonDecode(updateRequest.body) as Map<String, dynamic>;
      expect(body['title'], '看電影');
      expect(body['expected_revision'], 1);
      expect(body['start_time'], '18:00');
      expect(body['end_time'], '19:00');
    },
  );

  testWidgets(
    'Google events merge by time but stay outside Ayue voice targets and actions',
    (tester) async {
      final previousCache = AppCache.instanceForTesting;
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      final cache = AppCache(store: MemoryCacheStore());
      final now = DateTime.now();
      final googleEvent = AyueCalendarEvent.fromJson(<String, dynamic>{
        'event_id': 'google-event',
        'source_type': 'google',
        'status': 'confirmed',
        'title': 'Google 早點心',
        'start_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'end_at': now.add(const Duration(hours: 2)).toIso8601String(),
        'all_day': false,
        'timezone': 'Asia/Taipei',
        'location': '台北 101',
        'notes': '',
        'participants': <String>[],
        'revision': 0,
      });
      final gateway = FakeGoogleCalendarGateway(
        status: const GoogleCalendarConnectionStatus(
          state: GoogleCalendarConnectionState.connected,
          connected: true,
        ),
        events: <AyueCalendarEvent>[googleEvent],
      );
      GoogleCalendarConnectionController.instanceForTesting =
          GoogleCalendarConnectionController(gateway: gateway);
      AppCache.instanceForTesting = cache;
      AppSession.instance.user = <String, dynamic>{r'$id': 'owner'};
      AppSession.instance.mode = SessionMode.online;
      cache.allow('owner');
      addTearDown(() {
        AppCache.instanceForTesting = previousCache;
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      final appStart = now.add(const Duration(hours: 3));
      final appEnd = now.add(const Duration(hours: 4));
      final api = AyueV3ApiService(
        client: MockClient((request) async {
          if (request.url.path == '/api/calendar/events') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(<String, dynamic>{
                  'events': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'event_id': 'app-event',
                      'source_type': 'personal',
                      'status': 'confirmed',
                      'title': 'APP 晚餐',
                      'start_at': appStart.toIso8601String(),
                      'end_at': appEnd.toIso8601String(),
                      'all_day': false,
                      'timezone': 'Asia/Taipei',
                      'location': '',
                      'notes': '',
                      'participants': <String>[],
                      'revision': 1,
                    },
                  ],
                }),
              ),
              200,
            );
          }
          return http.Response(
            jsonEncode(<String, dynamic>{'mediator_calendar_access': true}),
            200,
          );
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AyueCalendarPage(userId: 'owner', api: api),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Google 早點心'), findsOneWidget);
      expect(find.text('APP 晚餐'), findsOneWidget);
      expect(find.text('Google・唯讀'), findsNothing);
      expect(find.text('Google'), findsOneWidget);
      expect(find.text('Google 日曆：已連接  ·  阿月讀取：已允許'), findsOneWidget);
      expect(find.text('地點：台北 101'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Google 早點心')).dy,
        lessThan(tester.getTopLeft(find.text('APP 晚餐')).dy),
      );
      final scope =
          AppVoiceScopeRegistry.instance.current as AppVoiceTargetScope;
      final items = scope.voiceContext.screen['items'] as List<dynamic>;
      expect(items.map((item) => item['label']), <String>['APP 晚餐']);
      expect(find.widgetWithText(TextButton, '取消'), findsOneWidget);
      expect(gateway.eventCalls, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        MaterialApp(
          home: AyueCalendarPage(userId: 'owner', api: api),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Google 早點心'), findsOneWidget);
      expect(
        gateway.eventCalls,
        1,
        reason: 'fresh Google cache avoids a reload',
      );

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(
        gateway.eventCalls,
        2,
        reason: 'manual refresh bypasses the cache',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );
}
