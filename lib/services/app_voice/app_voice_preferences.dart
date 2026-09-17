import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_voice_capabilities.dart';

enum AppVoiceInteractionMode { animated, direct }

class AppVoicePreferences extends ChangeNotifier {
  static const String _visibleKey = 'app_voice_mascot_visible_v1';
  static const String _positionXKey = 'app_voice_mascot_position_x_v1';
  static const String _positionYKey = 'app_voice_mascot_position_y_v1';
  static const String _wakeWordKey = 'app_voice_wake_word_v1';
  static const String _speakerphoneKey = 'app_voice_speakerphone_v1';
  static const String _voiceNameKey = 'app_voice_voice_name_v1';
  static const String _speechSpeedKey = 'app_voice_speech_speed_v1';
  static const String _responseLanguageKey = 'app_voice_response_language_v1';
  static const String _inputLanguageKey = 'app_voice_input_language_v1';
  static const String _interactionModeKey = 'app_voice_interaction_mode_v1';
  static const List<String> inputLanguages = ['zh-en', 'zh-TW', 'en-US'];
  static const String _permissionPrefix = 'app_voice_permission_v1_';
  static const String _routinesKey = 'app_voice_routines_v1';
  static final Set<String> routineTemplates = appVoiceRoutineTemplates.keys
      .toSet();
  static const Set<String> routineSearchDomains = appVoiceSearchDomains;

  static const List<String> voiceNames = <String>[
    'Zephyr',
    'Puck',
    'Charon',
    'Kore',
    'Fenrir',
    'Leda',
    'Orus',
    'Aoede',
    'Callirrhoe',
    'Autonoe',
    'Enceladus',
    'Iapetus',
    'Umbriel',
    'Algieba',
    'Despina',
    'Erinome',
    'Algenib',
    'Rasalgethi',
    'Laomedeia',
    'Achernar',
    'Alnilam',
    'Schedar',
    'Gacrux',
    'Pulcherrima',
    'Achird',
    'Zubenelgenubi',
    'Vindemiatrix',
    'Sadachbia',
    'Sadaltager',
    'Sulafat',
  ];
  static const List<String> speechSpeeds = <String>['slow', 'normal', 'fast'];
  static const List<String> responseLanguages = <String>[
    'zh-TW',
    'zh-CN',
    'en-US',
  ];
  static const List<String> permissionKeys = <String>[
    'navigation',
    'screen_read',
    'profile',
    'settings',
    'post_draft',
    'post_publish',
    'gallery',
    'match_read',
    'match_actions',
    'match_ayue',
    'public_ayue',
    'private_ayue',
    'chat_list',
    'chat_content',
    'chat_send',
    'safety_actions',
    'calendar_read',
    'calendar_write',
    'web_search',
    'places',
    'location_precise',
    'memory_read',
    'memory_write',
    'status_read',
  ];

  static const Set<String> _disabledByDefault = <String>{
    'match_actions',
    'private_ayue',
    'chat_content',
    'chat_send',
    'safety_actions',
    'calendar_write',
    'location_precise',
    'memory_write',
  };

  static final AppVoicePreferences instance = AppVoicePreferences();

  bool _mascotVisible = true;
  double _positionX = 1;
  double _positionY = 0;
  bool _wakeWordEnabled = false;
  bool _speakerphoneEnabled = true;
  String _voiceName = 'Achird';
  String _speechSpeed = 'normal';
  String _responseLanguage = 'zh-TW';
  String _inputLanguage = 'zh-en';
  AppVoiceInteractionMode _interactionMode = AppVoiceInteractionMode.animated;
  final Map<String, bool> _permissions = <String, bool>{
    for (final key in permissionKeys) key: !_disabledByDefault.contains(key),
  };
  final Map<String, bool> _runtimeFeatureStatus = <String, bool>{};
  final List<Map<String, dynamic>> _routines = <Map<String, dynamic>>[];
  String _wakeWordStatus = 'disabled';
  String _lastWakeWordHeard = '';
  Future<void>? _loading;

  bool get mascotVisible => _mascotVisible;
  double get positionX => _positionX;
  double get positionY => _positionY;
  bool get assistantEnabled => _mascotVisible;
  bool get wakeWordEnabled => _wakeWordEnabled;
  bool get speakerphoneEnabled => _speakerphoneEnabled;
  String get voiceName => _voiceName;
  String get speechSpeed => _speechSpeed;
  String get responseLanguage => _responseLanguage;
  String get inputLanguage => _inputLanguage;
  AppVoiceInteractionMode get interactionMode => _interactionMode;
  String get recognitionLocale => _inputLanguage == 'en-US' ? 'en-US' : 'zh-TW';
  Map<String, bool> get permissions =>
      Map<String, bool>.unmodifiable(_permissions);
  Map<String, bool> get runtimeFeatureStatus =>
      Map<String, bool>.unmodifiable(_runtimeFeatureStatus);
  List<Map<String, String>> get routineSummaries => <Map<String, String>>[
    for (final routine in _routines)
      <String, String>{
        'name': routine['name']?.toString() ?? '',
        'template_id': routine['template_id']?.toString() ?? '',
      },
  ];
  String get wakeWordStatus => _wakeWordStatus;
  String get lastWakeWordHeard => _lastWakeWordHeard;

  bool allows(String key) => _permissions[key] ?? false;

  Map<String, dynamic> get sessionConfiguration => <String, dynamic>{
    'voice_name': _voiceName,
    'speech_speed': _speechSpeed,
    'response_language': _responseLanguage,
    'input_language': _inputLanguage,
    if (_routines.isNotEmpty) 'routines': routineSummaries,
  };

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      _mascotVisible = preferences.getBool(_visibleKey) ?? true;
      _positionX = (preferences.getDouble(_positionXKey) ?? 1).clamp(0, 1);
      _positionY = (preferences.getDouble(_positionYKey) ?? 0).clamp(0, 1);
      _wakeWordEnabled = preferences.getBool(_wakeWordKey) ?? false;
      _speakerphoneEnabled = preferences.getBool(_speakerphoneKey) ?? true;
      final voice = preferences.getString(_voiceNameKey) ?? 'Achird';
      _voiceName = voiceNames.contains(voice) ? voice : 'Achird';
      final speed = preferences.getString(_speechSpeedKey) ?? 'normal';
      _speechSpeed = speechSpeeds.contains(speed) ? speed : 'normal';
      final language = preferences.getString(_responseLanguageKey) ?? 'zh-TW';
      final input = preferences.getString(_inputLanguageKey) ?? 'zh-en';
      _inputLanguage = inputLanguages.contains(input) ? input : 'zh-en';
      final interactionMode = preferences.getString(_interactionModeKey);
      _interactionMode = AppVoiceInteractionMode.values.firstWhere(
        (mode) => mode.name == interactionMode,
        orElse: () => AppVoiceInteractionMode.animated,
      );
      _responseLanguage = responseLanguages.contains(language)
          ? language
          : 'zh-TW';
      for (final key in permissionKeys) {
        _permissions[key] =
            preferences.getBool('$_permissionPrefix$key') ??
            !_disabledByDefault.contains(key);
      }
      _routines
        ..clear()
        ..addAll(_decodeRoutines(preferences.getString(_routinesKey)));
    } catch (_) {
      // Keep safe defaults when local preferences are temporarily unavailable.
    } finally {
      notifyListeners();
    }
  }

  Future<void> setMascotVisible(bool visible) async {
    await load();
    if (_mascotVisible == visible) return;
    _mascotVisible = visible;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_visibleKey, visible);
  }

  Future<void> setAssistantEnabled(bool enabled) => setMascotVisible(enabled);

  Future<void> setWakeWordEnabled(bool enabled) async {
    await load();
    if (_wakeWordEnabled == enabled) return;
    _wakeWordEnabled = enabled;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_wakeWordKey, enabled);
  }

  Future<void> setSpeakerphoneEnabled(bool enabled) async {
    await load();
    if (_speakerphoneEnabled == enabled) return;
    _speakerphoneEnabled = enabled;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_speakerphoneKey, enabled);
  }

  Future<void> setPermission(String key, bool enabled) async {
    if (!permissionKeys.contains(key)) return;
    await load();
    if (_permissions[key] == enabled) return;
    _permissions[key] = enabled;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('$_permissionPrefix$key', enabled);
  }

  Map<String, dynamic>? routineNamed(String name) {
    final key = _routineName(name).toLowerCase();
    if (key.isEmpty) return null;
    for (final routine in _routines) {
      if ((routine['name']?.toString() ?? '').toLowerCase() == key) {
        return Map<String, dynamic>.from(routine);
      }
    }
    return null;
  }

  Future<bool> saveRoutine({
    required String name,
    required String templateId,
    Map<String, dynamic> arguments = const <String, dynamic>{},
  }) async {
    await load();
    final cleanedName = _routineName(name);
    final cleanedArguments = _routineArguments(templateId, arguments);
    if (cleanedName.isEmpty || cleanedArguments == null) return false;
    final next = <String, dynamic>{
      'name': cleanedName,
      'template_id': templateId,
      'arguments': cleanedArguments,
    };
    final index = _routines.indexWhere(
      (item) =>
          (item['name']?.toString() ?? '').toLowerCase() ==
          cleanedName.toLowerCase(),
    );
    if (index >= 0) {
      _routines[index] = next;
    } else {
      if (_routines.length >= 8) _routines.removeAt(0);
      _routines.add(next);
    }
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    return preferences.setString(_routinesKey, jsonEncode(_routines));
  }

  Future<bool> deleteRoutine(String name) async {
    await load();
    final key = _routineName(name).toLowerCase();
    final before = _routines.length;
    _routines.removeWhere(
      (item) => (item['name']?.toString() ?? '').toLowerCase() == key,
    );
    if (_routines.length == before) return false;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    return preferences.setString(_routinesKey, jsonEncode(_routines));
  }

  static String _routineName(String value) {
    final cleaned = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty ||
        !RegExp(r'^[\u4e00-\u9fffA-Za-z0-9 _-]{1,30}$').hasMatch(cleaned)) {
      return '';
    }
    return cleaned;
  }

  static Map<String, dynamic>? _routineArguments(
    String templateId,
    Map<String, dynamic> raw,
  ) {
    if (!routineTemplates.contains(templateId)) return null;
    if (const <String>{
      'daily_briefing',
      'open_match_hub',
      'open_calendar',
    }.contains(templateId)) {
      return raw.isEmpty ? <String, dynamic>{} : null;
    }
    final query = raw['query']?.toString().trim() ?? '';
    if (query.isEmpty || query.length > 120) return null;
    if (templateId == 'search_memory') {
      return raw.keys.every((key) => key == 'query')
          ? <String, dynamic>{'query': query}
          : null;
    }
    final domains = <String>[
      for (final item in raw['domains'] as List? ?? const <dynamic>[])
        if (routineSearchDomains.contains(item?.toString())) item.toString(),
    ];
    if (domains.isEmpty ||
        domains.length > 5 ||
        domains.toSet().length != domains.length) {
      return null;
    }
    if (!raw.keys.every((key) => key == 'query' || key == 'domains')) {
      return null;
    }
    return <String, dynamic>{'query': query, 'domains': domains};
  }

  static List<Map<String, dynamic>> _decodeRoutines(String? raw) {
    try {
      final decoded = jsonDecode(raw ?? '[]');
      if (decoded is! List) return const <Map<String, dynamic>>[];
      final result = <Map<String, dynamic>>[];
      for (final item in decoded.take(8)) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final name = _routineName(map['name']?.toString() ?? '');
        final templateId = map['template_id']?.toString() ?? '';
        final arguments = map['arguments'] is Map
            ? Map<String, dynamic>.from(map['arguments'] as Map)
            : const <String, dynamic>{};
        final cleaned = _routineArguments(templateId, arguments);
        if (name.isEmpty || cleaned == null) continue;
        result.add(<String, dynamic>{
          'name': name,
          'template_id': templateId,
          'arguments': cleaned,
        });
      }
      return result;
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  void updateRuntimeFeatureStatus(String key, bool enabled) {
    if (_runtimeFeatureStatus[key] == enabled) return;
    _runtimeFeatureStatus[key] = enabled;
    notifyListeners();
  }

  void updateWakeWordStatus(String status) {
    if (_wakeWordStatus == status) return;
    _wakeWordStatus = status;
    notifyListeners();
  }

  void updateWakeWordHeard(String value) {
    final next = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (next.isEmpty || _lastWakeWordHeard == next) return;
    _lastWakeWordHeard = next.length > 40 ? next.substring(0, 40) : next;
    notifyListeners();
  }

  Future<void> setVoiceName(String value) => _setAllowedString(
    value: value,
    allowed: voiceNames,
    current: _voiceName,
    key: _voiceNameKey,
    apply: (next) => _voiceName = next,
  );

  Future<void> setInputLanguage(String value) => _setAllowedString(
    value: value,
    allowed: inputLanguages,
    current: _inputLanguage,
    key: _inputLanguageKey,
    apply: (next) => _inputLanguage = next,
  );

  Future<void> setSpeechSpeed(String value) => _setAllowedString(
    value: value,
    allowed: speechSpeeds,
    current: _speechSpeed,
    key: _speechSpeedKey,
    apply: (next) => _speechSpeed = next,
  );

  Future<void> setResponseLanguage(String value) => _setAllowedString(
    value: value,
    allowed: responseLanguages,
    current: _responseLanguage,
    key: _responseLanguageKey,
    apply: (next) => _responseLanguage = next,
  );

  Future<void> setInteractionMode(AppVoiceInteractionMode mode) async {
    await load();
    if (_interactionMode == mode) return;
    _interactionMode = mode;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_interactionModeKey, mode.name);
  }

  Future<void> _setAllowedString({
    required String value,
    required List<String> allowed,
    required String current,
    required String key,
    required ValueChanged<String> apply,
  }) async {
    if (!allowed.contains(value)) return;
    await load();
    if (current == value) return;
    apply(value);
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(key, value);
  }

  Future<void> setMascotPosition(double x, double y) async {
    await load();
    final nextX = x.clamp(0, 1).toDouble();
    final nextY = y.clamp(0, 1).toDouble();
    if (_positionX == nextX && _positionY == nextY) return;
    _positionX = nextX;
    _positionY = nextY;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await Future.wait([
      preferences.setDouble(_positionXKey, nextX),
      preferences.setDouble(_positionYKey, nextY),
    ]);
  }
}
