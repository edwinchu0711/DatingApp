import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AyueVoiceScriptLineAction {
  none,
  matchmaker,
}

const String defaultAyueVoiceScriptFakeReason =
    '一個今天也想打球的人，他平常比較外向、很會帶氣氛，'
    '而且他剛好提到打完球想吃牛排';
const String defaultAyueVoiceScriptAyueReply = '我幫你找到一位很合拍的對象，推薦給你。';
const String defaultAyueVoiceScriptMatchQuery = '幫我找今天也想打球的人，想約一起打球';

class AyueVoiceScriptLine {
  final String text;
  final AyueVoiceScriptLineAction action;
  final String matchQuery;
  final String afterMatchLine;

  const AyueVoiceScriptLine({
    required this.text,
    this.action = AyueVoiceScriptLineAction.none,
    this.matchQuery = '',
    this.afterMatchLine = '',
  });

  AyueVoiceScriptLine copyWith({
    String? text,
    AyueVoiceScriptLineAction? action,
    String? matchQuery,
    String? afterMatchLine,
  }) => AyueVoiceScriptLine(
    text: text ?? this.text,
    action: action ?? this.action,
    matchQuery: matchQuery ?? this.matchQuery,
    afterMatchLine: afterMatchLine ?? this.afterMatchLine,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'text': text,
    'action': action.name,
    'match_query': matchQuery,
    'after_match_line': afterMatchLine,
  };

  static AyueVoiceScriptLine fromJson(Map<String, dynamic> json) {
    final action = AyueVoiceScriptLineAction.values.firstWhere(
      (value) => value.name == json['action']?.toString(),
      orElse: () => AyueVoiceScriptLineAction.none,
    );
    return AyueVoiceScriptLine(
      text: json['text']?.toString() ?? '',
      action: action,
      matchQuery: json['match_query']?.toString() ?? '',
      afterMatchLine: json['after_match_line']?.toString() ?? '',
    );
  }
}

/// 本機儲存的「阿月語音腳本」設定（demo 用，不會同步到伺服器）。
class AyueVoiceScriptPreferences extends ChangeNotifier {
  static const String _storageKey = 'ayue_voice_script_v1';
  static const int maxLines = 10;
  static const int maxLineCharacters = 300;
  static const int maxTextCharacters = 600;

  static AyueVoiceScriptPreferences instance = AyueVoiceScriptPreferences();

  bool _enabled = false;
  final List<AyueVoiceScriptLine> _lines = <AyueVoiceScriptLine>[];
  String _fakeReason = defaultAyueVoiceScriptFakeReason;
  String _ayueReply = defaultAyueVoiceScriptAyueReply;
  Future<void>? _loading;

  bool get enabled => _enabled;
  bool get hasScript => _enabled && _lines.isNotEmpty;
  List<AyueVoiceScriptLine> get lines =>
      List<AyueVoiceScriptLine>.unmodifiable(_lines);
  String get fakeReason => _fakeReason;
  String get ayueReply => _ayueReply;

  List<String> spokenLineTexts() => <String>[
    for (final line in _lines) line.text,
  ];

  AyueVoiceScriptLine? lineAt(int index) {
    if (index < 0 || index >= _lines.length) return null;
    return _lines[index];
  }

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final raw = preferences.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      _enabled = decoded['enabled'] == true;
      final storedLines = decoded['lines'];
      _lines
        ..clear()
        ..addAll(
          (storedLines is List
                  ? storedLines
                  : const <dynamic>[])
              .whereType<Map<String, dynamic>>()
              .map(AyueVoiceScriptLine.fromJson)
              .take(maxLines),
        );
      final reason = decoded['fake_reason']?.toString() ?? '';
      if (reason.trim().isNotEmpty) {
        _fakeReason = _clampedText(reason, maxTextCharacters);
      }
      final reply = decoded['ayue_reply']?.toString() ?? '';
      if (reply.trim().isNotEmpty) {
        _ayueReply = _clampedText(reply, maxTextCharacters);
      }
    } catch (_) {
      // 本機設定暫時讀不到時，保留安全預設值。
    } finally {
      notifyListeners();
    }
  }

  Future<void> setEnabled(bool value) async {
    await load();
    if (_enabled == value) return;
    _enabled = value;
    await _persist();
    notifyListeners();
  }

  Future<void> setLines(List<AyueVoiceScriptLine> value) async {
    await load();
    _lines
      ..clear()
      ..addAll(
        value
            .map((line) => _normalizeLine(line))
            .where((line) => line.text.trim().isNotEmpty)
            .take(maxLines),
      );
    await _persist();
    notifyListeners();
  }

  Future<void> setFakeReason(String value) async {
    await load();
    final cleaned = _clampedText(value, maxTextCharacters);
    if (_fakeReason == cleaned) return;
    _fakeReason = cleaned;
    await _persist();
    notifyListeners();
  }

  Future<void> setAyueReply(String value) async {
    await load();
    final cleaned = _clampedText(value, maxTextCharacters);
    if (_ayueReply == cleaned) return;
    _ayueReply = cleaned;
    await _persist();
    notifyListeners();
  }

  AyueVoiceScriptLine _normalizeLine(AyueVoiceScriptLine line) {
    return line.copyWith(
      text: _clampedText(line.text, maxLineCharacters),
      matchQuery: _clampedText(line.matchQuery, maxTextCharacters),
    );
  }

  static String _clampedText(String value, int max) {
    final cleaned = value.trim();
    if (max <= 0 || cleaned.length <= max) return cleaned;
    return cleaned.substring(0, max);
  }

  Future<void> _persist() async {
    final preferences = await SharedPreferences.getInstance();
    final payload = <String, dynamic>{
      'enabled': _enabled,
      'lines': <Map<String, dynamic>>[
        for (final line in _lines) line.toJson(),
      ],
      'fake_reason': _fakeReason,
      'ayue_reply': _ayueReply,
    };
    try {
      await preferences.setString(_storageKey, jsonEncode(payload));
    } catch (_) {}
  }

  /// 語音 session 要用的台詞；關閉或沒有句子時回傳 null。
  Future<List<String>?> sessionLines() async {
    await load();
    if (!hasScript) return null;
    return spokenLineTexts();
  }
}