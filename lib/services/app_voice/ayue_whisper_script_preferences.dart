import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 單一悄悄話聊天室的本機腳本狀態。
class AyueWhisperScriptRoomState {
  final bool enabled;
  final List<String> lines;
  final int progress;

  const AyueWhisperScriptRoomState({
    this.enabled = false,
    this.lines = const <String>[],
    this.progress = 0,
  });

  bool get hasScript => enabled && lines.isNotEmpty;

  bool get isFinished => lines.isNotEmpty && progress >= lines.length;

  String? get nextLine =>
      progress >= 0 && progress < lines.length ? lines[progress] : null;

  AyueWhisperScriptRoomState copyWith({
    bool? enabled,
    List<String>? lines,
    int? progress,
  }) {
    return AyueWhisperScriptRoomState(
      enabled: enabled ?? this.enabled,
      lines: lines ?? this.lines,
      progress: progress ?? this.progress,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'enabled': enabled,
    'lines': lines,
    'progress': progress,
  };

  static AyueWhisperScriptRoomState fromJson(
    Map<String, dynamic> json, {
    required int maxLines,
    required int maxLineCharacters,
  }) {
    final rawLines = json['lines'];
    final lines = (rawLines is List ? rawLines : const <dynamic>[])
        .whereType<String>()
        .map((line) => _clampText(line, maxLineCharacters))
        .where((line) => line.isNotEmpty)
        .take(maxLines)
        .toList(growable: false);
    final rawProgress = (json['progress'] as num?)?.toInt() ?? 0;
    final progress = rawProgress.clamp(0, lines.length);
    final enabled = json['enabled'] == true && lines.isNotEmpty;
    return AyueWhisperScriptRoomState(
      enabled: enabled,
      lines: lines,
      progress: progress,
    );
  }

  static String _clampText(String value, int max) {
    final cleaned = value.trim();
    if (max <= 0 || cleaned.length <= max) return cleaned;
    return cleaned.substring(0, max);
  }
}

/// 本機儲存的「悄悄話腳本」設定（demo 用，不會同步到伺服器）。
class AyueWhisperScriptPreferences extends ChangeNotifier {
  static const String _storageKey = 'ayue_whisper_script_v1';
  static const int maxLines = 30;
  static const int maxLineCharacters = 1000;

  static AyueWhisperScriptPreferences instance = AyueWhisperScriptPreferences();

  final Map<String, AyueWhisperScriptRoomState> _rooms =
      <String, AyueWhisperScriptRoomState>{};
  Future<void>? _loading;

  static String roomKey({
    required String userId,
    required String otherUserId,
  }) => '$userId|$otherUserId';

  AyueWhisperScriptRoomState stateFor(String roomKeyValue) =>
      _rooms[roomKeyValue] ?? const AyueWhisperScriptRoomState();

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
        if (key.isEmpty || value is! Map) continue;
        _rooms[key] = AyueWhisperScriptRoomState.fromJson(
          Map<String, dynamic>.from(value),
          maxLines: maxLines,
          maxLineCharacters: maxLineCharacters,
        );
      }
    } catch (_) {
      // 本機設定讀取失敗時保持預設關閉，不影響正常聊天。
    } finally {
      notifyListeners();
    }
  }

  Future<void> setEnabled(String roomKeyValue, bool value) async {
    await load();
    final current = stateFor(roomKeyValue);
    final nextEnabled = value && current.lines.isNotEmpty;
    if (current.enabled == nextEnabled) return;
    _rooms[roomKeyValue] = current.copyWith(enabled: nextEnabled);
    await _persist();
    notifyListeners();
  }

  Future<void> setLines(String roomKeyValue, List<String> value) async {
    await load();
    final current = stateFor(roomKeyValue);
    final lines = _normalizeLines(value);
    final nextProgress = current.progress.clamp(0, lines.length);
    final nextEnabled = current.enabled && lines.isNotEmpty;
    _rooms[roomKeyValue] = AyueWhisperScriptRoomState(
      enabled: nextEnabled,
      lines: lines,
      progress: nextProgress,
    );
    await _persist();
    notifyListeners();
  }

  Future<void> advanceProgress(String roomKeyValue) async {
    await load();
    final current = stateFor(roomKeyValue);
    if (current.progress >= current.lines.length) return;
    _rooms[roomKeyValue] = current.copyWith(progress: current.progress + 1);
    await _persist();
    notifyListeners();
  }

  Future<void> resetProgress(String roomKeyValue) async {
    await load();
    final current = stateFor(roomKeyValue);
    if (current.progress == 0) return;
    _rooms[roomKeyValue] = current.copyWith(progress: 0);
    await _persist();
    notifyListeners();
  }

  List<String> _normalizeLines(List<String> value) {
    return value
        .map((line) {
          final cleaned = line.trim();
          if (cleaned.length <= maxLineCharacters) return cleaned;
          return cleaned.substring(0, maxLineCharacters);
        })
        .where((line) => line.isNotEmpty)
        .take(maxLines)
        .toList(growable: false);
  }

  Future<void> _persist() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final payload = <String, dynamic>{
        'version': 1,
        'rooms': <String, dynamic>{
          for (final entry in _rooms.entries) entry.key: entry.value.toJson(),
        },
      };
      await preferences.setString(_storageKey, jsonEncode(payload));
    } catch (_) {}
  }
}
