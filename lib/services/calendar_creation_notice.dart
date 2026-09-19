import 'package:flutter/foundation.dart';
import 'app_session.dart';
import 'ayue_v3_api_service.dart';

class CreatedCalendarEvent {
  CreatedCalendarEvent(this.ownerId, this.event)
    : epoch = AppSession.instance.epoch,
      createdAt = DateTime.now();
  final String ownerId;
  final AyueCalendarEvent event;
  final int epoch;
  final DateTime createdAt;
}

/// Carries the successful API result across navigation, without relying on a
/// possibly stale list cache. Consumed after the new event has been revealed.
class CalendarCreationNotice extends ChangeNotifier {
  static final instance = CalendarCreationNotice();
  CreatedCalendarEvent? _pending;

  CreatedCalendarEvent? forOwner(String ownerId) {
    final pending = _pending;
    return pending != null &&
            pending.ownerId == ownerId &&
            pending.epoch == AppSession.instance.epoch &&
            DateTime.now().difference(pending.createdAt) <
                const Duration(minutes: 2)
        ? pending
        : null;
  }

  void publish(String ownerId, AyueCalendarEvent event) {
    if (event.eventId.isEmpty) return;
    _pending = CreatedCalendarEvent(ownerId, event);
    notifyListeners();
  }

  void consume(CreatedCalendarEvent request) {
    if (identical(_pending, request)) _pending = null;
  }
}
