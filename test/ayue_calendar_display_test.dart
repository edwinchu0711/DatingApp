import 'package:dating_app/pages/ayue_calendar_page.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
