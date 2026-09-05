import 'package:dating_app/pages/ayue_calendar_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';

void main() {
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
    'cached calendar defaults missing access to on and keeps actions visible',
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

      final access = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      expect(access.value, isTrue);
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
      final disabledAccess = tester.widget<SwitchListTile>(
        find.byType(SwitchListTile),
      );
      expect(disabledAccess.value, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
