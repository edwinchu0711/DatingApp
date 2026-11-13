import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pair_script_preferences.dart';

class PairScriptHistoryRecord {
  final String id;
  final String userText;
  final String replyText;
  final PairScriptWarningLevel warningLevel;
  final String warningText;
  final int blockSeconds;
  final String blockText;
  final int stepIndex;
  final double timestamp;

  const PairScriptHistoryRecord({
    required this.id,
    required this.userText,
    required this.replyText,
    this.warningLevel = PairScriptWarningLevel.none,
    this.warningText = '',
    this.blockSeconds = 0,
    this.blockText = '',
    required this.stepIndex,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'user_text': userText,
    'reply_text': replyText,
    'warning_level': warningLevel.storageValue,
    'warning_text': warningText,
    'block_seconds': blockSeconds,
    'block_text': blockText,
    'step_index': stepIndex,
    'timestamp': timestamp,
  };

  static PairScriptHistoryRecord fromJson(Map<String, dynamic> json) {
    return PairScriptHistoryRecord(
      id: json['id']?.toString() ?? '',
      userText: json['user_text']?.toString() ?? '',
      replyText: json['reply_text']?.toString() ?? '',
      warningLevel: PairScriptWarningLevel.fromStorage(json['warning_level']),
      warningText: json['warning_text']?.toString() ?? '',
      blockSeconds: _clampBlockSeconds(json['block_seconds']),
      blockText: json['block_text']?.toString() ?? '',
      stepIndex: (json['step_index'] as num?)?.toInt() ?? 0,
      timestamp:
          (json['timestamp'] as num?)?.toDouble() ??
          DateTime.now().millisecondsSinceEpoch / 1000,
    );
  }
}

class PairScriptHistory extends ChangeNotifier {
  static const String _storageKey = 'pair_script_history_v1';
  static const int maxRecordsPerRoom = 100;
  static const int maxRooms = 20;

  static PairScriptHistory instance = PairScriptHistory();

  final Map<String, List<PairScriptHistoryRecord>> _records =
      <String, List<PairScriptHistoryRecord>>{};
  Future<void>? _loading;

  static String roomKey({
    required String userId,
    required String otherUserId,
  }) => '$userId|$otherUserId';

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final raw = preferences.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final rooms = decoded['rooms'];
      if (rooms is! Map) return;
      for (final entry in rooms.entries) {
        final key = entry.key?.toString() ?? '';
        final value = entry.value;
        if (key.isEmpty || value is! List) continue;
        final records = <PairScriptHistoryRecord>[];
        for (final item in value) {
          if (item is! Map) continue;
          final record = PairScriptHistoryRecord.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (record.id.isEmpty || record.userText.trim().isEmpty) continue;
          records.add(record);
        }
        if (records.length > maxRecordsPerRoom) {
          records.removeRange(0, records.length - maxRecordsPerRoom);
        }
        if (records.isNotEmpty) _records[key] = records;
        if (_records.length >= maxRooms) break;
      }
    } catch (_) {
    } finally {
      notifyListeners();
    }
  }

  List<PairScriptHistoryRecord> recordsFor(String roomKeyValue) =>
      List<PairScriptHistoryRecord>.unmodifiable(
        _records[roomKeyValue] ?? const <PairScriptHistoryRecord>[],
      );

  Future<void> append(
    PairScriptHistoryRecord record, {
    required String roomKeyValue,
  }) async {
    await load();
    if (_records.length >= maxRooms && !_records.containsKey(roomKeyValue)) {
      _records.remove(_records.keys.first);
    }
    final records = _records.putIfAbsent(
      roomKeyValue,
      () => <PairScriptHistoryRecord>[],
    );
    records.removeWhere((item) => item.id == record.id);
    records.add(record);
    if (records.length > maxRecordsPerRoom) {
      records.removeRange(0, records.length - maxRecordsPerRoom);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> clear({required String roomKeyValue}) async {
    await load();
    _records.remove(roomKeyValue);
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _storageKey,
      jsonEncode(<String, dynamic>{
        'rooms': <String, dynamic>{
          for (final entry in _records.entries)
            entry.key: entry.value
                .map((record) => record.toJson())
                .toList(growable: false),
        },
      }),
    );
  }
}

int _clampBlockSeconds(Object? raw) {
  final value = raw is num
      ? raw.toInt()
      : int.tryParse(raw?.toString() ?? '') ?? 0;
  return value.clamp(0, kPairScriptMaxBlockSeconds);
}
