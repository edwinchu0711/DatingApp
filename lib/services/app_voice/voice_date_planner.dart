import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_voice_models.dart';

typedef VoicePlanRead =
    Future<AppVoiceActionResult> Function(Map<String, dynamic>);

/// Uses returned place records and calendar intervals, never model-invented venues.
class VoiceDatePlanner {
  VoiceDatePlanner({
    required this.calendar,
    required this.places,
    required this.memories,
    required this.isCurrent,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final VoicePlanRead calendar;
  final VoicePlanRead places;
  final Future<List<Map<String, String>>> Function() memories;
  final bool Function() isCurrent;
  final DateTime Function() now;
  static final Map<String, int> _generations = {};
  static String _key(String owner) => 'voice_date_plan_v1_$owner';

  static Future<void> clear(String owner) async {
    _generations[owner] = (_generations[owner] ?? 0) + 1;
    await (await SharedPreferences.getInstance()).remove(_key(owner));
  }

  Future<AppVoiceActionResult> run(
    String owner,
    Map<String, dynamic> request, {
    required bool memoryAllowed,
  }) async {
    final generation = (_generations[owner] ?? 0) + 1;
    _generations[owner] = generation;
    bool current() => isCurrent() && _generations[owner] == generation;
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> saved = {};
    try {
      final raw = jsonDecode(prefs.getString(_key(owner)) ?? '{}');
      if (raw is Map) saved = Map<String, dynamic>.from(raw);
    } catch (_) {}
    final age =
        now().millisecondsSinceEpoch -
        ((saved['saved_at'] as num?)?.toInt() ?? 0);
    if (age < 0 ||
        age > const Duration(minutes: 30).inMilliseconds ||
        request['reset'] == true) {
      saved = {};
    }
    if (request['operation'] == 'select') {
      final choices = (saved['options'] as List? ?? []).whereType<Map>();
      if (!memoryAllowed &&
          choices.any(
            (choice) =>
                choice['preferences'] is List &&
                (choice['preferences'] as List).isNotEmpty,
          )) {
        await clear(owner);
        return const AppVoiceActionResult.failure(
          '偏好權限已更新，請重新規劃；可以不採用長期偏好。',
          errorCode: 'permission_denied',
        );
      }
      final selected = choices
          .where((p) => p['plan_ref'] == request['plan_ref'])
          .toList();
      if (!current()) {
        return const AppVoiceActionResult.failure(
          '規劃條件、帳號或權限已更新，這次結果不再使用。',
          errorCode: 'stale_target',
        );
      }
      if (selected.length != 1) {
        return const AppVoiceActionResult.failure(
          '方案已過期或不在目前清單，請重新規劃。',
          errorCode: 'stale_target',
        );
      }
      final plan = Map<String, dynamic>.from(selected.single);
      return AppVoiceActionResult.success(
        '已選擇${plan['title']}，尚未傳送或加入行事曆。要先準備邀請，還是行程草稿？',
        data: {
          'date_plan': {'selected': plan},
        },
      );
    }
    final constraints = <String, dynamic>{
      if (saved['constraints'] is Map)
        ...Map<String, dynamic>.from(saved['constraints']),
      for (final key in [
        'city',
        'contact_name',
        'date',
        'start_time',
        'duration_minutes',
        'budget',
        'ignore_budget',
        'ignore_preferences',
        'use_preferences',
        'requirements',
      ])
        if (request.containsKey(key)) key: request[key],
    };
    Future<void> persist(List<Map<String, dynamic>> options) async {
      if (current()) {
        await prefs.setString(
          _key(owner),
          jsonEncode({
            'constraints': constraints,
            'options': options,
            'saved_at': now().millisecondsSinceEpoch,
          }),
        );
      }
    }

    for (final entry in const {
      'city': '想在哪個城市或區域安排？',
      'date': '想安排在哪一天？',
      'start_time': '大約幾點開始？',
    }.entries) {
      if ('${constraints[entry.key] ?? ''}'.isEmpty) {
        await persist([]);
        return AppVoiceActionResult(
          false,
          entry.value,
          status: 'needs_input',
          data: {
            'date_plan': {'constraints': constraints},
          },
        );
      }
    }
    final day = DateTime.tryParse('${constraints['date']}');
    final clock = RegExp(
      r'^(\d{2}):(\d{2})$',
    ).firstMatch('${constraints['start_time']}');
    if (day == null ||
        clock == null ||
        int.parse(clock[1]!) > 23 ||
        int.parse(clock[2]!) > 59) {
      return const AppVoiceActionResult.failure(
        '請提供有效的日期與時間。',
        errorCode: 'validation_failed',
      );
    }
    final start = DateTime(
      day.year,
      day.month,
      day.day,
      int.parse(clock[1]!),
      int.parse(clock[2]!),
    );
    if (start.isBefore(now())) {
      return const AppVoiceActionResult.failure(
        '這個時間已經過了，想改到什麼時候？',
        errorCode: 'validation_failed',
      );
    }
    final duration = ((constraints['duration_minutes'] as num?)?.toInt() ?? 90)
        .clamp(30, 480);
    final end = start.add(Duration(minutes: duration));
    if (end.day != start.day) {
      return const AppVoiceActionResult.failure(
        '這次先安排當天結束的行程，請縮短時間或提早開始。',
        errorCode: 'validation_failed',
      );
    }
    await persist([]); // Old selections cannot survive changed constraints.
    final reads = await Future.wait([
      calendar(constraints),
      memoryAllowed &&
              constraints['ignore_preferences'] != true &&
              constraints['use_preferences'] != false
          ? memories()
                .then<Object>((value) => value)
                .catchError((_) => <Map<String, String>>[])
          : Future<Object>.value(<Map<String, String>>[]),
    ]);
    if (!current()) {
      return const AppVoiceActionResult.failure(
        '規劃條件、帳號或權限已更新，這次結果不再使用。',
        errorCode: 'stale_target',
      );
    }
    final calendarResult = reads[0] as AppVoiceActionResult;
    if (const {
      'agent_quota_exhausted',
      'agent_quota_unavailable',
    }.contains(calendarResult.errorCode)) {
      return calendarResult;
    }
    final remembered = (reads[1] as List)
        .whereType<Map>()
        .map(
          (m) => <String, String>{
            'label': '${m['label'] ?? ''}',
            'stance': '${m['stance'] ?? 'like'}',
          },
        )
        .where(
          (m) =>
              m['label']!.isNotEmpty &&
              (constraints['ignore_budget'] != true ||
                  !RegExp(
                    r'預算|预算|元|budget',
                    caseSensitive: false,
                  ).hasMatch(m['label']!)),
        )
        .take(8)
        .toList();
    final budget = constraints['ignore_budget'] == true
        ? null
        : constraints['budget'];
    final placeResult = await places({
      ...constraints,
      'preferences': remembered,
      'budget': budget,
    });
    if (!current()) {
      return const AppVoiceActionResult.failure(
        '規劃條件、帳號或權限已更新，這次結果不再使用。',
        errorCode: 'stale_target',
      );
    }
    if (!placeResult.success) return placeResult;
    final venues = (placeResult.data['recommendations'] as List? ?? [])
        .whereType<Map>()
        .where((p) => '${p['name'] ?? ''}'.trim().isNotEmpty);
    final events = (calendarResult.data['events'] as List? ?? [])
        .whereType<Map>();
    var conflict = false;
    for (final event in events) {
      final from = DateTime.tryParse(
        '${event['date']}T${event['start_time']}:00',
      );
      final to = DateTime.tryParse(
        '${event['end_date'] ?? event['date']}T${event['end_time']}:00',
      );
      if (from != null &&
          to != null &&
          from.isBefore(end) &&
          to.isAfter(start)) {
        conflict = true;
      }
    }
    final availability = conflict
        ? '這個時段與已讀取的行程重疊，請調整時間'
        : calendarResult.success && calendarResult.data['complete'] == true
        ? '已授權的行事曆中沒有時段衝突；對方是否有空仍需確認'
        : '行事曆資料不完整，尚無法確認是否有空';
    String time(DateTime value) =>
        '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
    final seen = <String>{};
    final options = <Map<String, dynamic>>[];
    for (final venue in venues) {
      final name = '${venue['name']}'.trim();
      final address = '${venue['address_summary'] ?? ''}'.trim();
      final minimum = double.tryParse('${venue['price_min_twd'] ?? ''}');
      if (budget is num && minimum != null && minimum > budget) continue;
      if (!seen.add('$name|$address')) continue;
      final reference =
          'plan-${List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
      final note =
          '${budget == null ? '' : '每人預算 $budget 元；'}先以 $duration 分鐘安排。價格、營業與交通時間待確認。';
      options.add({
        'plan_ref': reference,
        'title': name,
        'address': address,
        'date': constraints['date'],
        'start_time': time(start),
        'end_time': time(end),
        'cost':
            venue['price_summary'] ??
            (budget == null ? '尚未取得可驗證價格' : '目標每人 $budget 元；實際價格待確認'),
        'transport': venue['walking_summary'] ?? '交通方式與時間待確認',
        'opening_hours': venue['hours_summary'] ?? '當日營業時間待確認',
        if (venue['map_url'] != null) 'map_url': venue['map_url'],
        'availability': availability,
        'reason':
            '來自本次 ${constraints['city']} 地點搜尋。${remembered.isEmpty ? '' : '搜尋採用下列長期偏好，場地是否符合仍待確認。'}',
        'source': venue['provider'] == 'google'
            ? 'Google 地點搜尋'
            : venue['provider'] == 'openstreetmap'
            ? 'OpenStreetMap 地點搜尋'
            : 'App 地點搜尋',
        'checked_at': now().toUtc().toIso8601String(),
        'preferences': remembered,
        'calendar_draft': {
          'title': name,
          'date': constraints['date'],
          'start_time': time(start),
          'end_time': time(end),
          'location': address.isEmpty ? name : address,
          'notes': note,
        },
        'message_draft': {
          'contact_name': constraints['contact_name'] ?? '',
          'message': '${constraints['date']} ${time(start)} 要不要一起去$name？',
        },
      });
      if (options.length == 3) break;
    }
    if (options.isEmpty) {
      return const AppVoiceActionResult.failure(
        '這次沒有取得可核對的地點資料，請換個區域或條件再找。',
        errorCode: 'not_found',
      );
    }
    await persist(options);
    return AppVoiceActionResult.success(
      '已整理 ${options.length} 個方案：${options.map((p) => p['title']).join('、')}。$availability。價格與交通資訊還需確認，想看哪一個？',
      data: {
        'date_plan': {
          'options': options,
          'constraints': constraints,
          'preferences': remembered,
        },
      },
    );
  }
}
