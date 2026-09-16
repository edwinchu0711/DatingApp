import 'dart:async';

import 'app_session.dart';
import 'ayue_v3_api_service.dart';
import 'cache/app_cache.dart';
import 'calendar_cache.dart';
import 'google_calendar_api_service.dart';
import 'google_calendar_connection_controller.dart';

class CalendarSnapshot {
  const CalendarSnapshot({
    required this.events,
    required this.googleEvents,
    required this.mediatorAccess,
    required this.savedAt,
    this.googleSavedAt,
  });

  final List<AyueCalendarEvent> events;
  final List<AyueCalendarEvent> googleEvents;
  final bool mediatorAccess;
  final DateTime savedAt;
  final DateTime? googleSavedAt;

  CalendarSnapshot copyWith({
    List<AyueCalendarEvent>? events,
    List<AyueCalendarEvent>? googleEvents,
    bool? mediatorAccess,
    DateTime? savedAt,
    Object? googleSavedAt = _keep,
  }) => CalendarSnapshot(
    events: List<AyueCalendarEvent>.unmodifiable(events ?? this.events),
    googleEvents: List<AyueCalendarEvent>.unmodifiable(
      googleEvents ?? this.googleEvents,
    ),
    mediatorAccess: mediatorAccess ?? this.mediatorAccess,
    savedAt: savedAt ?? this.savedAt,
    googleSavedAt: identical(googleSavedAt, _keep)
        ? this.googleSavedAt
        : googleSavedAt as DateTime?,
  );

  static const Object _keep = Object();
}

class CalendarUpdate {
  const CalendarUpdate({required this.ownerId, required this.snapshot});

  final String ownerId;
  final CalendarSnapshot snapshot;
}

/// Shared account-scoped calendar data with disk restore and single-flight
/// refreshes. The personal calendar and mediator access are fetched together;
/// Google Calendar is only queried when already connected.
class CalendarRepository {
  static final CalendarRepository instance = CalendarRepository();

  static const ttl = Duration(minutes: 5);

  CalendarRepository({AyueV3ApiService? api, bool persistCache = true})
    : _providedService = api,
      _persistCache = persistCache,
      _ownsService = api == null;

  final AyueV3ApiService? _providedService;
  final bool _persistCache;
  final bool _ownsService;
  AyueV3ApiService? _createdService;
  AyueV3ApiService get _service =>
      _providedService ?? (_createdService ??= AyueV3ApiService());
  GoogleCalendarConnectionController get _googleCalendar =>
      GoogleCalendarConnectionController.instance;
  final Map<(String, int, int), CalendarSnapshot> _memory = {};
  final Map<(String, int, int, bool, bool), Future<CalendarSnapshot>> _pending =
      {};
  final Map<(String, int, int, bool), Future<CalendarSnapshot>> _googlePending =
      {};
  final Map<(String, int, int), Future<bool>> _accessPending = {};
  final StreamController<CalendarUpdate> _updates =
      StreamController<CalendarUpdate>.broadcast();

  Stream<CalendarUpdate> get updates => _updates.stream;

  Future<CalendarSnapshot?> readCached(String userId) async {
    final key = _key(userId);
    if (!_persistCache) return _memory[key];
    final saved = await CalendarCache().load(userId);
    if (saved != null) {
      final snapshot = _fromJson(saved);
      if (snapshot != null) {
        _memory[key] = snapshot;
        return snapshot;
      }
    }
    return _memory[key];
  }

  Future<CalendarSnapshot> load(
    String userId, {
    bool forceRefresh = false,
    bool forceGoogle = false,
    bool includeGoogle = true,
  }) async {
    final cached = await readCached(userId);
    final googleStale =
        includeGoogle &&
        (cached?.googleSavedAt == null ||
            DateTime.now().toUtc().difference(cached!.googleSavedAt!.toUtc()) >
                CalendarCache.googleFreshness);
    if (cached != null && !forceRefresh && !forceGoogle) {
      if (AppSession.instance.readOnly) return cached;
      final personalFresh = DateTime.now().difference(cached.savedAt) <= ttl;
      if (personalFresh) {
        if (googleStale) {
          unawaited(
            refreshGoogleIfNeeded(
              userId,
            ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
          );
        }
        return cached;
      }
      unawaited(
        _refresh(
          userId,
          forceGoogle: false,
          includeGoogle: includeGoogle,
        ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return cached;
    }
    if (AppSession.instance.readOnly) {
      if (cached != null) return cached;
      throw StateError('行事曆尚未快取');
    }
    return _refresh(
      userId,
      forceGoogle: forceGoogle,
      includeGoogle: includeGoogle,
    );
  }

  Future<CalendarSnapshot> refreshGoogleIfNeeded(
    String userId, {
    bool force = false,
  }) async {
    final cached = await readCached(userId);
    if (cached == null) {
      return load(userId, forceRefresh: true, forceGoogle: force);
    }
    final googleFresh =
        cached.googleSavedAt != null &&
        DateTime.now().toUtc().difference(cached.googleSavedAt!.toUtc()) <=
            CalendarCache.googleFreshness;
    if (!force && googleFresh) return cached;
    if (AppSession.instance.readOnly) return cached;

    final key = _key(userId);
    final pendingKey = (key.$1, key.$2, key.$3, force);
    final existing = _googlePending[pendingKey];
    if (existing != null) return existing;
    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(userId);
    final operation = _refreshGoogle(
      userId,
      cached,
      force: force,
      epoch: epoch,
      generation: generation,
    );
    _googlePending[pendingKey] = operation;
    return operation.whenComplete(() {
      if (identical(_googlePending[pendingKey], operation)) {
        _googlePending.remove(pendingKey);
      }
    });
  }

  Future<bool> loadAccess(String userId, {bool forceRefresh = false}) async {
    final cached = await readCached(userId);
    if (cached != null && !forceRefresh) {
      if (AppSession.instance.readOnly) return cached.mediatorAccess;
      if (DateTime.now().difference(cached.savedAt) <= ttl) {
        return cached.mediatorAccess;
      }
      unawaited(
        _refreshAccess(
          userId,
        ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return cached.mediatorAccess;
    }
    if (AppSession.instance.readOnly) {
      if (cached != null) return cached.mediatorAccess;
      throw StateError('行事曆設定尚未快取');
    }
    return _refreshAccess(userId);
  }

  Future<bool> _refreshAccess(String userId) {
    final key = _key(userId);
    final existing = _accessPending[key];
    if (existing != null) return existing;
    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(userId);
    final operation = () async {
      final enabled = await _service.getMediatorCalendarAccess(userId);
      _ensureCurrent(userId, epoch, generation);
      final current = await readCached(userId);
      final snapshot =
          (current ??
                  CalendarSnapshot(
                    events: const <AyueCalendarEvent>[],
                    googleEvents: const <AyueCalendarEvent>[],
                    mediatorAccess: enabled,
                    savedAt: DateTime.now(),
                  ))
              .copyWith(mediatorAccess: enabled, savedAt: DateTime.now());
      await _publish(userId, snapshot, generation);
      return enabled;
    }();
    _accessPending[key] = operation;
    return operation.whenComplete(() {
      if (identical(_accessPending[key], operation)) _accessPending.remove(key);
    });
  }

  Future<CalendarSnapshot> _refresh(
    String userId, {
    required bool forceGoogle,
    required bool includeGoogle,
  }) {
    final key = _key(userId);
    final pendingKey = (key.$1, key.$2, key.$3, forceGoogle, includeGoogle);
    final existing = _pending[pendingKey];
    if (existing != null) return existing;
    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(userId);
    final operation = () async {
      final now = DateTime.now();
      final current = await readCached(userId);
      final results = await Future.wait<dynamic>([
        _service.getCalendarEvents(
          userId: userId,
          from: now.subtract(const Duration(days: 1)),
          to: now.add(const Duration(days: 90)),
        ),
        _service.getMediatorCalendarAccess(userId),
      ]);
      if (!_current(userId, epoch, generation)) {
        throw StateError('Account changed');
      }

      var googleEvents = current?.googleEvents ?? const <AyueCalendarEvent>[];
      var googleSavedAt = current?.googleSavedAt;
      if (includeGoogle) {
        final google = await _fetchGoogle(
          userId,
          googleEvents,
          googleSavedAt,
          force: forceGoogle,
          epoch: epoch,
          generation: generation,
        );
        googleEvents = google.$1;
        googleSavedAt = google.$2;
      }
      final snapshot = CalendarSnapshot(
        events: List<AyueCalendarEvent>.unmodifiable(
          results[0] as List<AyueCalendarEvent>,
        ),
        googleEvents: List<AyueCalendarEvent>.unmodifiable(googleEvents),
        mediatorAccess: results[1] as bool,
        savedAt: DateTime.now(),
        googleSavedAt: googleSavedAt,
      );
      await _publish(userId, snapshot, generation);
      return snapshot;
    }();
    _pending[pendingKey] = operation;
    return operation.whenComplete(() {
      if (identical(_pending[pendingKey], operation)) {
        _pending.remove(pendingKey);
      }
    });
  }

  Future<CalendarSnapshot> _refreshGoogle(
    String userId,
    CalendarSnapshot current, {
    required bool force,
    required int epoch,
    required int generation,
  }) async {
    final google = await _fetchGoogle(
      userId,
      current.googleEvents,
      current.googleSavedAt,
      force: force,
      epoch: epoch,
      generation: generation,
    );
    final snapshot = current.copyWith(
      googleEvents: google.$1,
      googleSavedAt: google.$2,
      savedAt: current.savedAt,
    );
    await _publish(userId, snapshot, generation);
    return snapshot;
  }

  Future<(List<AyueCalendarEvent>, DateTime?)> _fetchGoogle(
    String userId,
    List<AyueCalendarEvent> cachedEvents,
    DateTime? cachedAt, {
    required bool force,
    required int epoch,
    required int generation,
  }) async {
    var events = cachedEvents;
    var savedAt = cachedAt;
    try {
      await _googleCalendar.ensureLoaded(userId, force: force);
      if (!_current(userId, epoch, generation)) {
        throw StateError('Account changed');
      }
      if (!_googleCalendar.connected) {
        // Keep the last successful Google snapshot when the account is
        // disconnected, its token is stale, or the connection check fails.
        // Clearing it here makes a transient auth/network state look like a
        // destructive calendar edit.
        return (events, savedAt);
      }
      final fresh =
          savedAt != null &&
          DateTime.now().toUtc().difference(savedAt.toUtc()) <=
              CalendarCache.googleFreshness;
      if (!force && fresh) return (events, savedAt);
      events = await _googleCalendar.fetchEvents(
        userId,
        from: DateTime.now().subtract(const Duration(days: 1)),
        to: DateTime.now().add(const Duration(days: 90)),
      );
      savedAt = DateTime.now().toUtc();
    } on GoogleCalendarApiException {
      // Keep the last successful Google snapshot on transient failures.
    }
    return (events, savedAt);
  }

  Future<void> _publish(
    String userId,
    CalendarSnapshot snapshot,
    int generation,
  ) async {
    if (!_current(userId, AppSession.instance.epoch, generation)) {
      throw StateError('Account changed');
    }
    final key = _key(userId);
    _memory[key] = snapshot;
    if (_persistCache) {
      unawaited(
        CalendarCache().save(
          userId,
          snapshot.events,
          snapshot.mediatorAccess,
          generation,
          googleEvents: snapshot.googleEvents,
          googleSavedAt: snapshot.googleSavedAt,
          savedAt: snapshot.savedAt,
        ),
      );
    }
    _updates.add(CalendarUpdate(ownerId: userId, snapshot: snapshot));
  }

  Future<AyueCalendarEvent> createEvent({
    required String userId,
    required String title,
    required String date,
    required String startTime,
    required String endTime,
    String timezone = 'Asia/Taipei',
    String location = '',
    String notes = '',
  }) async {
    final event = await _service.createCalendarEvent(
      userId: userId,
      title: title,
      date: date,
      startTime: startTime,
      endTime: endTime,
      timezone: timezone,
      location: location,
      notes: notes,
    );
    await _applyPersonalEvent(userId, event);
    return event;
  }

  Future<AyueCalendarEvent> cancelEvent({
    required String userId,
    required AyueCalendarEvent event,
  }) async {
    final updated = await _service.cancelCalendarEvent(
      userId: userId,
      event: event,
    );
    await _applyPersonalEvent(userId, updated);
    return updated;
  }

  Future<AyueCalendarEvent> updateEvent({
    required String userId,
    required AyueCalendarEvent event,
    required Map<String, dynamic> changes,
  }) async {
    final updated = await _service.updateCalendarEvent(
      userId: userId,
      event: event,
      changes: changes,
    );
    await _applyPersonalEvent(userId, updated);
    return updated;
  }

  Future<AyueCalendarEvent> rescheduleEvent({
    required String userId,
    required AyueCalendarEvent event,
    required String date,
    required String startTime,
    required String endTime,
    required String location,
    required String notes,
  }) async {
    final updated = await _service.rescheduleCalendarEvent(
      userId: userId,
      event: event,
      date: date,
      startTime: startTime,
      endTime: endTime,
      location: location,
      notes: notes,
    );
    await _applyPersonalEvent(userId, updated);
    return updated;
  }

  Future<AyueCalendarEvent> cancelReschedule({
    required String userId,
    required AyueCalendarEvent event,
  }) async {
    final updated = await _service.cancelCalendarReschedule(
      userId: userId,
      event: event,
    );
    await _applyPersonalEvent(userId, updated);
    return updated;
  }

  Future<bool> updateAccess({
    required String userId,
    required bool enabled,
  }) async {
    final saved = await _service.updateMediatorCalendarAccess(
      userId: userId,
      enabled: enabled,
    );
    final current = await readCached(userId);
    if (current != null) {
      await _publish(
        userId,
        current.copyWith(mediatorAccess: saved, savedAt: DateTime.now()),
        AppCache.instance.generation(userId),
      );
    }
    AppSession.instance.calendarRevision.value++;
    return saved;
  }

  Future<void> _applyPersonalEvent(
    String userId,
    AyueCalendarEvent event,
  ) async {
    final current = await readCached(userId);
    final base =
        current ??
        CalendarSnapshot(
          events: const <AyueCalendarEvent>[],
          googleEvents: const <AyueCalendarEvent>[],
          mediatorAccess: true,
          savedAt: DateTime.now(),
        );
    final events = [
      ...base.events.where((item) => item.eventId != event.eventId),
      event,
    ];
    await _publish(
      userId,
      base.copyWith(events: events, savedAt: DateTime.now()),
      AppCache.instance.generation(userId),
    );
    AppSession.instance.calendarRevision.value++;
  }

  CalendarSnapshot? _fromJson(Map<String, dynamic> saved) {
    final savedAt =
        DateTime.tryParse(saved['saved_at']?.toString() ?? '') ??
        DateTime(1970);
    List<AyueCalendarEvent> parse(Object? raw) => raw is List
        ? raw
              .whereType<Map>()
              .map(
                (item) =>
                    AyueCalendarEvent.fromJson(Map<String, dynamic>.from(item)),
              )
              .where((event) => event.eventId.isNotEmpty)
              .toList()
        : <AyueCalendarEvent>[];
    return CalendarSnapshot(
      events: List<AyueCalendarEvent>.unmodifiable(parse(saved['events'])),
      googleEvents: List<AyueCalendarEvent>.unmodifiable(
        parse(
          saved['google_events'],
        ).where((event) => event.sourceType == 'google').toList(),
      ),
      mediatorAccess: saved['mediator_access'] != false,
      savedAt: savedAt,
      googleSavedAt: DateTime.tryParse(
        saved['google_saved_at']?.toString() ?? '',
      )?.toUtc(),
    );
  }

  (String, int, int) _key(String userId) =>
      (userId, AppSession.instance.epoch, AppCache.instance.generation(userId));

  bool _current(String userId, int epoch, int generation) =>
      AppSession.instance.epoch == epoch &&
      (AppSession.instance.userId == null ||
          AppSession.instance.userId == userId) &&
      AppCache.instance.isCurrent(userId, generation);

  void _ensureCurrent(String userId, int epoch, int generation) {
    if (!_current(userId, epoch, generation)) {
      throw StateError('Account changed');
    }
  }

  void clearUser(String userId) {
    _memory.removeWhere((key, _) => key.$1 == userId);
    _pending.removeWhere((key, _) => key.$1 == userId);
    _googlePending.removeWhere((key, _) => key.$1 == userId);
    _accessPending.removeWhere((key, _) => key.$1 == userId);
  }

  void clear() {
    _memory.clear();
    _pending.clear();
    _googlePending.clear();
    _accessPending.clear();
  }

  void dispose() {
    if (_ownsService) _createdService?.dispose();
  }
}
