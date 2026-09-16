import 'ayue_v3_api_service.dart';
import 'cache/app_cache.dart';

class CalendarCache {
  static const googleFreshness = Duration(minutes: 15);

  Future<Map<String, dynamic>?> load(String user) =>
      AppCache.instance.load(user, 'calendar', '90-days');

  Future<void> save(
    String user,
    List<AyueCalendarEvent> events,
    bool access,
    int ticket, {
    List<AyueCalendarEvent> googleEvents = const <AyueCalendarEvent>[],
    DateTime? googleSavedAt,
    DateTime? savedAt,
  }) => AppCache.instance.save(user, 'calendar', '90-days', {
    'version': 3,
    'events': events.map(calendarEventJson).toList(),
    'google_events': googleEvents.map(calendarEventJson).toList(),
    if (googleSavedAt != null)
      'google_saved_at': googleSavedAt.toUtc().toIso8601String(),
    'mediator_access': access,
    'saved_at': (savedAt ?? DateTime.now()).toUtc().toIso8601String(),
  }, ticket: ticket);
}

Map<String, dynamic> calendarEventJson(AyueCalendarEvent e) => {
  'event_id': e.eventId,
  'source_type': e.sourceType,
  'status': e.status,
  'title': e.title,
  'start_at': e.startAt?.toIso8601String(),
  'end_at': e.endAt?.toIso8601String(),
  'all_day': e.allDay,
  'timezone': e.timezone,
  'location': e.location,
  'notes': e.notes,
  'participants': e.participants,
  'activity': e.activity,
  'budget': e.budget,
  'revision': e.revision,
  'coordination_id': e.coordinationId,
  'pending_change': e.pendingChange,
};
