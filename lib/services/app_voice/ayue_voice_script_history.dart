import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kAyueVoiceScriptLocalEntryKey = '_local_script_entry';
const String kAyueVoiceScriptCardKey = 'script_card';
const String kAyueVoiceScriptReasonKey = 'script_reason';

/// 一段假配對演出（使用者訊息＋阿月回覆＋假人卡片）的還原資料。
class AyueVoiceScriptHistoryRecord {
  final String id;
  final String userText;
  final String ayueText;
  final String cardReason;
  final double timestamp;

  const AyueVoiceScriptHistoryRecord({
    required this.id,
    required this.userText,
    required this.ayueText,
    required this.cardReason,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'user_text': userText,
    'ayue_text': ayueText,
    'card_reason': cardReason,
    'timestamp': timestamp,
  };

  static AyueVoiceScriptHistoryRecord fromJson(Map<String, dynamic> json) {
    return AyueVoiceScriptHistoryRecord(
      id: json['id']?.toString() ?? '',
      userText: json['user_text']?.toString() ?? '',
      ayueText: json['ayue_text']?.toString() ?? '',
      cardReason: json['card_reason']?.toString() ?? '',
      timestamp:
          (json['timestamp'] as num?)?.toDouble() ?? DateTime.now()
                                            .millisecondsSinceEpoch /
                                        1000,
    );
  }
}

/// 「阿月語音腳本」假配對訊息的本機留存；不寫入伺服器聊天歷史。
class AyueVoiceScriptHistory extends ChangeNotifier {
  static const String _storageKey = 'ayue_voice_script_history_v1';
  static const int maxRecordsPerRoom = 20;
  static const int maxRooms = 12;

  static AyueVoiceScriptHistory instance = AyueVoiceScriptHistory();

  final Map<String, List<AyueVoiceScriptHistoryRecord>> _records =
      <String, List<AyueVoiceScriptHistoryRecord>>{};
  Future<void>? _loading;

  AyueVoiceScriptHistory();

  static String roomKey({
    required String userId,
    required String roomId,
  }) => '$userId|$roomId';

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final raw = preferences.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      decoded.forEach((key, value) {
        if (value is List) {
          _records[key] = <AyueVoiceScriptHistoryRecord>[
            for (final item in value)
              if (item is Map<String, dynamic>)
                AyueVoiceScriptHistoryRecord.fromJson(item),
          ];
        }
      });
    } catch (_) {
      // 讓本機記錄讀取失敗不影響正常聊天。
    }
  }

  Future<void> persist() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_storageKey, jsonEncode(_records));
    } catch (_) {}
  }

  List<AyueVoiceScriptHistoryRecord> recordsFor(String roomKeyValue) =>
      List<AyueVoiceScriptHistoryRecord>.unmodifiable(
        _records[roomKeyValue] ?? const <AyueVoiceScriptHistoryRecord>[],
      );

  Future<void> append(
    AyueVoiceScriptHistoryRecord record, {
    required String roomKeyValue,
  }) async {
    await load();
    final list = _records.putIfAbsent(
      roomKeyValue,
      () => <AyueVoiceScriptHistoryRecord>[],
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
}