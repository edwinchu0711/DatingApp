import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一段本機悄悄話腳本對話（使用者訊息＋阿月台詞）。
class AyueWhisperScriptHistoryRecord {
  final String id;
  final String userText;
  final String ayueText;
  final int lineIndex;
  final double timestamp;

  const AyueWhisperScriptHistoryRecord({
    required this.id,
    required this.userText,
    required this.ayueText,
    required this.lineIndex,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'user_text': userText,
    'ayue_text': ayueText,
    'line_index': lineIndex,
    'timestamp': timestamp,
  };

  static AyueWhisperScriptHistoryRecord fromJson(Map<String, dynamic> json) {
    return AyueWhisperScriptHistoryRecord(
      id: json['id']?.toString() ?? '',
      userText: json['user_text']?.toString() ?? '',
      ayueText: json['ayue_text']?.toString() ?? '',
      lineIndex: (json['line_index'] as num?)?.toInt() ?? 0,
      timestamp:
          (json['timestamp'] as num?)?.toDouble() ??
          DateTime.now().millisecondsSinceEpoch / 1000,
    );
  }
}

/// 「悄悄話腳本」本機對話留存；不寫入伺服器聊天歷史。
class AyueWhisperScriptHistory extends ChangeNotifier {
  static const String _storageKey = 'ayue_whisper_script_history_v1';
  static const int maxRecordsPerRoom = 100;
  static const int maxRooms = 20;

  static AyueWhisperScriptHistory instance = AyueWhisperScriptHistory();

  final Map<String, List<AyueWhisperScriptHistoryRecord>> _records =
      <String, List<AyueWhisperScriptHistoryRecord>>{};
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
        _records[key] = <AyueWhisperScriptHistoryRecord>[
          for (final item in value)
            if (item is Map)
              AyueWhisperScriptHistoryRecord.fromJson(
                Map<String, dynamic>.from(item),
              ),
        ];
      }
    } catch (_) {
      // 讓本機記錄讀取失敗不影響正常聊天。
    } finally {
      notifyListeners();
    }
  }

  List<AyueWhisperScriptHistoryRecord> recordsFor(String roomKeyValue) =>
      List<AyueWhisperScriptHistoryRecord>.unmodifiable(
        _records[roomKeyValue] ?? const <AyueWhisperScriptHistoryRecord>[],
      );

  Future<void> append(
    AyueWhisperScriptHistoryRecord record, {
    required String roomKeyValue,
  }) async {
    await load();
    final list = _records.putIfAbsent(
      roomKeyValue,
      () => <AyueWhisperScriptHistoryRecord>[],
    );
    if (list.any((item) => item.id == record.id)) return;
    list.add(record);
    while (list.length > maxRecordsPerRoom) {
      list.removeAt(0);
    }
    while (_records.length > maxRooms) {
      _records.remove(_records.keys.first);
    }
    notifyListeners();
    await persist();
  }

  Future<void> clear({String? roomKeyValue}) async {
    await load();
    if (roomKeyValue == null) {
      _records.clear();
    } else {
      _records.remove(roomKeyValue);
    }
    notifyListeners();
    await persist();
  }

  Future<void> persist() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final payload = <String, dynamic>{
        'version': 1,
        'rooms': <String, dynamic>{
          for (final entry in _records.entries)
            entry.key: <Map<String, dynamic>>[
              for (final record in entry.value) record.toJson(),
            ],
        },
      };
      await preferences.setString(_storageKey, jsonEncode(payload));
    } catch (_) {}
  }
}
