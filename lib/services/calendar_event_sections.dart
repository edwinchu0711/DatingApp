import 'ayue_v3_api_service.dart';

class CalendarEventSection {
  const CalendarEventSection({
    required this.id,
    required this.title,
    required this.events,
  });

  final String id;
  final String title;
  final List<AyueCalendarEvent> events;
}

/// Calendar-day boundaries use the device's local time. Multi-day events that
/// overlap today stay in Today; all-day end dates remain exclusive.
List<CalendarEventSection> groupCalendarEvents(
  Iterable<AyueCalendarEvent> events, {
  required DateTime now,
}) {
  final localNow = now.toLocal();
  final today = DateTime(localNow.year, localNow.month, localNow.day);
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  final nextMonday = DateTime(
    today.year,
    today.month,
    today.day + (8 - today.weekday),
  );
  final sorted = events.toList()
    ..sort((left, right) {
      final leftStart = left.startAt;
      final rightStart = right.startAt;
      if (leftStart == null && rightStart == null) {
        return left.eventId.compareTo(right.eventId);
      }
      if (leftStart == null) return 1;
      if (rightStart == null) return -1;
      final order = leftStart.compareTo(rightStart);
      return order != 0 ? order : left.eventId.compareTo(right.eventId);
    });
  if (sorted.isEmpty) return const [];

  final groups = <String, List<AyueCalendarEvent>>{
    'today': [],
    'week': [],
    'later': [],
    'earlier': [],
    'undated': [],
  };
  for (final event in sorted) {
    final start = event.startAt?.toLocal();
    final end = event.endAt?.toLocal();
    final String group;
    if (start == null) {
      group = 'undated';
    } else if (start.isBefore(today)) {
      group = end != null && end.isAfter(today) ? 'today' : 'earlier';
    } else if (start.isBefore(tomorrow)) {
      group = 'today';
    } else if (start.isBefore(nextMonday)) {
      group = 'week';
    } else {
      group = 'later';
    }
    groups[group]!.add(event);
  }
  const titles = {
    'today': '今天',
    'week': '本週',
    'later': '之後',
    'earlier': '較早行程',
    'undated': '時間待確認',
  };
  return [
    for (final entry in groups.entries)
      if (entry.key == 'today' || entry.value.isNotEmpty)
        CalendarEventSection(
          id: entry.key,
          title: titles[entry.key]!,
          events: List.unmodifiable(entry.value),
        ),
  ];
}
