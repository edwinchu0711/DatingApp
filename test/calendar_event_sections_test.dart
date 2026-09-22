import 'dart:convert';

import 'package:dating_app/pages/ayue_calendar_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/calendar_event_sections.dart';
import 'package:dating_app/services/google_calendar_connection_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_google_calendar_gateway.dart';
import 'support/memory_cache_store.dart';

AyueCalendarEvent _event(
  String id,
  DateTime? start, {
  DateTime? end,
  bool allDay = false,
  String source = 'personal',
}) => AyueCalendarEvent.fromJson({
  'event_id': id,
  'title': id,
  'source_type': source,
  'status': 'confirmed',
  'start_at': start?.toIso8601String(),
  'end_at': end?.toIso8601String(),
  'all_day': allDay,
  'revision': 1,
});

void main() {
  test('groups local days, preserves every event, and sorts each section', () {
    final groups = groupCalendarEvents([
      _event('next-week', DateTime(2026, 9, 28, 10)),
      _event('google-lunch', DateTime(2026, 9, 23, 12), source: 'google'),
      _event('yesterday', DateTime(2026, 9, 22, 10)),
      _event('sunday', DateTime(2026, 9, 27, 18)),
      _event('undated', null),
      _event('breakfast', DateTime(2026, 9, 23, 8)),
      _event('tomorrow', DateTime(2026, 9, 24, 9)),
    ], now: DateTime(2026, 9, 23, 20));

    expect(groups.map((group) => group.id), [
      'today',
      'week',
      'later',
      'earlier',
      'undated',
    ]);
    expect(groups.first.events.map((event) => event.title), [
      'breakfast',
      'google-lunch',
    ]);
    expect(groups[1].events.map((event) => event.title), [
      'tomorrow',
      'sunday',
    ]);
    expect(groups.expand((group) => group.events).length, 7);
  });

  test(
    'multi-day events overlap today but all-day midnight ends are exclusive',
    () {
      final groups = groupCalendarEvents([
        _event(
          'trip',
          DateTime(2026, 9, 21),
          end: DateTime(2026, 9, 24),
          allDay: true,
        ),
        _event(
          'finished-trip',
          DateTime(2026, 9, 21),
          end: DateTime(2026, 9, 23),
          allDay: true,
        ),
        _event(
          'overnight',
          DateTime(2026, 9, 22, 23),
          end: DateTime(2026, 9, 23, 1),
        ),
      ], now: DateTime(2026, 9, 23, 12));
      expect(groups.first.events.map((event) => event.title), [
        'trip',
        'overnight',
      ]);
      expect(groups.last.id, 'earlier');
      expect(groups.last.events.single.title, 'finished-trip');
    },
  );

  test('week ends on Sunday across the year boundary', () {
    final groups = groupCalendarEvents([
      _event('sunday', DateTime(2027, 1, 3, 12)),
      _event('monday', DateTime(2027, 1, 4, 12)),
    ], now: DateTime(2026, 12, 31));
    expect(groups.first.id, 'today');
    expect(groups.first.events, isEmpty);
    expect(groups[1].id, 'week');
    expect(groups[1].events.single.title, 'sunday');
    expect(groups[2].id, 'later');
    expect(groups[2].events.single.title, 'monday');
  });

  test(
    'Sunday tomorrow is later, and regrouping on Monday moves it to today',
    () {
      final events = [_event('monday', DateTime(2026, 9, 28, 9))];
      expect(
        groupCalendarEvents(events, now: DateTime(2026, 9, 27)).last.id,
        'later',
      );
      expect(
        groupCalendarEvents(events, now: DateTime(2026, 9, 28)).single.id,
        'today',
      );
    },
  );

  test(
    'UTC timestamps use their local calendar day and empty data stays empty',
    () {
      final local = DateTime(2026, 9, 23, 0, 30);
      final groups = groupCalendarEvents([
        _event('utc-event', local.toUtc()),
      ], now: local);
      expect(groups.single.id, 'today');
      expect(groupCalendarEvents([], now: local), isEmpty);
    },
  );

  testWidgets('section headings preserve the event list while scrolling', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final previousCache = AppCache.instanceForTesting;
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    final previousGoogle =
        GoogleCalendarConnectionController.instanceForTesting;
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppCache.instance.allow('section-owner');
    AppSession.instance.user = {r'$id': 'section-owner'};
    AppSession.instance.mode = SessionMode.online;
    GoogleCalendarConnectionController.instanceForTesting =
        GoogleCalendarConnectionController(
          gateway: FakeGoogleCalendarGateway(),
        );
    addTearDown(() {
      AppCache.instanceForTesting = previousCache;
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
      GoogleCalendarConnectionController.instanceForTesting = previousGoogle;
    });
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final api = AyueV3ApiService(
      agentJwtProvider: () async => null,
      client: MockClient(
        (request) async => http.Response.bytes(
          utf8.encode(
            jsonEncode(
              request.url.path.endsWith('/settings')
                  ? {'mediator_calendar_access': true}
                  : {
                      'events': [
                        for (var day = 0; day < 14; day++)
                          {
                            'event_id': 'event-$day',
                            'title': '行程 $day',
                            'source_type': 'personal',
                            'status': 'confirmed',
                            'start_at': today
                                .add(Duration(days: day))
                                .toIso8601String(),
                            'revision': 1,
                          },
                      ],
                    },
            ),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AyueCalendarPage(userId: 'section-owner', api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('calendar-section-today')),
      findsOneWidget,
    );
    expect(find.text('行程 0'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('calendar-section-later')),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    final controller = tester
        .widget<ListView>(find.byType(ListView).first)
        .controller!;
    expect(controller.offset, greaterThan(0));
    expect(
      find.byKey(const ValueKey('calendar-section-later')).hitTestable(),
      findsOneWidget,
    );
    expect(find.byTooltip('回到今天'), findsNothing);
    expect(find.byTooltip('重新載入行程'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
