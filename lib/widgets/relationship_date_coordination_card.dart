import 'package:dating_app/theme/app_typography.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/ayue_v3_api_service.dart';
import 'custom_widgets.dart';

class RelationshipDateCoordinationCard extends StatefulWidget {
  final String currentUserId;
  final String otherUserId;
  final Map<String, dynamic> metadata;
  final String description;
  final Future<void> Function() onChanged;
  final VoidCallback? onOpenCalendar;

  const RelationshipDateCoordinationCard({
    super.key,
    required this.currentUserId,
    required this.otherUserId,
    required this.metadata,
    required this.description,
    required this.onChanged,
    this.onOpenCalendar,
  });

  @override
  State<RelationshipDateCoordinationCard> createState() =>
      _RelationshipDateCoordinationCardState();
}

class _RelationshipDateCoordinationCardState
    extends State<RelationshipDateCoordinationCard> {
  final AyueV3ApiService _service = AyueV3ApiService();
  bool _busy = false;

  String get _coordinationId =>
      widget.metadata['coordination_id']?.toString() ?? '';
  String get _status => widget.metadata['status']?.toString() ?? '';
  int? get _revision => _asInt(widget.metadata['revision']);
  Map<String, dynamic> get _form => widget.metadata['form'] is Map
      ? Map<String, dynamic>.from(widget.metadata['form'] as Map)
      : const <String, dynamic>{};

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await widget.onChanged();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _respond(bool accepted) => _run(() async {
    await _service.respondToRelationshipDateInvite(
      userId: widget.currentUserId,
      otherId: widget.otherUserId,
      coordinationId: _coordinationId,
      accepted: accepted,
    );
  });

  Future<void> _edit() async {
    final revision = _revision;
    if (revision == null || _busy) return;
    final updated = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _RelationshipDateEditorDialog(initial: _form),
    );
    if (updated == null) return;
    await _run(() async {
      await _service.updateRelationshipDate(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
        coordinationId: _coordinationId,
        revision: revision,
        form: updated,
      );
    });
  }

  Future<void> _confirm() {
    final revision = _revision;
    if (revision == null) return Future<void>.value();
    return _run(() async {
      await _service.confirmRelationshipDate(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
        coordinationId: _coordinationId,
        revision: revision,
      );
    });
  }

  Future<void> _cancel() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('取消這次約會協調？'),
        content: const Text('取消後雙方都會在共同聊天室看到最新狀態。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('保留'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('取消協調'),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    await _run(() async {
      await _service.cancelRelationshipDate(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
        coordinationId: _coordinationId,
        expectedRevision: _revision,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final form = _form;
    final readyToConfirm = relationshipDateFormReady(form);
    final confirmations = widget.metadata['confirmations'] is Map
        ? Map<String, dynamic>.from(widget.metadata['confirmations'] as Map)
        : const <String, dynamic>{};
    final mineConfirmed = confirmations[widget.currentUserId] == true;
    final isInvitee =
        widget.metadata['invitee_id']?.toString() == widget.currentUserId;
    final isInvitation = _status == 'pending_partner' || _status == 'expired';
    final description = _status == 'expired'
        ? '這張約會邀請已失效，無法再接受或拒絕。'
        : widget.description;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        radius: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isInvitation
                      ? Icons.mark_email_unread_outlined
                      : Icons.calendar_month_outlined,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isInvitation ? '約會邀請' : '共同約會',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Text(
                  _statusLabel(_status),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(description, style: Theme.of(context).textTheme.bodySmall),
            if (form.isNotEmpty) ...[
              const SizedBox(height: 8),
              if ((form['activity']?.toString() ?? '').isNotEmpty)
                Text(
                  form['activity'].toString(),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: AppFontSize.medium,
                  ),
                ),
              if ((form['date']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '${form['date']}  ${form['start_time'] ?? ''}'
                  '${(form['end_time']?.toString() ?? '').isEmpty ? '' : '–${form['end_time']}'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if ((form['location']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '地點：${form['location']}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if ((form['notes']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '備註：${form['notes']}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
            if (_status == 'pending_partner') ...[
              const SizedBox(height: 10),
              if (isInvitee)
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => _respond(false),
                        child: const Text('這次先不要'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : () => _respond(true),
                        child: const Text('接受，開始協調'),
                      ),
                    ),
                  ],
                )
              else
                Text(
                  '已送出邀請，對方接受後會開啟共享表單。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
            if (_status == 'active') ...[
              const SizedBox(height: 10),
              Text(
                mineConfirmed ? '你已確認，正在等對方。'
                    : readyToConfirm ? '編輯後需要雙方重新確認。'
                    : '請先編輯日期與開始、結束時間，再確認安排。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy ? null : _edit,
                      style: FilledButton.styleFrom(
                        foregroundColor: DreamyColors.brandForeground(context),
                        backgroundColor: DreamyColors.brand(context),
                      ),
                      child: const Text('編輯安排'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy || mineConfirmed || !readyToConfirm
                          ? null : _confirm,
                      child: Text(mineConfirmed ? '已確認' : '確認安排'),
                    ),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : _cancel,
                  child: const Text('取消協調'),
                ),
              ),
            ],
            if (_status == 'completed' && widget.onOpenCalendar != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: widget.onOpenCalendar,
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: const Text('查看行事曆'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }
}

class _RelationshipDateEditorDialog extends StatefulWidget {
  final Map<String, dynamic> initial;

  const _RelationshipDateEditorDialog({required this.initial});

  @override
  State<_RelationshipDateEditorDialog> createState() =>
      _RelationshipDateEditorDialogState();
}

class _RelationshipDateEditorDialogState
    extends State<_RelationshipDateEditorDialog> {
  static final List<TimeOfDay> _standardTimes = List<TimeOfDay>.unmodifiable(
    List<TimeOfDay>.generate(
      48,
      (index) => TimeOfDay(hour: index ~/ 2, minute: (index % 2) * 30),
    ),
  );

  late final TextEditingController _activity;
  late final TextEditingController _location;
  late final TextEditingController _notes;
  final AyueV3ApiService _placesService = AyueV3ApiService();
  Timer? _locationSearchTimer;
  int _locationSearchEpoch = 0;
  bool _suppressLocationSearch = false;
  String? _placeSessionToken;
  bool _locationSearching = false;
  bool _placeSearchHadNoResults = false;
  String? _placeSearchError;
  List<Map<String, dynamic>> _locationSuggestions = const [];
  late DateTime _date;
  late TimeOfDay _start;
  late TimeOfDay _end;

  @override
  void initState() {
    super.initState();
    _activity = TextEditingController(
      text: widget.initial['activity']?.toString() ?? '',
    );
    _location = TextEditingController(
      text: widget.initial['location']?.toString() ?? '',
    );
    _notes = TextEditingController(
      text: widget.initial['notes']?.toString() ?? '',
    );
    _location.addListener(_scheduleLocationSearch);
    _date =
        DateTime.tryParse(widget.initial['date']?.toString() ?? '') ??
        DateTime.now().add(const Duration(days: 1));
    _start =
        _parseTime(widget.initial['start_time']) ??
        const TimeOfDay(hour: 19, minute: 0);
    _end =
        _parseTime(widget.initial['end_time']) ??
        const TimeOfDay(hour: 20, minute: 0);
    if (_minutes(_start) >= 23 * 60 + 30) {
      _start = const TimeOfDay(hour: 23, minute: 0);
    }
    if (_minutes(_end) <= _minutes(_start)) {
      _end = _fromMinutes((_minutes(_start) + 60).clamp(30, 1410));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(
        '編輯共同約會',
        style: TextStyle(fontSize: AppFontSize.medium, fontWeight: FontWeight.bold),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const Icon(Icons.calendar_today_outlined, size: 18),
                title: const Text('日期 *', style: TextStyle(fontSize: AppFontSize.small)),
                subtitle: Text(
                  _dateOnly(_date),
                  style: const TextStyle(
                    fontSize: AppFontSize.medium,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: _pickDate,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _timeDropdown('開始時間 *', _start, (value) {
                    _start = value;
                    if (_minutes(_end) <= _minutes(_start)) {
                      _end = _fromMinutes(
                        (_minutes(_start) + 60).clamp(30, 1410),
                      );
                    }
                  }, maximum: 23 * 60),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _timeDropdown(
                    '結束時間 *',
                    _end,
                    (value) => _end = value,
                    minimum: _minutes(_start) + 1,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _activityField(),
            const SizedBox(height: 10),
            _locationField(),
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
          onPressed: () => Navigator.pop(context, <String, dynamic>{
            ...widget.initial,
            'date': _dateOnly(_date),
            'start_time': _clock(_start),
            'end_time': _clock(_end),
            'activity': _activity.text.trim(),
            'location': _location.text.trim(),
            'budget': '',
            'notes': _notes.text.trim(),
          }),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            textStyle: const TextStyle(fontSize: AppFontSize.small),
          ),
          child: const Text('儲存'),
        ),
      ],
    );
  }

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final first = DateTime(today.year - 1, today.month, today.day);
    final last = DateTime(today.year + 2, today.month, today.day);
    final initial = _date.isBefore(first)
        ? first
        : _date.isAfter(last)
        ? last
        : _date;
    final picked = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDate: initial,
    );
    if (picked != null) setState(() => _date = picked);
  }

  Widget _activityField() {
    return SystemInputField(
      controller: _activity,
      label: '想做什麼',
      hint: '例如：吃飯、看電影或散步',
    );
  }

  Widget _locationField() {
    return _placeSearchField(
      controller: _location,
      label: '地點',
      hint: '輸入店名或地址，例如：台北車站',
    );
  }

  Widget _placeSearchField({
    required TextEditingController controller,
    required String label,
    required String hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SystemInputField(
                controller: controller,
                label: label,
                hint: hint,
                minLines: 2,
                maxLines: 2,
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              key: const ValueKey('date-place-search-location'),
              tooltip: '使用 Places API (New) 搜尋地點',
              visualDensity: VisualDensity.compact,
              onPressed: () => _schedulePlaceSearch(immediate: true),
              icon: const Icon(Icons.search_rounded, size: 20),
            ),
          ],
        ),
        if (_locationSearching)
          Padding(
            padding: const EdgeInsets.only(top: 5, left: 4),
            child: Text(
              '正在透過 Places API (New) 搜尋…',
              style: TextStyle(
                color: DreamyColors.textSubColor(context),
                fontSize: AppFontSize.small,
              ),
            ),
          ),
        if (_placeSearchError != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    _placeSearchError!,
                    style: const TextStyle(
                      color: Color(0xFFB14F49),
                      fontSize: AppFontSize.small,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _schedulePlaceSearch(immediate: true),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  child: const Text('重試'),
                ),
              ],
            ),
          ),
        if (_placeSearchHadNoResults)
          Padding(
            padding: const EdgeInsets.only(top: 5, left: 4),
            child: Text(
              '找不到符合的 Google 地點，你仍可直接輸入文字。',
              style: TextStyle(
                color: DreamyColors.textSubColor(context),
                fontSize: AppFontSize.small,
              ),
            ),
          ),
        if (_locationSuggestions.isNotEmpty) ...[
          const SizedBox(height: 5),
          Material(
            color: DreamyColors.surface(context),
            borderRadius: BorderRadius.circular(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 10, 3),
                  child: Text(
                    'Google Places API (New) 地點建議',
                    style: TextStyle(
                      color: DreamyColors.textSubColor(context),
                      fontSize: AppFontSize.small,
                    ),
                  ),
                ),
                ..._locationSuggestions.map(_locationSuggestionTile),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _locationSuggestionTile(Map<String, dynamic> suggestion) {
    final name = suggestion['name']?.toString().trim() ?? '';
    final description = suggestion['description']?.toString().trim() ?? '';
    final address = suggestion['address']?.toString().trim() ?? '';
    return InkWell(
      onTap: () => _selectLocationSuggestion(suggestion),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name.isEmpty ? description : name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: DreamyColors.textPrimaryColor(context),
                fontSize: AppFontSize.small,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (address.isNotEmpty || description.isNotEmpty)
              Text(
                address.isEmpty ? description : address,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: DreamyColors.textSubColor(context),
                  fontSize: AppFontSize.small,
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _scheduleLocationSearch() {
    _schedulePlaceSearch();
  }

  void _schedulePlaceSearch({bool immediate = false}) {
    _locationSearchTimer?.cancel();
    if (_suppressLocationSearch) {
      _suppressLocationSearch = false;
      return;
    }
    final query = _location.text.trim();
    final requestId = ++_locationSearchEpoch;
    if (query.length < 2) {
      _placeSessionToken = null;
      if (mounted) {
        setState(() {
          _locationSearching = false;
          _locationSuggestions = const [];
          _placeSearchHadNoResults = false;
          _placeSearchError = immediate ? '請先輸入至少 2 個字再搜尋。' : null;
        });
      }
      return;
    }
    _placeSessionToken ??= _newPlaceSessionToken();
    if (mounted) {
      setState(() {
        _locationSearching = true;
        _locationSuggestions = const [];
        _placeSearchHadNoResults = false;
        _placeSearchError = null;
      });
    }

    Future<void> search() async {
      try {
        final suggestions = await _placesService.autocompletePlaces(
          input: query,
          sessionToken: _placeSessionToken,
        );
        if (!mounted || requestId != _locationSearchEpoch) return;
        setState(() {
          _locationSearching = false;
          _locationSuggestions = suggestions.take(5).toList(growable: false);
          _placeSearchHadNoResults = suggestions.isEmpty;
          _placeSearchError = null;
        });
      } catch (error) {
        if (!mounted || requestId != _locationSearchEpoch) return;
        setState(() {
          _locationSearching = false;
          _locationSuggestions = const [];
          _placeSearchHadNoResults = false;
          _placeSearchError = _placeSearchErrorMessage(error);
        });
      }
    }

    if (immediate) {
      unawaited(search());
    } else {
      _locationSearchTimer = Timer(
        const Duration(milliseconds: 450),
        () => unawaited(search()),
      );
    }
  }

  String _placeSearchErrorMessage(Object error) {
    final message = error.toString();
    if (message.contains('google_places_rate_limited')) {
      return 'Google 地點搜尋目前達到請求上限，請稍後再試；你仍可直接輸入文字。';
    }
    if (message.contains('502') || message.contains('503')) {
      return '地點搜尋服務暫時無法連線，請稍後重試；你仍可直接輸入文字。';
    }
    return '目前無法取得地點建議，請稍後重試；你仍可直接輸入文字。';
  }

  void _selectLocationSuggestion(Map<String, dynamic> suggestion) {
    _locationSearchTimer?.cancel();
    _locationSearchEpoch += 1;
    final name = suggestion['name']?.toString().trim() ?? '';
    final description = suggestion['description']?.toString().trim() ?? '';
    final address = suggestion['address']?.toString().trim() ?? '';
    final placeId = suggestion['place_id']?.toString().trim() ?? '';
    final sessionToken = _placeSessionToken;
    setState(() {
      _locationSearching = true;
      _locationSuggestions = const [];
    });
    () async {
      Map<String, dynamic>? details;
      if (placeId.isNotEmpty && sessionToken != null) {
        try {
          details = await _placesService.getPlaceDetails(
            placeId: placeId,
            sessionToken: sessionToken,
          );
        } catch (_) {
          // Keep the prediction usable if the terminating details request fails.
        }
      }
      if (!mounted) return;
      final resolved = details ?? suggestion;
      final resolvedName = resolved['name']?.toString().trim() ?? name;
      final resolvedDescription =
          resolved['description']?.toString().trim() ?? description;
      final resolvedAddress = resolved['address']?.toString().trim() ?? address;
      final location = _placeNameAndAddress(
        name: resolvedName,
        address: resolvedAddress,
        description: resolvedDescription,
      );
      if (location.isNotEmpty) {
        _suppressLocationSearch = true;
        _setControllerText(_location, location);
      }
      _placeSessionToken = null;
      setState(() {
        _locationSearching = false;
        _locationSuggestions = const [];
        _placeSearchHadNoResults = false;
        _placeSearchError = null;
      });
    }();
  }

  String _placeNameAndAddress({
    required String name,
    required String address,
    required String description,
  }) {
    final details = address.isNotEmpty ? address : description;
    if (name.isEmpty) return details;
    if (details.isEmpty || details == name) return name;
    if (details.contains(name)) return details;
    return '$name\n$details';
  }

  void _setControllerText(TextEditingController controller, String value) {
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  String _newPlaceSessionToken() {
    final random = math.Random.secure();
    final suffix = List.generate(
      16,
      (_) => random.nextInt(36).toRadixString(36),
    ).join();
    return '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-$suffix';
  }

  Widget _timeDropdown(
    String label,
    TimeOfDay value,
    ValueChanged<TimeOfDay> save, {
    int minimum = 0,
    int maximum = 23 * 60 + 30,
  }) {
    final values =
        <int>{..._standardTimes.map(_minutes), _minutes(value)}
            .where((minutes) => minutes >= minimum && minutes <= maximum)
            .toList()
          ..sort();
    // The two time fields share a narrow dialog row on phones. An inline
    // label can consume the entire value width even though state did update.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        OtterDropdownField<int>(
          value: _minutes(value),
          isExpanded: true,
          hintText: '選擇時間',
          items: values
              .map(
                (minutes) => DropdownMenuItem<int>(
                  value: minutes,
                  child: Text(_clock(_fromMinutes(minutes))),
                ),
              )
              .toList(),
          onChanged: (minutes) {
            if (minutes == null) return;
            setState(() => save(_fromMinutes(minutes)));
          },
        ),
      ],
    );
  }

  @override
  void dispose() {
    _location.removeListener(_scheduleLocationSearch);
    _locationSearchTimer?.cancel();
    _placeSessionToken = null;
    _activity.dispose();
    _location.dispose();
    _notes.dispose();
    _placesService.dispose();
    super.dispose();
  }
}

bool relationshipDateFormReady(Map<String, dynamic> form) {
  final date = DateTime.tryParse('${form['date'] ?? ''}');
  if (date == null) return false;
  if (form['all_day'] == true) return true;
  final start = _parseTime(form['start_time']);
  final end = _parseTime(form['end_time']);
  if (start == null || end == null) return false;
  final endDate = DateTime.tryParse('${form['end_date'] ?? form['date']}');
  if (endDate == null) return false;
  return DateTime(endDate.year, endDate.month, endDate.day, end.hour, end.minute)
      .isAfter(DateTime(date.year, date.month, date.day, start.hour, start.minute));
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

String _statusLabel(String value) =>
    const <String, String>{
      'pending_partner': '等待回覆',
      'active': '協調中',
      'completed': '已成立',
      'declined': '未開始',
      'cancelled': '已取消',
      'expired': '已失效',
    }[value] ??
    value;

TimeOfDay? _parseTime(dynamic value) {
  final parts = value?.toString().split(':') ?? const <String>[];
  if (parts.length < 2) return null;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null || hour < 0 || minute < 0 || hour > 23 || minute > 59) return null;
  return TimeOfDay(hour: hour, minute: minute);
}

int _minutes(TimeOfDay value) => value.hour * 60 + value.minute;

TimeOfDay _fromMinutes(int minutes) =>
    TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);

String _dateOnly(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

String _clock(TimeOfDay value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
