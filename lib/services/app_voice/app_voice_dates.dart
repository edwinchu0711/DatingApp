import 'package:flutter/foundation.dart';

import '../ayue_v3_api_service.dart';
import 'app_voice_models.dart';

/// Keeps server-owned identity and revision out of model arguments.
class AppVoiceDates {
  AppVoiceDates(this.api, {required this.now});
  final AyueV3ApiService api;
  final DateTime Function() now;
  final Map<String, _DateSnapshot> _read = {};
  int _generation = 0;

  void clear() {
    _generation++;
    _read.clear();
  }

  Future<AppVoiceActionResult> list(String userId) async {
    final generation = _generation;
    final pending = await api.getPendingDates(userId: userId);
    if (generation != _generation) {
      return const AppVoiceActionResult.failure('語音工作階段已結束。');
    }
    _read.clear();
    for (final item in pending) {
      _read[item.otherId] =
          _DateSnapshot(userId, item.otherId, item.otherName, {
            'coordination_id': item.coordinationId,
            'status': item.status,
            'revision': item.revision,
            'invitee_id': item.inviteeId,
            'form': item.form,
            'confirmations': item.confirmations,
          }, now());
    }
    if (pending.isEmpty) {
      return const AppVoiceActionResult.success(
        '目前沒有等你回覆的約會邀請或共同約會表單。這不包含已成立、已拒絕或等對方回覆的約會；可以指定對象查看。',
      );
    }
    return AppVoiceActionResult.success(
      '有 ${pending.where((e) => e.needsInviteResponse).length} 則約會邀請、${pending.where((e) => e.needsConfirmation).length} 則共同安排等你確認。${_read.values.map(_describe).join('；')}',
    );
  }

  Future<AppVoiceActionResult> read(
    String userId,
    String otherId,
    String name,
  ) async {
    final generation = _generation;
    final state = await api.getRelationshipDateState(
      userId: userId,
      otherId: otherId,
    );
    if (generation != _generation) {
      return const AppVoiceActionResult.failure('語音工作階段已結束。');
    }
    _read.remove(otherId);
    if (state == null) return AppVoiceActionResult.success('目前與$name沒有共同約會安排。');
    final snapshot = _DateSnapshot(userId, otherId, name, state, now());
    _read[otherId] = snapshot;
    return AppVoiceActionResult.success(_describe(snapshot));
  }

  String _describe(_DateSnapshot item) {
    final state = item.state;
    final status = switch (state['status']) {
      'pending_partner' =>
        state['invitee_id'] == item.userId ? '約會邀請待你接受或拒絕' : '已送出的約會邀請，等待對方回覆',
      'active' =>
        (state['confirmations'] as Map?)?[item.userId] == true
            ? '你已確認安排，等待對方'
            : '共同安排協調中，待你確認',
      'completed' => '雙方已確認，約會已成立',
      'declined' => '歷史約會邀請，已拒絕',
      'cancelled' => '歷史約會，已取消',
      'expired' => '歷史約會邀請，已過期',
      _ => '狀態尚未確認',
    };
    final form = Map<String, dynamic>.from(state['form'] as Map? ?? {});
    final details =
        ['date', 'start_time', 'end_time', 'activity', 'location', 'notes']
            .map((key) => '${form[key] ?? ''}'.trim())
            .where((value) => value.isNotEmpty)
            .join('，');
    return '${item.name}：$status${details.isEmpty ? '，時間與行程尚未填寫' : '，$details'}';
  }

  Future<AppVoiceActionResult> mutate(
    String userId,
    String otherId,
    String intent,
    Map<String, dynamic> args,
  ) async {
    // A spoken confirmation authorizes the previously read form, never a newer one.
    final generation = _generation;
    final snapshot = _read.remove(otherId);
    if (snapshot == null ||
        snapshot.userId != userId ||
        now().difference(snapshot.at) > const Duration(minutes: 2)) {
      return const AppVoiceActionResult.failure('請先讀取這位對象的共同約會，確認目前安排後再操作。');
    }
    final current = await api.getRelationshipDateState(
      userId: userId,
      otherId: otherId,
    );
    if (generation != _generation) {
      return const AppVoiceActionResult.failure('語音工作階段已結束，沒有修改約會。');
    }
    if (current == null ||
        current['coordination_id'] != snapshot.state['coordination_id'] ||
        current['revision'] != snapshot.state['revision'] ||
        current['status'] != snapshot.state['status'] ||
        !mapEquals(current['form'] as Map?, snapshot.state['form'] as Map?)) {
      return const AppVoiceActionResult.failure('共同約會已被更新，舊確認失效。請重新讀取並確認。');
    }
    final id = current['coordination_id'].toString();
    final revision = (current['revision'] as num).toInt();
    Map<String, dynamic> result;
    if (intent == 'date.respond') {
      if (current['status'] != 'pending_partner' ||
          current['invitee_id'] != userId) {
        return const AppVoiceActionResult.failure('這不是目前等待你回覆的約會邀請。');
      }
      result = await api.respondToRelationshipDateInvite(
        userId: userId,
        otherId: otherId,
        coordinationId: id,
        accepted: args['accepted'] == true,
      );
    } else if (intent == 'date.confirm') {
      if (current['status'] != 'active') {
        return const AppVoiceActionResult.failure('目前沒有可確認的共同約會表單。');
      }
      result = await api.confirmRelationshipDate(
        userId: userId,
        otherId: otherId,
        coordinationId: id,
        revision: revision,
      );
    } else if (intent == 'date.update') {
      final changes = Map<String, dynamic>.from(args['changes'] as Map? ?? {});
      const allowed = {
        'date',
        'start_time',
        'end_time',
        'activity',
        'location',
        'notes',
        'budget',
      };
      if (changes.isEmpty ||
          changes.keys.any((key) => !allowed.contains(key))) {
        return const AppVoiceActionResult.failure('共同約會修改欄位不正確。');
      }
      final form = {
        ...Map<String, dynamic>.from(current['form'] as Map? ?? {}),
        ...changes,
      };
      final start = DateTime.tryParse(
        '${form['date']}T${form['start_time']}:00',
      );
      final end = DateTime.tryParse('${form['date']}T${form['end_time']}:00');
      if (start == null || end == null || !end.isAfter(start)) {
        return const AppVoiceActionResult.failure('請補齊約會日期、開始與結束時間，結束必須晚於開始。');
      }
      if (current['status'] == 'completed') {
        final events = await api.getCalendarEvents(
          userId: userId,
          from: now().subtract(const Duration(days: 366)),
          to: now().add(const Duration(days: 732)),
        );
        final matches = events
            .where((e) => e.eventId == current['calendar_event_id'])
            .toList();
        if (generation != _generation) {
          return const AppVoiceActionResult.failure('語音工作階段已結束，沒有修改約會。');
        }
        if (matches.length != 1) {
          return const AppVoiceActionResult.failure('無法取得這筆共同約會的行事曆紀錄，尚未修改。');
        }
        final e = matches.single;
        await api.rescheduleCalendarEvent(
          userId: userId,
          event: AyueCalendarEvent(
            eventId: e.eventId,
            sourceType: e.sourceType,
            status: e.status,
            title: e.title,
            startAt: e.startAt,
            endAt: e.endAt,
            timezone: e.timezone,
            location: e.location,
            notes: e.notes,
            revision: e.revision,
            activity: '${form['activity'] ?? ''}',
            budget: '${form['budget'] ?? ''}',
          ),
          date: '${form['date']}',
          startTime: '${form['start_time']}',
          endTime: '${form['end_time']}',
          location: '${form['location'] ?? ''}',
          notes: '${form['notes'] ?? ''}',
        );
        return AppVoiceActionResult.success(
          '已向${snapshot.name}提出共同約會改期與行程變更，需要雙方重新確認；原約會尚未被新安排取代。',
        );
      }
      if (current['status'] != 'active') {
        return const AppVoiceActionResult.failure('對方接受約會邀請後，才能填寫共同安排。');
      }
      result = await api.updateRelationshipDate(
        userId: userId,
        otherId: otherId,
        coordinationId: id,
        revision: revision,
        form: form,
      );
    } else {
      return const AppVoiceActionResult.failure('不支援這個共同約會操作。');
    }
    final updated = result['coordination'];
    if (updated is! Map) {
      return const AppVoiceActionResult.failure('尚未收到共同約會狀態，請重新讀取確認結果。');
    }
    final next = _DateSnapshot(
      userId,
      otherId,
      snapshot.name,
      Map<String, dynamic>.from(updated),
      now(),
    );
    _read[otherId] = next;
    return AppVoiceActionResult.success(
      '已完成本次操作。${_describe(next)}${intent == 'date.update' ? '；修改後需要雙方重新確認。' : ''}',
    );
  }
}

class _DateSnapshot {
  const _DateSnapshot(
    this.userId,
    this.otherId,
    this.name,
    this.state,
    this.at,
  );
  final String userId, otherId, name;
  final Map<String, dynamic> state;
  final DateTime at;
}
