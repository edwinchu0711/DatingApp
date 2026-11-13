import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kPairScriptTargetUserId = 'dandan_senior';
const String kPairScriptWarningDefaultText = '好的對話建立在雙方都舒適的節奏上。';
const String kPairScriptRestrictedTitle = '請暫停一下';
const String kPairScriptRestrictedBody = '系統偵測到對話中可能存在讓對方不舒適的模式，建議給對方一些空間';
const String kPairScriptBlockedTitle = '訊息未送出';
const String kPairScriptBlockedBody = '這則訊息因為安全考量暫時無法送出，你的帳號功能已暫時限制';
const int kPairScriptDefaultBlockSeconds = 60;
const int kPairScriptMaxBlockSeconds = 3600;

enum PairScriptWarningLevel {
  none('none'),
  warning('warning'),
  restricted('restricted'),
  blocked('blocked');

  final String storageValue;

  const PairScriptWarningLevel(this.storageValue);

  static PairScriptWarningLevel fromStorage(Object? raw) {
    final value = raw?.toString().trim().toLowerCase() ?? '';
    return PairScriptWarningLevel.values.firstWhere(
      (level) => level.storageValue == value,
      orElse: () => PairScriptWarningLevel.none,
    );
  }

  bool get hasWarning => this != PairScriptWarningLevel.none;

  bool get hasBlockingModal =>
      this == PairScriptWarningLevel.restricted ||
      this == PairScriptWarningLevel.blocked;

  bool get allowsEmptyReply =>
      this == PairScriptWarningLevel.restricted ||
      this == PairScriptWarningLevel.blocked;

  String get label {
    switch (this) {
      case PairScriptWarningLevel.none:
        return '無';
      case PairScriptWarningLevel.warning:
        return '柔性提醒（warning）';
      case PairScriptWarningLevel.restricted:
        return '正式警告（restricted）';
      case PairScriptWarningLevel.blocked:
        return '訊息攔截（blocked）';
    }
  }
}

class PairScriptStep {
  final String replyText;
  final PairScriptWarningLevel warningLevel;
  final String warningText;
  final int blockSeconds;
  final String blockText;

  const PairScriptStep({
    required this.replyText,
    this.warningLevel = PairScriptWarningLevel.none,
    this.warningText = '',
    this.blockSeconds = 0,
    this.blockText = '',
  });

  bool get hasReply => replyText.trim().isNotEmpty;

  bool get showsWarningBanner => warningLevel == PairScriptWarningLevel.warning;

  bool get showsBlockingModal =>
      warningLevel == PairScriptWarningLevel.restricted ||
      warningLevel == PairScriptWarningLevel.blocked ||
      blockSeconds > 0;

  int get effectiveBlockSeconds {
    if (warningLevel == PairScriptWarningLevel.restricted) {
      return kPairScriptDefaultBlockSeconds;
    }
    if (warningLevel == PairScriptWarningLevel.blocked) {
      return blockSeconds > 0
          ? blockSeconds.clamp(0, kPairScriptMaxBlockSeconds)
          : kPairScriptDefaultBlockSeconds;
    }
    return blockSeconds.clamp(0, kPairScriptMaxBlockSeconds);
  }

  bool get locksInput => effectiveBlockSeconds > 0;

  String get effectiveWarningText {
    final trimmed = warningText.trim();
    if (trimmed.isNotEmpty) return trimmed;
    if (warningLevel == PairScriptWarningLevel.restricted) {
      return kPairScriptRestrictedBody;
    }
    return kPairScriptWarningDefaultText;
  }

  String get effectiveBlockText {
    final trimmed = blockText.trim();
    return trimmed.isEmpty ? kPairScriptBlockedBody : trimmed;
  }

  PairScriptStep copyWith({
    String? replyText,
    PairScriptWarningLevel? warningLevel,
    String? warningText,
    int? blockSeconds,
    String? blockText,
  }) {
    return PairScriptStep(
      replyText: replyText ?? this.replyText,
      warningLevel: warningLevel ?? this.warningLevel,
      warningText: warningText ?? this.warningText,
      blockSeconds: blockSeconds ?? this.blockSeconds,
      blockText: blockText ?? this.blockText,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'reply_text': replyText,
    'warning_level': warningLevel.storageValue,
    'warning_text': warningText,
    'block_seconds': blockSeconds,
    'block_text': blockText,
  };

  static PairScriptStep fromJson(Map<String, dynamic> json) {
    return PairScriptStep(
      replyText: _clampText(json['reply_text'], 1000),
      warningLevel: PairScriptWarningLevel.fromStorage(json['warning_level']),
      warningText: _clampText(json['warning_text'], 1000),
      blockSeconds: _clampBlockSeconds(json['block_seconds']),
      blockText: _clampText(json['block_text'], 1000),
    );
  }
}

class PairScriptRoomState {
  final bool enabled;
  final List<PairScriptStep> steps;
  final int progress;
  final DateTime? blockedUntil;

  const PairScriptRoomState({
    this.enabled = false,
    this.steps = const <PairScriptStep>[],
    this.progress = 0,
    this.blockedUntil,
  });

  bool get hasScript => enabled && steps.isNotEmpty;

  bool get isFinished => steps.isNotEmpty && progress >= steps.length;

  PairScriptStep? get nextStep =>
      progress >= 0 && progress < steps.length ? steps[progress] : null;

  bool get isBlocked =>
      blockedUntil != null && blockedUntil!.isAfter(DateTime.now());

  int get remainingBlockSeconds {
    final until = blockedUntil;
    if (until == null) return 0;
    final milliseconds = until.difference(DateTime.now()).inMilliseconds;
    return milliseconds <= 0 ? 0 : (milliseconds + 999) ~/ 1000;
  }

  PairScriptRoomState copyWith({
    bool? enabled,
    List<PairScriptStep>? steps,
    int? progress,
    DateTime? blockedUntil,
    bool clearBlockedUntil = false,
  }) {
    return PairScriptRoomState(
      enabled: enabled ?? this.enabled,
      steps: steps ?? this.steps,
      progress: progress ?? this.progress,
      blockedUntil: clearBlockedUntil
          ? null
          : (blockedUntil ?? this.blockedUntil),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'enabled': enabled,
    'steps': steps.map((step) => step.toJson()).toList(growable: false),
    'progress': progress,
    if (blockedUntil != null)
      'blocked_until': blockedUntil!.millisecondsSinceEpoch / 1000,
  };

  static PairScriptRoomState fromJson(
    Map<String, dynamic> json, {
    required int maxSteps,
    required int maxReplyCharacters,
    required int maxWarningCharacters,
  }) {
    final rawSteps = json['steps'];
    final steps = <PairScriptStep>[];
    if (rawSteps is List) {
      for (final rawStep in rawSteps) {
        if (rawStep is! Map) continue;
        final step = PairScriptStep.fromJson(
          Map<String, dynamic>.from(rawStep),
        );
        final reply = _clampText(step.replyText, maxReplyCharacters);
        if (reply.isEmpty && !step.warningLevel.allowsEmptyReply) continue;
        steps.add(
          PairScriptStep(
            replyText: reply,
            warningLevel: step.warningLevel,
            warningText: _clampText(step.warningText, maxWarningCharacters),
            blockSeconds: step.blockSeconds,
            blockText: _clampText(step.blockText, maxWarningCharacters),
          ),
        );
        if (steps.length >= maxSteps) break;
      }
    }
    final rawProgress = (json['progress'] as num?)?.toInt() ?? 0;
    final progress = rawProgress.clamp(0, steps.length);
    final enabled = json['enabled'] == true && steps.isNotEmpty;
    final rawBlockedUntil = json['blocked_until'];
    DateTime? blockedUntil;
    if (rawBlockedUntil is num) {
      final parsed = DateTime.fromMillisecondsSinceEpoch(
        (rawBlockedUntil * 1000).round(),
      );
      if (parsed.isAfter(DateTime.now())) blockedUntil = parsed;
    }
    return PairScriptRoomState(
      enabled: enabled,
      steps: List<PairScriptStep>.unmodifiable(steps),
      progress: progress,
      blockedUntil: blockedUntil,
    );
  }
}

class PairScriptPreferences extends ChangeNotifier {
  static const String _storageKey = 'pair_script_rooms_v1';
  static const int maxSteps = 30;
  static const int maxReplyCharacters = 1000;
  static const int maxWarningCharacters = 1000;

  static PairScriptPreferences instance = PairScriptPreferences();

  final Map<String, PairScriptRoomState> _rooms =
      <String, PairScriptRoomState>{};
  Future<void>? _loading;

  static String roomKey({
    required String userId,
    required String otherUserId,
  }) => '$userId|$otherUserId';

  PairScriptRoomState stateFor(String roomKeyValue) =>
      _rooms[roomKeyValue] ?? const PairScriptRoomState();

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
        _rooms[key] = PairScriptRoomState.fromJson(
          Map<String, dynamic>.from(value),
          maxSteps: maxSteps,
          maxReplyCharacters: maxReplyCharacters,
          maxWarningCharacters: maxWarningCharacters,
        );
      }
    } catch (_) {
    } finally {
      notifyListeners();
    }
  }

  Future<void> setSteps(String roomKeyValue, List<PairScriptStep> steps) async {
    await load();
    final normalized = <PairScriptStep>[];
    for (final step in steps) {
      final reply = step.replyText.trim();
      if (reply.isEmpty && !step.warningLevel.allowsEmptyReply) continue;
      normalized.add(
        PairScriptStep(
          replyText: reply.length > maxReplyCharacters
              ? reply.substring(0, maxReplyCharacters)
              : reply,
          warningLevel: step.warningLevel,
          warningText: step.warningText.length > maxWarningCharacters
              ? step.warningText.substring(0, maxWarningCharacters)
              : step.warningText,
          blockSeconds: step.effectiveBlockSeconds,
          blockText: step.blockText.length > maxWarningCharacters
              ? step.blockText.substring(0, maxWarningCharacters)
              : step.blockText,
        ),
      );
      if (normalized.length >= maxSteps) break;
    }
    final current = stateFor(roomKeyValue);
    final enabled = current.enabled && normalized.isNotEmpty;
    final progress = current.progress.clamp(0, normalized.length);
    _rooms[roomKeyValue] = PairScriptRoomState(
      enabled: enabled,
      steps: List<PairScriptStep>.unmodifiable(normalized),
      progress: progress,
      blockedUntil: current.blockedUntil,
    );
    await _persist();
    notifyListeners();
  }

  Future<void> setEnabled(String roomKeyValue, bool value) async {
    await load();
    final current = stateFor(roomKeyValue);
    _rooms[roomKeyValue] = current.copyWith(
      enabled: value && current.steps.isNotEmpty,
    );
    await _persist();
    notifyListeners();
  }

  Future<void> advanceProgress(String roomKeyValue) async {
    await load();
    final current = stateFor(roomKeyValue);
    final next = (current.progress + 1).clamp(0, current.steps.length);
    _rooms[roomKeyValue] = current.copyWith(progress: next);
    await _persist();
    notifyListeners();
  }

  Future<void> resetProgress(String roomKeyValue) async {
    await load();
    final current = stateFor(roomKeyValue);
    _rooms[roomKeyValue] = current.copyWith(progress: 0);
    await _persist();
    notifyListeners();
  }

  Future<void> setBlockedUntil(
    String roomKeyValue,
    DateTime? blockedUntil,
  ) async {
    await load();
    final current = stateFor(roomKeyValue);
    _rooms[roomKeyValue] = current.copyWith(blockedUntil: blockedUntil);
    await _persist();
    notifyListeners();
  }

  Future<void> clearBlockedUntil(String roomKeyValue) async {
    await load();
    final current = stateFor(roomKeyValue);
    _rooms[roomKeyValue] = current.copyWith(clearBlockedUntil: true);
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _storageKey,
      jsonEncode(<String, dynamic>{
        'rooms': <String, dynamic>{
          for (final entry in _rooms.entries) entry.key: entry.value.toJson(),
        },
      }),
    );
  }
}

String _clampText(Object? raw, int max) {
  final cleaned = raw?.toString().trim() ?? '';
  if (max <= 0 || cleaned.length <= max) return cleaned;
  return cleaned.substring(0, max);
}

int _clampBlockSeconds(Object? raw) {
  final value = raw is num
      ? raw.toInt()
      : int.tryParse(raw?.toString() ?? '') ?? 0;
  return value.clamp(0, kPairScriptMaxBlockSeconds);
}
