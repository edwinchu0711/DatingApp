import '../services/app_voice/app_voice_surface.dart';
import '../services/app_voice/app_voice_interaction.dart';
import 'package:dating_app/theme/app_typography.dart';
import 'dart:async';
import '../services/app_session.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_scope.dart';
import '../services/calendar_repository.dart';
import '../services/calendar_event_sections.dart';
import '../services/calendar_creation_notice.dart';
import '../services/google_calendar_api_service.dart';
import '../services/google_calendar_connection_controller.dart';
import 'package:flutter/material.dart';

import '../services/ayue_v3_api_service.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/google_place_search_field.dart';

class AyueCalendarPage extends StatefulWidget {
  final String userId;
  final AyueV3ApiService? api;

  const AyueCalendarPage({super.key, required this.userId, this.api});

  @override
  State<AyueCalendarPage> createState() => _AyueCalendarPageState();
}

class _AyueCalendarPageState extends State<AyueCalendarPage>
    with WidgetsBindingObserver
    implements AppVoicePageScope {
  late final CalendarRepository _calendarRepository = widget.api == null
      ? CalendarRepository.instance
      : CalendarRepository(api: widget.api);
  late final StreamSubscription<CalendarUpdate> _calendarSubscription;
  List<AyueCalendarEvent> _events = const [];
  List<AyueCalendarEvent> _googleEvents = const [];
  bool _loading = true;
  bool _saving = false;
  bool _mediatorAccess = true;
  bool _refreshing = false;
  String? _loadError;
  bool _hasSnapshot = false;
  bool _showingCachedData = false;
  bool _refreshAgain = false;
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _eventKeys = {};
  CreatedCalendarEvent? _createdNotice;
  CreatedCalendarEvent? _revealedNotice;
  bool _revealingCreated = false;
  String? _highlightedEventId;
  Timer? _highlightTimer;
  Timer? _dayTimer;
  DateTime _calendarDay = DateUtils.dateOnly(DateTime.now());
  bool _synced = false;
  bool _wasReadOnly = false;
  DateTime? _googleCachedAt;
  final int _sessionEpoch = AppSession.instance.epoch;
  bool get _canEdit => _synced && !AppSession.instance.readOnly && !_saving;
  late final GoogleCalendarConnectionController _googleCalendar =
      GoogleCalendarConnectionController.instance;

  List<CalendarEventSection> get _eventSections =>
      groupCalendarEvents([..._events, ..._googleEvents], now: _calendarDay);

  List<AyueCalendarEvent> get _displayEvents =>
      _eventSections.expand((section) => section.events).toList();

  void _scheduleDayRollover() {
    _dayTimer?.cancel();
    final now = DateTime.now();
    final nextDay = DateTime(now.year, now.month, now.day + 1);
    _dayTimer = Timer(
      nextDay.difference(now) + const Duration(milliseconds: 50),
      _updateCalendarDay,
    );
  }

  void _updateCalendarDay() {
    if (!mounted) return;
    final today = DateUtils.dateOnly(DateTime.now());
    if (today != _calendarDay) {
      setState(() => _calendarDay = today);
      unawaited(_load(forceRefresh: true));
    }
    _scheduleDayRollover();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _updateCalendarDay();
    } else {
      _dayTimer?.cancel();
    }
  }

  @override
  AppVoicePageContext get voiceContext =>
      const AppVoicePageContext(scope: 'calendar');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleDayRollover();
    AppVoiceScopeRegistry.instance.register(this);
    _wasReadOnly = AppSession.instance.readOnly;
    AppSession.instance.addListener(_sessionChanged);
    AppSession.instance.calendarRevision.addListener(_calendarChanged);
    CalendarCreationNotice.instance.addListener(_creationChanged);
    _googleCalendar.addListener(_googleCalendarChanged);
    _calendarSubscription = _calendarRepository.updates.listen((update) {
      if (!mounted ||
          update.ownerId != widget.userId ||
          AppSession.instance.epoch != _sessionEpoch) {
        return;
      }
      _applySnapshot(update.snapshot);
    });
    _restoreAndLoad();
    _creationChanged();
  }

  void _googleCalendarChanged() {
    if (mounted) setState(() {});
  }

  void _sessionChanged() {
    if (!mounted) return;
    final readOnly = AppSession.instance.readOnly;
    if (readOnly) {
      _synced = false;
      _showingCachedData = _hasSnapshot;
    }
    if (AppSession.instance.userId != widget.userId) {
      _googleEvents = const [];
      _googleCachedAt = null;
    }
    final reconnect = _wasReadOnly && !readOnly;
    _wasReadOnly = readOnly;
    setState(() {});
    if (reconnect) unawaited(_load(forceRefresh: true));
  }

  void _calendarChanged() {
    if (mounted) unawaited(_load(forceRefresh: true));
  }

  void _creationChanged() {
    final request = CalendarCreationNotice.instance.forOwner(widget.userId);
    if (!mounted || request == null || identical(request, _createdNotice)) {
      return;
    }
    _createdNotice = request;
    setState(() {
      _events = [
        ..._events.where((event) => event.eventId != request.event.eventId),
        request.event,
      ];
      _loading = false;
    });
    unawaited(_load(forceRefresh: true));
    _scheduleCreatedFocus();
  }

  void _scheduleCreatedFocus() {
    final request = _createdNotice;
    if (_loading ||
        _refreshing ||
        request == null ||
        identical(request, _revealedNotice) ||
        _revealingCreated) {
      return;
    }
    _revealingCreated = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        for (var attempt = 0; attempt < 16; attempt++) {
          if (!mounted ||
              !identical(request, _createdNotice) ||
              !_scrollController.hasClients) {
            return;
          }
          if (ModalRoute.of(context)?.isCurrent == false) return;
          final target = _eventKeys[request.event.eventId]?.currentContext;
          if (target != null && target.mounted) {
            await Scrollable.ensureVisible(
              target,
              alignment: .35,
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOutCubic,
            );
            if (!mounted || !identical(request, _createdNotice)) return;
            _revealedNotice = request;
            CalendarCreationNotice.instance.consume(request);
            _highlightTimer?.cancel();
            setState(() => _highlightedEventId = request.event.eventId);
            _highlightTimer = Timer(const Duration(milliseconds: 2400), () {
              if (mounted) setState(() => _highlightedEventId = null);
            });
            return;
          }
          final events = _displayEvents;
          final index = events.indexWhere(
            (event) => event.eventId == request.event.eventId,
          );
          if (index < 0) return;
          final built = <int>[
            for (var i = 0; i < events.length; i++)
              if (_eventKeys[events[i].eventId]?.currentContext != null) i,
          ];
          final position = _scrollController.position;
          final next = built.isEmpty
              ? position.maxScrollExtent * index / events.length
              : position.pixels +
                    (index > built.last ? 1 : -1) *
                        position.viewportDimension *
                        .8;
          final offset = next.clamp(0.0, position.maxScrollExtent).toDouble();
          if ((offset - position.pixels).abs() < 1) return;
          await _scrollController.animateTo(
            offset,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
          );
        }
      } finally {
        _revealingCreated = false;
        if (mounted && !identical(request, _createdNotice)) {
          _scheduleCreatedFocus();
        }
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dayTimer?.cancel();
    AppVoiceScopeRegistry.instance.unregister(this);
    AppSession.instance.removeListener(_sessionChanged);
    AppSession.instance.calendarRevision.removeListener(_calendarChanged);
    CalendarCreationNotice.instance.removeListener(_creationChanged);
    _highlightTimer?.cancel();
    _scrollController.dispose();
    _googleCalendar.removeListener(_googleCalendarChanged);
    _calendarSubscription.cancel();
    if (widget.api != null) _calendarRepository.dispose();
    super.dispose();
  }

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    return const AppVoiceActionResult.failure('行事曆操作會由阿月處理。');
  }

  Future<void> _restoreAndLoad() async {
    try {
      final snapshot = await _calendarRepository.readCached(widget.userId);
      if (!mounted) return;
      if (snapshot != null) _applySnapshot(snapshot, cached: true);
    } catch (_) {
      // Let the load path report a recoverable error if restoring failed.
    }
    if (mounted) await _load(forceRefresh: true);
  }

  Future<void> _load({
    bool forceGoogle = false,
    bool forceRefresh = false,
  }) async {
    if (_refreshing) {
      _refreshAgain = _refreshAgain || forceRefresh || forceGoogle;
      return;
    }
    setState(() {
      _refreshing = true;
      _loadError = null;
      if (!_hasSnapshot) _loading = true;
    });
    try {
      final snapshot = await _calendarRepository.load(
        widget.userId,
        forceRefresh: forceRefresh || forceGoogle,
        forceGoogle: forceGoogle,
      );
      if (mounted) {
        _applySnapshot(snapshot, cached: AppSession.instance.readOnly);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadError = AppSession.instance.readOnly
              ? '目前離線，尚無已儲存的行程。連線後請重新載入。'
              : _hasSnapshot
              ? '行程更新失敗，先顯示上次儲存的內容。'
              : '目前無法讀取行程，請檢查連線後重試。';
          _showingCachedData = _hasSnapshot;
        });
      }
    } finally {
      _refreshing = false;
      if (mounted) setState(() => _loading = false);
      if (mounted && _refreshAgain) {
        _refreshAgain = false;
        unawaited(_load(forceRefresh: true));
      } else if (mounted) {
        _scheduleCreatedFocus();
      }
    }
  }

  void _applySnapshot(CalendarSnapshot snapshot, {bool cached = false}) {
    if (!mounted) return;
    setState(() {
      _synced = !cached && !AppSession.instance.readOnly;
      _hasSnapshot = true;
      _showingCachedData = cached;
      _loadError = null;
      _events = List<AyueCalendarEvent>.of(snapshot.events);
      final created = _createdNotice?.event;
      if (created != null &&
          !_events.any((event) => event.eventId == created.eventId)) {
        _events = [..._events, created];
      }
      _googleEvents = List<AyueCalendarEvent>.of(snapshot.googleEvents);
      _mediatorAccess = snapshot.mediatorAccess;
      _googleCachedAt = snapshot.googleSavedAt;
      _loading = false;
    });
    _scheduleCreatedFocus();
  }

  Future<void> _createEvent() async {
    final draft = await showDialog<_CalendarDraft>(
      context: context,
      builder: (context) => const _CalendarEditorDialog(),
    );
    if (draft == null || _saving) return;
    setState(() => _saving = true);
    try {
      final created = await _calendarRepository.createEvent(
        userId: widget.userId,
        title: draft.title,
        date: draft.date,
        startTime: draft.startTime,
        endTime: draft.endTime,
        location: draft.location,
        notes: draft.notes,
      );
      CalendarCreationNotice.instance.publish(widget.userId, created);
      await _load();
    } catch (error) {
      if (mounted) _showError(error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _cancelEvent(AyueCalendarEvent event) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          '取消行程？',
          style: TextStyle(
            fontSize: AppFontSize.medium,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          '確定取消「${event.title}」嗎？完成後會更新你的行事曆。',
          style: const TextStyle(fontSize: AppFontSize.medium),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(fontSize: AppFontSize.small),
            ),
            child: const Text('保留'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(fontSize: AppFontSize.small),
            ),
            child: const Text('取消行程'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _calendarRepository.cancelEvent(
        userId: widget.userId,
        event: event,
      );
      await _load();
    } on AyueV3ApiException catch (error) {
      if (error.statusCode == 409) await _load();
      if (mounted) _showError(error.toString());
    }
  }

  Future<void> _rescheduleEvent(AyueCalendarEvent event) async {
    final draft = await showDialog<_CalendarDraft>(
      context: context,
      builder: (context) => _CalendarEditorDialog(event: event),
    );
    if (draft == null || _saving) return;
    setState(() => _saving = true);
    try {
      await _calendarRepository.rescheduleEvent(
        userId: widget.userId,
        event: event,
        date: draft.date,
        startTime: draft.startTime,
        endTime: draft.endTime,
        location: draft.location,
        notes: draft.notes,
      );
      await _load();
    } on AyueV3ApiException catch (error) {
      if (error.statusCode == 409) await _load();
      if (mounted) _showError(error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editPersonalEvent(AyueCalendarEvent event) async {
    if (_saving || event.sourceType != 'personal' || event.allDay) return;
    final draft = await showDialog<_CalendarDraft>(
      context: context,
      builder: (context) =>
          _CalendarEditorDialog(event: event, editPersonal: true),
    );
    if (draft == null || _saving) return;
    setState(() => _saving = true);
    try {
      await _calendarRepository.updateEvent(
        userId: widget.userId,
        event: event,
        changes: <String, dynamic>{
          'title': draft.title,
          'date': draft.date,
          'start_time': draft.startTime,
          'end_time': draft.endTime,
          'location': draft.location,
          'notes': draft.notes,
        },
      );
      await _load();
    } on AyueV3ApiException catch (error) {
      if (error.statusCode == 409) await _load();
      if (mounted) _showError(error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _withdrawReschedule(AyueCalendarEvent event) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _calendarRepository.cancelReschedule(
        userId: widget.userId,
        event: event,
      );
      await _load();
    } on AyueV3ApiException catch (error) {
      if (error.statusCode == 409) await _load();
      if (mounted) _showError(error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildLoadNotice() {
    final message =
        _loadError ??
        (AppSession.instance.readOnly
            ? '目前離線，顯示上次儲存的行程；連線後可繼續編輯。'
            : '先顯示上次儲存的行程，正在更新…');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        radius: 14,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: TextStyle(color: DreamyColors.textPrimaryColor(context)),
              ),
            ),
            if (_loadError != null || AppSession.instance.readOnly)
              TextButton.icon(
                onPressed: _refreshing ? null : () => _load(forceRefresh: true),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('重新載入'),
              ),
          ],
        ),
      ),
    );
  }

  Map<String, dynamic> _voiceScreenContent(List<AyueCalendarEvent> events) {
    String dateOf(DateTime? value) =>
        value == null ? '' : value.toLocal().toIso8601String().split('T').first;
    String timeOf(DateTime? value) => value == null
        ? ''
        : value.toLocal().toIso8601String().substring(11, 16);
    return <String, dynamic>{
      'kind': 'calendar_events',
      'content_permission': 'calendar_read',
      'title': '阿月行事曆',
      'item_count': events.length,
      'truncated': events.length > 20,
      'items': [
        for (final event in events.take(20))
          <String, dynamic>{
            'title': event.title,
            'date': dateOf(event.startAt),
            'start_time': timeOf(event.startAt),
            'end_time': timeOf(event.endAt),
            'location': event.location,
            'source_type': event.sourceType,
            'status': event.status,
          },
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final sections = _eventSections;
    final displayEvents = sections.expand((section) => section.events).toList();
    final googleStatus = switch (_googleCalendar.status.state) {
      GoogleCalendarConnectionState.connected => '已連接',
      GoogleCalendarConnectionState.reauthRequired => '需重新連接',
      _ => _googleCachedAt == null ? '未連接' : '已快取',
    };
    final accessStatus = _mediatorAccess ? '已允許' : '未允許';
    return AppVoiceSurface(
      ownerId: widget.userId,
      scope: 'calendar',
      ready: _canEdit,
      actions: const [
        'calendar.query',
        'calendar.create',
        'calendar.update',
        'calendar.cancel',
        'ui.target.select',
      ],
      targets: [
        for (final event in displayEvents.where(
          (event) => event.sourceType != 'google',
        ))
          AppVoiceTarget(
            key: event.eventId,
            kind: 'calendar_event',
            label: event.title,
            localId: event.eventId,
            revision: event.revision,
            attributes: {
              'source_type': event.sourceType,
              'date':
                  event.startAt?.toLocal().toIso8601String().split('T').first ??
                  '',
              'start_time':
                  event.startAt?.toLocal().toIso8601String().substring(
                    11,
                    16,
                  ) ??
                  '',
              'end_time':
                  event.endAt?.toLocal().toIso8601String().substring(11, 16) ??
                  '',
              'status': event.status,
            },
            actions: [
              'ui.target.select',
              if (event.sourceType == 'personal' &&
                  event.status != 'cancelled') ...[
                'calendar.update',
                'calendar.cancel',
              ],
            ],
          ),
      ],
      screenContent: _voiceScreenContent(displayEvents),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('阿月行事曆'),
          actions: [
            IconButton(
              tooltip: '重新載入行程',
              onPressed: _loading || _refreshing
                  ? null
                  : () => _load(forceGoogle: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        floatingActionButton: AppVoiceInteractionAnchor(
          anchorIds: const <String>[
            'voice.calendar.editor',
            'voice.intent.calendar.create',
          ],
          child: FloatingActionButton.extended(
            onPressed: _canEdit ? _createEvent : null,
            icon: const Icon(Icons.add, size: 18),
            label: const Text(
              '新增行程',
              style: TextStyle(fontSize: AppFontSize.medium),
            ),
          ),
        ),
        body: ListView(
          controller: _scrollController,
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          children: [
            Semantics(
              label: 'Google 日曆$googleStatus，阿月讀取$accessStatus',
              child: Padding(
                padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 13,
                      color: DreamyColors.textSubColor(context),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        'Google 日曆：$googleStatus  ·  阿月讀取：$accessStatus',
                        key: const Key('calendar_access_status_line'),
                        style: TextStyle(
                          color: DreamyColors.textSubColor(context),
                          fontSize: AppFontSize.small,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_loadError != null || _showingCachedData) _buildLoadNotice(),
            if (_refreshing && _hasSnapshot)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: LinearProgressIndicator(),
              ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (displayEvents.isEmpty &&
                _loadError == null &&
                !_showingCachedData)
              GlassCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
                radius: 14,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.event_note_outlined,
                        size: 28,
                        color: DreamyColors.textSubColor(context),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '接下來 90 天還沒有行程。',
                        style: TextStyle(
                          fontSize: AppFontSize.small,
                          color: DreamyColors.textSubColor(context),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              for (final section in sections) ...[
                _buildSectionHeading(section),
                if (section.events.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 0, 2, 20),
                    child: Text(
                      '今天沒有安排。',
                      style: TextStyle(
                        color: DreamyColors.textSubColor(context),
                      ),
                    ),
                  ),
                ...section.events.map((event) {
                  final isGoogle = event.sourceType == 'google';
                  final card = _CalendarEventCard(
                    event: event,
                    showEdit:
                        !isGoogle &&
                        event.sourceType == 'personal' &&
                        !event.allDay &&
                        event.status != 'cancelled',
                    onEdit:
                        !isGoogle &&
                            _canEdit &&
                            event.sourceType == 'personal' &&
                            !event.allDay &&
                            event.status != 'cancelled'
                        ? () => _editPersonalEvent(event)
                        : null,
                    showReschedule:
                        !isGoogle &&
                        event.sourceType == 'date' &&
                        event.status == 'confirmed',
                    onReschedule:
                        !isGoogle &&
                            _canEdit &&
                            event.sourceType == 'date' &&
                            event.status == 'confirmed'
                        ? () => _rescheduleEvent(event)
                        : null,
                    showWithdraw:
                        !isGoogle &&
                        event.sourceType == 'date' &&
                        event.status == 'pending_reconfirmation',
                    onWithdraw:
                        !isGoogle &&
                            _canEdit &&
                            event.sourceType == 'date' &&
                            event.status == 'pending_reconfirmation'
                        ? () => _withdrawReschedule(event)
                        : null,
                    showCancel: !isGoogle && event.status != 'cancelled',
                    onCancel:
                        isGoogle || !_canEdit || event.status == 'cancelled'
                        ? null
                        : () => _cancelEvent(event),
                  );
                  return AnimatedContainer(
                    key: _eventKeys.putIfAbsent(
                      event.eventId,
                      () => GlobalKey(),
                    ),
                    duration: const Duration(milliseconds: 550),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: _highlightedEventId == event.eventId
                          ? [
                              BoxShadow(
                                color: const Color(
                                  0xFFE7AE56,
                                ).withValues(alpha: .55),
                                blurRadius: 18,
                                spreadRadius: 3,
                              ),
                            ]
                          : const [],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: isGoogle
                          ? card
                          : AppVoiceTargetMarker(
                              targetKey: event.eventId,
                              child: card,
                            ),
                    ),
                  );
                }),
              ],
            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeading(CalendarEventSection section) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 12, 2, 10),
    child: Semantics(
      header: true,
      child: Row(
        children: [
          Expanded(
            child: Text(
              section.id == 'today'
                  ? '今天 · ${_calendarDay.month}/${_calendarDay.day}'
                  : section.title,
              key: ValueKey('calendar-section-${section.id}'),
              style: TextStyle(
                fontSize: AppFontSize.large,
                fontWeight: FontWeight.w700,
                color: DreamyColors.textPrimaryColor(context),
              ),
            ),
          ),
          Text(
            '${section.events.length} 項',
            style: TextStyle(color: DreamyColors.textSubColor(context)),
          ),
        ],
      ),
    ),
  );
}

class _CalendarEventCard extends StatelessWidget {
  final AyueCalendarEvent event;
  final VoidCallback? onEdit;
  final VoidCallback? onCancel;
  final VoidCallback? onReschedule;
  final VoidCallback? onWithdraw;
  final bool showEdit;
  final bool showCancel;
  final bool showReschedule;
  final bool showWithdraw;

  const _CalendarEventCard({
    required this.event,
    this.onEdit,
    this.onCancel,
    this.onReschedule,
    this.onWithdraw,
    this.showEdit = false,
    this.showCancel = false,
    this.showReschedule = false,
    this.showWithdraw = false,
  });

  @override
  Widget build(BuildContext context) {
    final start = event.startAt?.toLocal();
    final end = event.endAt?.toLocal();
    final isDate = event.sourceType == 'date';
    final isGoogle = event.sourceType == 'google';
    final isLight = DreamyColors.isLight(context);

    return GlassCard(
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  event.title,
                  style: TextStyle(
                    fontSize: AppFontSize.medium,
                    fontWeight: FontWeight.w600,
                    color: DreamyColors.textPrimaryColor(context),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: isGoogle
                      ? const Color(0xFF4285F4).withValues(alpha: 0.12)
                      : isDate
                      ? DreamyColors.brand(context).withValues(alpha: 0.15)
                      : DreamyColors.textSubColor(
                          context,
                        ).withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isGoogle
                        ? const Color(0xFF4285F4).withValues(alpha: 0.38)
                        : isDate
                        ? DreamyColors.brand(context).withValues(alpha: 0.35)
                        : DreamyColors.border(context),
                    width: 0.8,
                  ),
                ),
                child: Text(
                  isGoogle ? 'Google' : (isDate ? '共同約會' : '個人行程'),
                  style: TextStyle(
                    fontSize: AppFontSize.small,
                    fontWeight: FontWeight.w600,
                    color: isGoogle
                        ? const Color(0xFF2F6FC1)
                        : isDate
                        ? (isLight
                              ? const Color(0xFF8A5800)
                              : DreamyColors.brand(context))
                        : DreamyColors.textSubColor(context),
                  ),
                ),
              ),
            ],
          ),
          if (start != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  event.allDay
                      ? Icons.calendar_today_outlined
                      : Icons.access_time_rounded,
                  size: 13.5,
                  color: DreamyColors.textSubColor(context),
                ),
                const SizedBox(width: 5),
                Text(
                  calendarEventScheduleLabel(
                    start: start,
                    end: end,
                    allDay: event.allDay,
                  ),
                  style: TextStyle(
                    fontSize: AppFontSize.small,
                    fontWeight: FontWeight.w500,
                    color: DreamyColors.textPrimaryColor(context),
                  ),
                ),
              ],
            ),
          ],
          if (event.location.isNotEmpty) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 13.5,
                  color: DreamyColors.textSubColor(context),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '地點：${event.location}',
                    style: TextStyle(
                      fontSize: AppFontSize.small,
                      color: DreamyColors.textSubColor(context),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          if (event.pendingChange != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: Colors.amber.withValues(alpha: 0.35),
                  width: 0.8,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 13,
                    color: Colors.amber,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      _pendingChangeLabel(event.pendingChange!),
                      style: TextStyle(
                        fontSize: AppFontSize.small,
                        fontWeight: FontWeight.w500,
                        color: isLight
                            ? const Color(0xFF8A5800)
                            : Colors.amber.shade200,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (showEdit || showCancel || showReschedule || showWithdraw) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 4,
                runSpacing: 2,
                children: [
                  if (showEdit)
                    OutlinedButton(
                      onPressed: onEdit,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        textStyle: const TextStyle(fontSize: AppFontSize.small),
                      ),
                      child: const Text('編輯'),
                    ),
                  if (showCancel)
                    TextButton(
                      onPressed: onCancel,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        textStyle: const TextStyle(fontSize: AppFontSize.small),
                      ),
                      child: const Text('取消'),
                    ),
                  if (showReschedule)
                    FilledButton.tonal(
                      onPressed: onReschedule,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        textStyle: const TextStyle(fontSize: AppFontSize.small),
                      ),
                      child: const Text('提出改期'),
                    ),
                  if (showWithdraw)
                    OutlinedButton(
                      onPressed: onWithdraw,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        textStyle: const TextStyle(fontSize: AppFontSize.small),
                      ),
                      child: const Text('撤回改期'),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CalendarDraft {
  final String title;
  final String date;
  final String startTime;
  final String endTime;
  final String location;
  final String notes;

  const _CalendarDraft({
    required this.title,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.location,
    required this.notes,
  });
}

class _CalendarEditorDialog extends StatefulWidget {
  final AyueCalendarEvent? event;
  final bool editPersonal;

  const _CalendarEditorDialog({this.event, this.editPersonal = false});

  @override
  State<_CalendarEditorDialog> createState() => _CalendarEditorDialogState();
}

class _CalendarEditorDialogState extends State<_CalendarEditorDialog> {
  final _titleFocus = FocusNode();
  String? _titleError;
  static final List<TimeOfDay> _timeOptions = List<TimeOfDay>.unmodifiable(
    List<TimeOfDay>.generate(
      48,
      (index) => TimeOfDay(hour: index ~/ 2, minute: (index % 2) * 30),
    ),
  );

  late final TextEditingController _title;
  late final TextEditingController _location;
  late final TextEditingController _notes;
  late DateTime _date;
  late TimeOfDay _start;
  late TimeOfDay _end;

  bool get _isReschedule => widget.event != null && !widget.editPersonal;
  bool get _isPersonalEdit => widget.event != null && widget.editPersonal;

  @override
  void initState() {
    super.initState();
    final event = widget.event;
    final start = event?.startAt?.toLocal();
    final end = event?.endAt?.toLocal();
    _title = TextEditingController(text: event?.title ?? '');
    _title.addListener(_clearTitleError);
    _location = TextEditingController(text: event?.location ?? '');
    _notes = TextEditingController(text: event?.notes ?? '');
    _date = start ?? DateTime.now().add(const Duration(days: 1));
    _start = start == null
        ? const TimeOfDay(hour: 19, minute: 0)
        : TimeOfDay.fromDateTime(start);
    _end = end == null
        ? const TimeOfDay(hour: 20, minute: 0)
        : TimeOfDay.fromDateTime(end);
    if (_minutesOfDay(_end) <= _minutesOfDay(_start)) {
      _end = _timeFromMinutes(
        (_minutesOfDay(_start) + 60).clamp(30, 23 * 60 + 30),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        _isReschedule
            ? '提出約會改期'
            : _isPersonalEdit
            ? '編輯行程'
            : '新增行程',
        style: const TextStyle(
          fontSize: AppFontSize.medium,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!_isReschedule) ...[
              SystemInputField(
                controller: _title,
                focusNode: _titleFocus,
                label: '標題',
                hint: '例如：吃飯、看電影或散步',
              ),
              if (_titleError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _titleError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 10),
            ],
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const Icon(Icons.calendar_today_outlined, size: 18),
                title: const Text(
                  '日期 *',
                  style: TextStyle(fontSize: AppFontSize.small),
                ),
                subtitle: Text(
                  _dateOnly(_date),
                  style: const TextStyle(
                    fontSize: AppFontSize.medium,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () async {
                  final now = DateTime.now();
                  final today = DateTime(now.year, now.month, now.day);
                  final initialDate = _date.isBefore(today) ? today : _date;
                  final picked = await showDatePicker(
                    context: context,
                    firstDate: today,
                    lastDate: today.add(const Duration(days: 365)),
                    initialDate: initialDate,
                  );
                  if (picked != null) setState(() => _date = picked);
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _timeDropdown(
                    '開始時間 *',
                    _start,
                    _availableTimes(_start, maximum: 23 * 60),
                    (value) {
                      _start = value;
                      if (_minutesOfDay(_end) <= _minutesOfDay(_start)) {
                        final adjusted = (_minutesOfDay(_start) + 60).clamp(
                          30,
                          23 * 60 + 30,
                        );
                        _end = _timeFromMinutes(adjusted.toInt());
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _timeDropdown(
                    '結束時間 *',
                    _end,
                    _availableTimes(_end, minimum: _minutesOfDay(_start) + 1),
                    (value) => _end = value,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            GooglePlaceSearchField(
              controller: _location,
              label: '地點',
              hint: '輸入店名或地址，例如：台北車站',
            ),
            const SizedBox(height: 10),
            SystemInputField(
              controller: _notes,
              minLines: 1,
              maxLines: 3,
              label: '備註',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            textStyle: const TextStyle(fontSize: AppFontSize.small),
          ),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (_title.text.trim().isEmpty) {
              setState(() => _titleError = '請填寫行程標題');
              _titleFocus.requestFocus();
              return;
            }
            Navigator.pop(
              context,
              _CalendarDraft(
                title: _title.text.trim(),
                date: _dateOnly(_date),
                startTime: _clock(_start),
                endTime: _clock(_end),
                location: _location.text.trim(),
                notes: _notes.text.trim(),
              ),
            );
          },
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            textStyle: const TextStyle(fontSize: AppFontSize.small),
          ),
          child: Text(
            _isReschedule
                ? '送出改期'
                : _isPersonalEdit
                ? '儲存'
                : '建立',
          ),
        ),
      ],
    );
  }

  Widget _timeDropdown(
    String label,
    TimeOfDay value,
    List<TimeOfDay> options,
    ValueChanged<TimeOfDay> save,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        OtterDropdownField<int>(
          value: _minutesOfDay(value),
          isExpanded: true,
          hintText: '選擇時間',
          items: options
              .map(
                (option) => DropdownMenuItem<int>(
                  value: _minutesOfDay(option),
                  child: Text(_clock(option)),
                ),
              )
              .toList(),
          onChanged: (minutes) {
            if (minutes == null) return;
            setState(() => save(_timeFromMinutes(minutes)));
          },
        ),
      ],
    );
  }

  void _clearTitleError() {
    if (_titleError != null && _title.text.trim().isNotEmpty) {
      setState(() => _titleError = null);
    }
  }

  List<TimeOfDay> _availableTimes(
    TimeOfDay current, {
    int minimum = 0,
    int maximum = 23 * 60 + 30,
  }) {
    final minutes = <int>{
      ..._timeOptions.map(_minutesOfDay),
      _minutesOfDay(current),
    }.where((value) => value >= minimum && value <= maximum).toList()..sort();
    return minutes.map(_timeFromMinutes).toList();
  }

  int _minutesOfDay(TimeOfDay value) => value.hour * 60 + value.minute;

  TimeOfDay _timeFromMinutes(int minutes) {
    return TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
  }

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }
}

String _dateOnly(DateTime value) {
  return '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}

String _clock(TimeOfDay value) {
  return '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}

String _dateLabel(DateTime value) => '${value.month}/${value.day}';

String _timeLabel(DateTime value) {
  return '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}

String calendarEventScheduleLabel({
  required DateTime start,
  DateTime? end,
  required bool allDay,
}) {
  if (allDay) {
    final inclusiveEnd = end != null && end.isAfter(start)
        ? end.subtract(const Duration(microseconds: 1))
        : start;
    final dateRange = _isSameCalendarDate(start, inclusiveEnd)
        ? _dateLabel(start)
        : '${_dateLabel(start)}–${_dateLabel(inclusiveEnd)}';
    return '$dateRange 全天';
  }

  if (end == null) {
    return '${_dateLabel(start)} ${_timeLabel(start)}';
  }
  if (_isSameCalendarDate(start, end)) {
    return '${_dateLabel(start)} ${_timeLabel(start)}–${_timeLabel(end)}';
  }
  return '${_dateLabel(start)} ${_timeLabel(start)}–${_dateLabel(end)} ${_timeLabel(end)}';
}

bool _isSameCalendarDate(DateTime first, DateTime second) {
  return first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;
}

String _pendingChangeLabel(Map<String, dynamic> change) {
  final date = change['date']?.toString() ?? '';
  final start = change['start_time']?.toString() ?? '';
  final end = change['end_time']?.toString() ?? '';
  final schedule = [
    date,
    [start, end].where((value) => value.isNotEmpty).join('–'),
  ].where((value) => value.isNotEmpty).join(' ');
  return schedule.isEmpty ? '有一筆待雙方確認的改期' : '提議改到 $schedule';
}
