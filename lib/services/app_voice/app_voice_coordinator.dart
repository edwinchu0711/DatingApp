import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_session.dart';
import '../auth_service.dart';
import 'app_voice_action_executor.dart';
import 'app_voice_client.dart';
import 'app_voice_draft_store.dart';
import 'app_voice_models.dart';
import 'app_voice_platform.dart';
import 'app_voice_conversation.dart';
import 'app_voice_preferences.dart';
import 'app_voice_scope.dart';
import 'app_voice_speech.dart';
import 'app_voice_visible_choice_registry.dart';
import '../device_location_service.dart';
import '../push_notification_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_typography.dart';
import '../../widgets/custom_widgets/dreamy_colors.dart';

bool isAppVoiceCloseCommand(String value) {
  final compact = value.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？、]'), '');
  return const <String>{
    '關閉語音模式',
    '关闭语音模式',
    '關閉語音助理',
    '关闭语音助理',
    '停止語音模式',
    '停止语音模式',
    '結束語音模式',
    '结束语音模式',
    '退出語音模式',
    '退出语音模式',
    '休息一下',
    '你休息一下',
    '你先休息',
    '先休息',
    '可以休息了',
    '休息吧',
    '先不要聽',
    '先不要听',
    '不要再聽',
    '不要再听',
    '不要聽了',
    '不要听了',
    '別聽了',
    '别听了',
    '不用聽了',
    '不用听了',
    '停止聆聽',
    '停止聆听',
    '安靜一下',
    '安静一下',
    '先安靜',
    '先安静',
    '暫停語音',
    '暂停语音',
    '先別聽',
    '先别听',
    'takeabreak',
    'stoplistening',
    'dontlisten',
    "don'tlisten",
    'bequiet',
  }.contains(compact);
}

String canonicalizeAppVoiceConfirmation(String value, String? expected) {
  final spoken = value.trim();
  final target = expected?.trim() ?? '';
  if (spoken.isEmpty || target.isEmpty) return spoken;
  String compact(String input) =>
      input.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？、]'), '');

  final actual = compact(spoken);
  final canonical = compact(target);
  if (const <String>{
    '確認',
    '確定',
    '同意',
    '好',
    '好的',
    '好確認',
    '好確定',
    'confirm',
    'confirmed',
    'yes',
    'yesconfirm',
  }.contains(actual)) {
    return target;
  }
  if (actual == canonical) return target;
  final prefix = const <String>[
    '確認',
    '確定',
  ].where(actual.startsWith).firstOrNull;
  if (prefix == null) return spoken;
  final action = actual.substring(prefix.length);
  final expectedAction = canonical.startsWith('確認')
      ? canonical.substring(2)
      : canonical;
  if (action == expectedAction) return target;

  final aliases = <String, Set<String>>{
    '關閉訊息通知': <String>{'關閉訊息通知', '關閉消息通知', '關閉通知'},
    '開啟訊息通知': <String>{'開啟訊息通知', '開啟消息通知', '開啟通知'},
    '關閉定位': <String>{'關閉定位', '關閉位置'},
    '開啟定位': <String>{'開啟定位', '開啟位置'},
    '關閉ai主動關心': <String>{'關閉ai主動關心', '關閉主動關心'},
    '開啟ai主動關心': <String>{'開啟ai主動關心', '開啟主動關心'},
    '發布': <String>{'發布', '發佈'},
    '儲存個人資料': <String>{'儲存個人資料', '保存個人資料'},
  };
  return aliases[expectedAction]?.contains(action) == true ? target : spoken;
}

class _VoiceConsentSection extends StatelessWidget {
  const _VoiceConsentSection({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Theme.of(
              context,
            ).colorScheme.primary.withValues(alpha: 0.10),
          ),
          child: Icon(
            icon,
            size: 16,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: AppFontSize.medium,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                body,
                style: TextStyle(
                  height: 1.45,
                  fontSize: AppFontSize.small,
                  color: DreamyColors.textSubColor(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

bool isLikelyAppVoiceAssistantEcho(String heard, String assistantText) {
  String compact(String input) => input
      .toLowerCase()
      .replaceAll(RegExp(r'[\s，,。.!！?？、「」]'), '')
      .replaceAll('确认', '確認')
      .replaceAll('确定', '確定')
      .replaceAll('关闭', '關閉')
      .replaceAll('开启', '開啟')
      .replaceAll('消息', '訊息')
      .replaceAll('信息', '訊息')
      .replaceAll('设置', '設定')
      .replaceAll('帮', '幫')
      .replaceAll('处理', '處理')
      .replaceAll('储存', '儲存')
      .replaceAll('发布', '發布')
      .replaceAll('發佈', '發布');
  final actual = compact(heard);
  final spoken = compact(assistantText);
  if (actual.length < 2 || spoken.isEmpty) return true;
  return spoken.contains(actual) || actual.contains(spoken);
}

bool isAppVoiceWakePhrase(String value) {
  final compact = value.toLowerCase().replaceAll(
    RegExp(r'[\s，,。.!！?？、「」]'),
    '',
  );
  // Mandarin recognizers commonly map the name 「阿月」 to homophones such
  // as 「阿岳／阿悅」. These variants are narrow enough to avoid treating a
  // normal sentence containing only 「阿月」 as a wake command.
  return RegExp(
    r'(嘿|嗨|黑|hey|hi)(阿)?(月|岳|悅|悦|玥|越)',
    caseSensitive: false,
  ).hasMatch(compact);
}

class AppVoiceCoordinator extends ChangeNotifier with WidgetsBindingObserver {
  static Future<String> _loadProfileName(String userId) async =>
      (await AuthService().getUserProfile(userId)).data['name']?.toString() ??
      '';
  final Future<String> Function(String userId) _profileNameLoader;
  String _profileDisplayName = '';
  String? _profileOwnerId;
  int _identityLoadGeneration = 0;
  final GlobalKey<NavigatorState> navigatorKey;
  final AppVoiceClient client;
  final AppVoiceSpeechDriver speech;
  final AppVoicePreferences preferences;
  final Duration audioResponseInactivityTimeout;
  AppVoiceActionExecutor? _executor;
  late final StreamSubscription<AppVoiceEvent> _events;

  AppVoicePhase phase = AppVoicePhase.idle;
  String message = '點一下阿月，就可以開始對話';
  String transcript = '';
  bool expanded = false;
  final List<AppVoiceConversationEntry> _conversation = [];
  List<AppVoiceConversationEntry> get conversation =>
      List.unmodifiable(_conversation);
  String assistantReply = '';
  String? _userTranscriptId;
  int _userTranscriptSequence = 0;

  void _recordConversation(String id, bool isUser, String text) {
    if (text.trim().isEmpty || text == '阿月正在回答…') return;
    final item = AppVoiceConversationEntry(
      id: id,
      isUser: isUser,
      text: text.trim(),
    );
    final index = _conversation.indexWhere((entry) => entry.id == id);
    if (index < 0) {
      _conversation.add(item);
      if (_conversation.length > 100) _conversation.removeAt(0);
    } else {
      _conversation[index] = item;
    }
    if (!isUser) assistantReply = item.text;
  }

  Timer? _fallbackStopTimer;
  Timer? _audioResponseTimeoutTimer;
  Timer? _resumeListeningTimer;
  Timer? _reconnectTimer;
  Timer? _microphoneWatchdog;
  Timer? _wakeWordRestartTimer;
  bool _submittedForTurn = false;
  bool _voiceModeActive = false;
  bool _closeAfterResponse = false;
  bool _disposed = false;
  String? _pendingResponseId;
  String? _pendingConfirmationPhrase;
  String? _pendingConfirmationId;
  String? _lastScopeIdentity;
  String _pendingAssistantText = '';
  Future<void> _liveAudioQueue = Future<void>.value();
  bool _bargeInActive = false;
  bool _bargeInInterrupted = false;
  bool _duplexMode = false;
  bool _serverHearing = false;
  bool _manualStop = false;
  bool _reconnecting = false;
  int _reconnectAttempts = 0;
  DateTime? _lastMicrophoneFrameAt;
  bool _wakeWordListening = false;
  int _wakeWordFailures = 0;
  bool _appForeground = true;
  final Set<String> _seenResponseIds = <String>{};
  final Set<String> _playedResponseIds = <String>{};
  final Pcm16BargeInEchoGate _bargeInEchoGate = Pcm16BargeInEchoGate();
  String? _lastUserId;
  final Set<String> _executedActionIds = <String>{};
  bool _visibleChoiceActivationInFlight = false;
  DateTime? _suppressChoiceActionsUntil;

  AppVoiceCoordinator({
    required this.navigatorKey,
    AppVoiceClient? client,
    AppVoiceSpeechDriver? speech,
    AppVoiceActionExecutor? executor,
    AppVoicePreferences? preferences,
    Future<String> Function(String userId)? profileNameLoader,
    this.audioResponseInactivityTimeout = const Duration(seconds: 20),
  }) : _profileNameLoader = profileNameLoader ?? _loadProfileName,
       client = client ?? AppVoiceSocketClient(),
       speech = speech ?? AppVoiceSpeech(),
       preferences = preferences ?? AppVoicePreferences.instance,
       _executor = executor {
    _lastScopeIdentity = _scopeIdentity(AppVoiceScopeRegistry.instance.context);
    _events = this.client.events.listen(_handleEvent);
    AppVoiceScopeRegistry.instance.addListener(_scopeChanged);
    AppVoiceVisibleChoiceRegistry.instance.addListener(_visibleChoiceChanged);
    AppSession.instance.addListener(_sessionChanged);
    this.preferences.addListener(_voicePreferencesChanged);
    DeviceLocationService.instance.addListener(_featureStatusChanged);
    PushNotificationService.instance.addListener(_featureStatusChanged);
    WidgetsBinding.instance.addObserver(this);
    _lastUserId = AppSession.instance.userId;
    unawaited(this.preferences.load().then((_) => _syncWakeWord()));
  }

  bool get busy => switch (phase) {
    AppVoicePhase.connecting ||
    AppVoicePhase.listening ||
    AppVoicePhase.processing ||
    AppVoicePhase.speaking => true,
    _ => false,
  };

  bool get listening => phase == AppVoicePhase.listening;
  bool get voiceModeActive => _voiceModeActive;
  bool get duplexMode => _duplexMode;
  bool get microphoneActive =>
      _voiceModeActive && client.connected && speech.listening;
  bool get serverHearing => _serverHearing;
  bool get wakeWordListening => _wakeWordListening;

  void _scopeChanged() {
    final context = _serverContext();
    final identity = _scopeIdentity(context);
    if (identity != _lastScopeIdentity) {
      _pendingConfirmationPhrase = null;
      _pendingConfirmationId = null;
    }
    _lastScopeIdentity = identity;
    client.updateContext(context);
  }

  String _scopeIdentity(AppVoicePageContext context) =>
      '${context.scope}:${context.revision}:${context.screen['surface_id'] ?? ''}';

  void _visibleChoiceChanged() {
    if (_disposed || !client.connected) return;
    client.updateContext(_serverContext());
  }

  AppVoicePageContext _serverContext() {
    final sessionName = _profileOwnerId == AppSession.instance.userId
        ? _profileDisplayName
        : '';
    final voiceConfig = <String, dynamic>{
      ...preferences.sessionConfiguration,
      if (sessionName.isNotEmpty && !sessionName.contains('@'))
        'self_name': sessionName,
    };
    final featureStatus = <String, dynamic>{
      ...preferences.runtimeFeatureStatus,
      'assistant_enabled': preferences.assistantEnabled,
      'wake_word_enabled': preferences.wakeWordEnabled,
      'location_enabled': DeviceLocationService.instance.state.enabled,
      'notifications_enabled':
          PushNotificationService.instance.preferences.globalEnabled,
      'visible_choice_pending':
          AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice,
    };
    final currentContext = navigatorKey.currentContext;
    if (currentContext != null) {
      try {
        final theme = Provider.of<ThemeProvider>(currentContext, listen: false);
        featureStatus['liquid_glass_enabled'] = theme.enableLiquidGlass;
        featureStatus['dark_mode_enabled'] = theme.otterDarkMode;
      } catch (_) {}
    }
    return AppVoiceScopeRegistry.instance.context.withRuntime(
      permissions: preferences.permissions,
      featureStatus: featureStatus,
      voiceConfig: voiceConfig,
    );
  }

  void _voicePreferencesChanged() {
    if (_disposed) return;
    if (!preferences.assistantEnabled) {
      unawaited(stopAndCollapse());
      return;
    }
    if (client.connected) client.updateContext(_serverContext());
    _syncWakeWord();
    notifyListeners();
  }

  void _featureStatusChanged() {
    if (_disposed || !client.connected) return;
    client.updateContext(_serverContext());
  }

  void _sessionChanged() {
    final next = AppSession.instance.userId;
    final previous = _lastUserId;
    _lastUserId = next;
    if (previous != null && next == null) {
      unawaited(AppVoicePostDraftStore.clear(previous));
      unawaited(stopAndCollapse());
    }
    _syncWakeWord();
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(stopAndCollapse());
    } else if (state == AppLifecycleState.resumed) {
      _syncWakeWord();
    }
  }

  Future<void> toggle() async {
    if (!appVoicePlatformSupported()) return;
    expanded = true;
    if (!_voiceModeActive) {
      _voiceModeActive = true;
      _manualStop = false;
    }
    notifyListeners();
    if (_duplexMode && microphoneActive) return;
    if (listening) {
      await _stopCapture();
      return;
    }
    if (phase == AppVoicePhase.connecting ||
        phase == AppVoicePhase.processing) {
      return;
    }
    await _beginListening();
  }

  bool _voiceStartIsCurrent(int generation, int sessionEpoch, String userId) =>
      generation == _identityLoadGeneration &&
      sessionEpoch == AppSession.instance.epoch &&
      userId == AppSession.instance.userId &&
      _voiceModeActive &&
      expanded &&
      !_disposed;

  Future<bool> _continueVoiceStart(
    int generation,
    int sessionEpoch,
    String userId,
  ) async {
    if (_voiceStartIsCurrent(generation, sessionEpoch, userId)) return true;
    await speech.stopAll();
    await client.close();
    return false;
  }

  Future<void> _beginListening() async {
    if (!appVoicePlatformSupported()) {
      await stopAndCollapse();
      return;
    }
    _wakeWordListening = false;
    _wakeWordRestartTimer?.cancel();
    final userId = AppSession.instance.userId;
    if (!_voiceModeActive ||
        userId == null ||
        !AppSession.instance.profileReady) {
      return;
    }
    final generation = _identityLoadGeneration;
    final sessionEpoch = AppSession.instance.epoch;
    _resumeListeningTimer?.cancel();
    _reconnectTimer?.cancel();
    _submittedForTurn = false;
    transcript = '';
    phase = AppVoicePhase.connecting;
    message = '正在準備語音助理…';
    notifyListeners();
    try {
      await client.prepare();
      if (!await _continueVoiceStart(generation, sessionEpoch, userId)) return;
      final consented = await _ensureConsent(client.consentVersion);
      if (!await _continueVoiceStart(generation, sessionEpoch, userId)) return;
      if (!consented) {
        phase = AppVoicePhase.idle;
        notifyListeners();
        return;
      }
      if (!client.connected) {
        _profileDisplayName = '';
        _profileOwnerId = userId;
        try {
          final name = await _profileNameLoader(
            userId,
          ).timeout(const Duration(seconds: 2));
          if (_voiceStartIsCurrent(generation, sessionEpoch, userId)) {
            _profileDisplayName = name.trim();
          }
        } catch (_) {
          // A neutral greeting is safer than the unrelated Appwrite login name.
        }
        if (!await _continueVoiceStart(generation, sessionEpoch, userId)) {
          return;
        }
        _duplexMode =
            client.supportsFullDuplex &&
            speech.supportsDuplexInput &&
            speech.supportsLivePcm;
        final outputMode = _duplexMode
            ? 'gemini_live_duplex'
            : client.supportsLiveAudio && speech.supportsLivePcm
            ? 'gemini_live'
            : 'gemini_tts';
        final inputMode = _duplexMode ? 'gemini_live_audio' : 'on_device_text';
        await client.connect(
          userId: userId,
          context: _serverContext(),
          inputMode: inputMode,
          outputMode: outputMode,
        );
        if (!await _continueVoiceStart(generation, sessionEpoch, userId)) {
          return;
        }
      }
      if (_duplexMode) {
        final started = await speech.startLiveDuplex(
          onAudio: _forwardDuplexAudio,
          onCaptureState: (active) {
            if (_disposed || !_voiceModeActive) return;
            if (!active) {
              phase = AppVoicePhase.connecting;
              message = '麥克風已中斷，正在重新連線…';
              _scheduleReconnect();
            }
            notifyListeners();
          },
        );
        if (!await _continueVoiceStart(generation, sessionEpoch, userId)) {
          return;
        }
        if (!started) throw StateError('microphone_permission_denied');
        _startMicrophoneWatchdog();
        _reconnectAttempts = 0;
        phase = AppVoicePhase.listening;
        message = '麥克風已開啟，請直接說話';
        notifyListeners();
        return;
      }
      final onDevice = await speech.startOnDevice(
        onPartial: (value) {
          transcript = value;
          if (!_disposed) notifyListeners();
        },
        onFinal: (value) => unawaited(_submitTranscript(value)),
        onError: (error) => unawaited(_handleOnDeviceError(error)),
        onListeningEnded: () => unawaited(_handleOnDeviceListeningEnded()),
      );
      if (!await _continueVoiceStart(generation, sessionEpoch, userId)) return;
      if (onDevice) {
        phase = AppVoicePhase.listening;
        message = '我在聽，說完停一下就會自動送出';
        notifyListeners();
        return;
      }
      if (kIsWeb) throw StateError('web_speech_unavailable');
      final fallback = await speech.startGeminiFallback(
        onAudio: client.sendAudio,
        onSpeechEnd: () => unawaited(_stopCapture()),
      );
      if (!await _continueVoiceStart(generation, sessionEpoch, userId)) return;
      if (!fallback) throw StateError('microphone_permission_denied');
      phase = AppVoicePhase.listening;
      message = '此裝置改用 Gemini 示範辨識；說完停一下即可';
      _fallbackStopTimer?.cancel();
      _fallbackStopTimer = Timer(const Duration(seconds: 15), _stopCapture);
      notifyListeners();
    } catch (error) {
      if (!_voiceStartIsCurrent(generation, sessionEpoch, userId)) {
        await speech.stopAll();
        await client.close();
        return;
      }
      _duplexMode = false;
      final value = error.toString();
      final errorMessage = value.contains('demo_account_required')
          ? '目前帳號不在語音助理允許名單'
          : value.contains('web_speech_unavailable')
          ? '此瀏覽器沒有提供語音辨識，請改用最新版 Chrome'
          : value.contains('microphone_permission_denied')
          ? '未取得麥克風權限'
          : '語音助理暫時無法連線';
      if (_reconnecting) {
        phase = AppVoicePhase.connecting;
        message = '$errorMessage，正在重試…';
      } else {
        phase = AppVoicePhase.failed;
        message = errorMessage;
      }
      notifyListeners();
    }
  }

  void _syncWakeWord() {
    if (!appVoicePlatformSupported() ||
        _disposed ||
        !_appForeground ||
        !preferences.assistantEnabled ||
        !preferences.wakeWordEnabled ||
        _voiceModeActive ||
        AppSession.instance.userId == null ||
        !AppSession.instance.profileReady) {
      if (_wakeWordListening && !_voiceModeActive) {
        _wakeWordListening = false;
        unawaited(speech.stopListening());
      }
      _wakeWordRestartTimer?.cancel();
      preferences.updateWakeWordStatus(
        !preferences.assistantEnabled || !preferences.wakeWordEnabled
            ? 'disabled'
            : _voiceModeActive
            ? 'voice_active'
            : 'paused',
      );
      return;
    }
    _scheduleWakeWordListening();
  }

  void _scheduleWakeWordListening([
    Duration delay = const Duration(milliseconds: 350),
  ]) {
    _wakeWordRestartTimer?.cancel();
    if (!appVoicePlatformSupported() ||
        _wakeWordListening ||
        _voiceModeActive ||
        !_appForeground ||
        !preferences.assistantEnabled ||
        !preferences.wakeWordEnabled ||
        _disposed) {
      return;
    }
    _wakeWordRestartTimer = Timer(
      delay,
      () => unawaited(_startWakeWordListening()),
    );
  }

  Future<void> _startWakeWordListening() async {
    if (_wakeWordListening ||
        _voiceModeActive ||
        !_appForeground ||
        !preferences.assistantEnabled ||
        !preferences.wakeWordEnabled ||
        _disposed) {
      return;
    }
    _wakeWordListening = true;
    preferences.updateWakeWordStatus('starting');
    final started = await speech.startWakeWord(
      onPartial: (value) => unawaited(_handleWakeWord(value)),
      onFinal: (value) => unawaited(_handleWakeWord(value, finalResult: true)),
      onError: _wakeWordFailed,
      onListeningEnded: _wakeWordEnded,
    );
    if (started) {
      _wakeWordFailures = 0;
      preferences.updateWakeWordStatus('listening');
    } else {
      _wakeWordEnded();
    }
  }

  bool _isWakeWord(String value) {
    return isAppVoiceWakePhrase(value);
  }

  Future<void> _handleWakeWord(String value, {bool finalResult = false}) async {
    if (!_wakeWordListening || _disposed) return;
    preferences.updateWakeWordHeard(value);
    if (!_isWakeWord(value)) {
      if (finalResult) _wakeWordEnded();
      return;
    }
    _wakeWordListening = false;
    _wakeWordFailures = 0;
    preferences.updateWakeWordStatus('matched');
    await speech.stopListening();
    expanded = true;
    _voiceModeActive = true;
    _manualStop = false;
    message = '我在，請說';
    notifyListeners();
    await _beginListening();
  }

  void _wakeWordEnded() => _endWakeWord('recovering');

  void _endWakeWord(String status) {
    if (!_wakeWordListening) return;
    _wakeWordListening = false;
    _wakeWordFailures++;
    preferences.updateWakeWordStatus(status);
    unawaited(speech.stopListening());
    final exponent = _wakeWordFailures.clamp(0, 3).toInt();
    final delayMs = (700 * (1 << exponent)).clamp(700, 5000).toInt();
    _scheduleWakeWordListening(Duration(milliseconds: delayMs));
  }

  void _wakeWordFailed(String error) {
    final code = error.toLowerCase();
    _endWakeWord(
      code.contains('permission')
          ? 'permission_required'
          : code.contains('unavailable')
          ? 'recognizer_unavailable'
          : code.contains('busy') || code.endsWith('_8')
          ? 'mic_busy'
          : 'recovering',
    );
  }

  Future<bool> _ensureConsent(String consentVersion) async {
    final preferences = await SharedPreferences.getInstance();
    final consentKey = 'app_voice_consent_$consentVersion';
    if (preferences.getBool(consentKey) == true) return true;
    final context = navigatorKey.currentContext;
    if (context == null) return false;
    if (!context.mounted) return false;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
        titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
        contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 4),
        actionsPadding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
        title: const Row(
          children: [
            Icon(Icons.graphic_eq_rounded, size: 22),
            SizedBox(width: 9),
            Expanded(child: Text('開啟阿月語音助理')),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _VoiceConsentSection(
                  key: Key('app_voice_consent_audio'),
                  icon: Icons.mic_none_rounded,
                  title: '語音如何處理',
                  body:
                      '開啟期間，麥克風音訊會送到 Folks Server 與 Google Gemini Live，用於辨識、回覆與語音打斷。關閉語音、離開前景或登出後會停止收音。',
                ),
                SizedBox(height: 15),
                _VoiceConsentSection(
                  key: Key('app_voice_consent_summary'),
                  icon: Icons.notes_rounded,
                  title: '每次語音結束後',
                  body: '系統只保存精簡的文字摘要，讓下次對話更連貫；不保存原始錄音。',
                ),
                SizedBox(height: 15),
                _VoiceConsentSection(
                  key: Key('app_voice_consent_notice'),
                  icon: Icons.shield_outlined,
                  title: '使用提醒',
                  body:
                      '語音回覆由 Gemini 產生；免費服務內容可能依 Google 政策用於改善產品。請勿說出密碼或敏感個資。',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('app_voice_consent_accept'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('同意並開始'),
          ),
        ],
      ),
    );
    if (accepted == true) await preferences.setBool(consentKey, true);
    return accepted == true;
  }

  Future<void> _submitTranscript(String value) async {
    if (_submittedForTurn || value.trim().isEmpty) return;
    _recordConversation('user-${++_userTranscriptSequence}', true, value);
    final visibleAction = appVoiceVisibleChoiceAction(value);
    if (_pendingConfirmationId == null &&
        visibleAction != null &&
        AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice) {
      transcript = value.trim();
      await speech.stopListening();
      await _activateVisibleChoice(visibleAction);
      return;
    }
    _submittedForTurn = true;
    _fallbackStopTimer?.cancel();
    transcript = value.trim();
    await speech.stopListening();
    phase = AppVoicePhase.processing;
    final closeRequested = isAppVoiceCloseCommand(transcript);
    message = closeRequested ? '好，我先休息。' : '阿月正在理解你的需求…';
    notifyListeners();
    if (closeRequested) {
      await stopAndCollapse();
      return;
    }
    final canonical = canonicalizeAppVoiceConfirmation(
      transcript,
      _pendingConfirmationPhrase,
    );
    final confirmationId = _pendingConfirmationId;
    if (client.supportsStructuredConfirmation &&
        confirmationId != null &&
        _pendingConfirmationPhrase != null &&
        canonical == _pendingConfirmationPhrase) {
      client.sendConfirmationResponse(
        confirmationId: confirmationId,
        spokenPhrase: canonical,
      );
      return;
    }
    client.sendUtterance(canonical);
  }

  Future<void> _handleOnDeviceError(String error) async {
    if (_submittedForTurn || !_voiceModeActive || _disposed) return;
    final code = error.toLowerCase();
    if (code.contains('permission')) {
      await speech.stopListening();
      phase = AppVoicePhase.failed;
      message = '未取得麥克風權限';
      notifyListeners();
      return;
    }
    if (code.contains('no_match') ||
        code.contains('speech_timeout') ||
        code.contains('busy')) {
      await speech.stopListening();
      phase = AppVoicePhase.idle;
      message = '剛才沒有聽清楚，我會繼續聽';
      notifyListeners();
      _scheduleListeningResume(
        code.contains('busy')
            ? const Duration(milliseconds: 700)
            : const Duration(milliseconds: 300),
      );
      return;
    }
    await _switchToGeminiFallback();
  }

  Future<void> _handleOnDeviceListeningEnded() async {
    if (_submittedForTurn ||
        !_voiceModeActive ||
        _disposed ||
        phase != AppVoicePhase.listening) {
      return;
    }
    if (transcript.trim().isNotEmpty) {
      await _submitTranscript(transcript);
      return;
    }
    phase = AppVoicePhase.idle;
    message = '我還在這裡，請直接說出你的需求';
    notifyListeners();
    _scheduleListeningResume();
  }

  Future<void> _switchToGeminiFallback() async {
    if (_submittedForTurn ||
        speech.usingFallback ||
        !_voiceModeActive ||
        _disposed) {
      return;
    }
    await speech.stopListening();
    try {
      final fallback = await speech.startGeminiFallback(
        onAudio: client.sendAudio,
        onSpeechEnd: () => unawaited(_stopCapture()),
      );
      if (!fallback) throw StateError('microphone_permission_denied');
      phase = AppVoicePhase.listening;
      message = '裝置端辨識無法繼續，已改用 Gemini 示範辨識；說完停一下即可';
      _fallbackStopTimer?.cancel();
      _fallbackStopTimer = Timer(const Duration(seconds: 15), _stopCapture);
      notifyListeners();
    } catch (_) {
      phase = AppVoicePhase.failed;
      message = '無法啟動語音辨識，請確認麥克風權限';
      notifyListeners();
    }
  }

  Future<void> _stopCapture() async {
    _fallbackStopTimer?.cancel();
    _fallbackStopTimer = null;
    if (!listening) return;
    if (speech.usingFallback) {
      await speech.stopListening();
      phase = AppVoicePhase.processing;
      message = '阿月正在理解你的需求…';
      notifyListeners();
      client.endAudio();
      return;
    }
    await speech.stopListening();
    if (!_submittedForTurn && transcript.trim().isNotEmpty) {
      await _submitTranscript(transcript);
    } else if (!_submittedForTurn) {
      phase = AppVoicePhase.idle;
      message = '沒有聽到內容，我會繼續聽';
      notifyListeners();
      _scheduleListeningResume();
    }
  }

  void _scheduleListeningResume([
    Duration delay = const Duration(milliseconds: 320),
  ]) {
    _resumeListeningTimer?.cancel();
    if (_duplexMode || !_voiceModeActive || !expanded || _disposed) return;
    _resumeListeningTimer = Timer(delay, () {
      if (_voiceModeActive &&
          expanded &&
          !_disposed &&
          phase == AppVoicePhase.idle &&
          !speech.listening) {
        unawaited(_beginListening());
      }
    });
  }

  void _scheduleReconnect() {
    if (_manualStop || !_voiceModeActive || !expanded || _disposed) return;
    if (_reconnecting || _reconnectAttempts >= 5) {
      if (_reconnectAttempts >= 5) {
        phase = AppVoicePhase.failed;
        message = '語音連線已中斷，麥克風沒有收音，點麥克風可重試';
        notifyListeners();
      }
      return;
    }
    _reconnectTimer?.cancel();
    final delay = Duration(
      milliseconds: (400 * (1 << _reconnectAttempts)).clamp(400, 3200),
    );
    _reconnectAttempts++;
    _reconnectTimer = Timer(delay, () => unawaited(_reconnectVoiceMode()));
  }

  void _forwardDuplexAudio(Uint8List bytes) {
    if (_disposed || !_voiceModeActive || !_duplexMode) return;
    _lastMicrophoneFrameAt = DateTime.now();
    client.sendAudio(_bargeInEchoGate.filterMicrophone(bytes));
  }

  void _startMicrophoneWatchdog() {
    _microphoneWatchdog?.cancel();
    _lastMicrophoneFrameAt = DateTime.now();
    _microphoneWatchdog = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_disposed || !_duplexMode || !_voiceModeActive || _manualStop) return;
      final last = _lastMicrophoneFrameAt;
      if (last != null &&
          DateTime.now().difference(last) < const Duration(seconds: 4)) {
        return;
      }
      _microphoneWatchdog?.cancel();
      phase = AppVoicePhase.connecting;
      message = '麥克風沒有傳回音訊，正在恢復…';
      notifyListeners();
      _scheduleReconnect();
    });
  }

  Future<void> _reconnectVoiceMode() async {
    if (_reconnecting ||
        _manualStop ||
        !_voiceModeActive ||
        !expanded ||
        _disposed) {
      return;
    }
    _reconnecting = true;
    phase = AppVoicePhase.connecting;
    message = '語音連線恢復中…';
    notifyListeners();
    try {
      await speech.stopAll();
      await client.close();
      _duplexMode = false;
      await _beginListening();
    } finally {
      _reconnecting = false;
      if (_voiceModeActive &&
          !microphoneActive &&
          phase != AppVoicePhase.failed) {
        _scheduleReconnect();
      }
    }
  }

  void _handleEvent(AppVoiceEvent event) {
    if (_disposed ||
        (_manualStop && !_voiceModeActive && event.type != 'closed')) {
      return;
    }
    switch (event.type) {
      case 'assistant_reply':
        _resumeListeningTimer?.cancel();
        final suppliedId = event.data['response_id']?.toString() ?? '';
        final responseId = suppliedId.isEmpty
            ? 'legacy-${DateTime.now().microsecondsSinceEpoch}'
            : suppliedId;
        if (!_seenResponseIds.add(responseId)) return;
        if (_pendingResponseId != null) unawaited(speech.stopPlayback());
        _pendingResponseId = responseId;
        _pendingAssistantText = event.text;
        _userTranscriptId = null;
        _recordConversation(responseId, false, event.text);
        _bargeInActive = false;
        _bargeInInterrupted = false;
        _closeAfterResponse = event.data['code'] == 'voice_mode_closed';
        if (<String>{
          'cancelled',
          'confirmation_expired',
          'stale_confirmation',
          'voice_mode_closed',
        }.contains(event.data['code'])) {
          _pendingConfirmationPhrase = null;
        }
        if (_closeAfterResponse) _voiceModeActive = false;
        message = event.text.isEmpty ? '阿月正在回答…' : event.text;
        phase = AppVoicePhase.speaking;
        notifyListeners();
        _armAudioResponseTimeout(responseId);
      case 'audio':
        final suppliedId = event.data['response_id']?.toString() ?? '';
        final responseId = suppliedId.isEmpty ? _pendingResponseId : suppliedId;
        if (responseId == null ||
            responseId != _pendingResponseId ||
            !_playedResponseIds.add(responseId)) {
          return;
        }
        _audioResponseTimeoutTimer?.cancel();
        try {
          final audio = AppVoiceAudio.fromJson(event.data);
          unawaited(_playGemini(audio, responseId));
        } catch (_) {
          unawaited(_finishResponse(responseId, audioUnavailable: true));
        }
      case 'audio_chunk':
        final responseId = event.data['response_id']?.toString() ?? '';
        if (responseId.isEmpty || responseId != _pendingResponseId) return;
        try {
          final bytes = base64Decode(event.data['base64']?.toString() ?? '');
          if (bytes.isEmpty) return;
          _armAudioResponseTimeout(responseId);
          final first = _playedResponseIds.add(responseId);
          if (first && _duplexMode) _bargeInEchoGate.beginPlayback();
          if (_duplexMode) {
            _bargeInEchoGate.addPlaybackReference(bytes);
          }
          _liveAudioQueue = _liveAudioQueue
              .then((_) async {
                if (_disposed || responseId != _pendingResponseId) return;
                if (first) await speech.startLivePcm();
                await speech.addLivePcm(bytes);
                if (first && !_duplexMode) await _startBargeIn(responseId);
              })
              .catchError((Object _) {
                if (responseId == _pendingResponseId) {
                  unawaited(
                    _finishResponse(responseId, audioUnavailable: true),
                  );
                }
              });
        } catch (_) {
          unawaited(_finishResponse(responseId, audioUnavailable: true));
        }
      case 'audio_complete':
        final responseId = event.data['response_id']?.toString() ?? '';
        if (responseId.isEmpty || responseId != _pendingResponseId) return;
        _audioResponseTimeoutTimer?.cancel();
        _liveAudioQueue = _liveAudioQueue
            .then((_) async {
              if (_disposed || responseId != _pendingResponseId) return;
              await speech.finishLivePcm();
              _bargeInEchoGate.endPlayback();
              _bargeInActive = false;
              if (!_duplexMode) await speech.stopListening();
              await _finishResponse(responseId);
            })
            .catchError((Object _) {
              unawaited(_finishResponse(responseId, audioUnavailable: true));
            });
      case 'audio_interrupted':
        final responseId = event.data['response_id']?.toString() ?? '';
        if (responseId.isNotEmpty && responseId == _pendingResponseId) {
          unawaited(_handleAudioInterrupted(responseId));
        }
      case 'audio_unavailable':
        final suppliedId = event.data['response_id']?.toString() ?? '';
        final responseId = suppliedId.isEmpty ? _pendingResponseId : suppliedId;
        if (responseId != null && responseId == _pendingResponseId) {
          unawaited(_finishResponse(responseId, audioUnavailable: true));
        }
      case 'action_proposal':
        final action = AppVoiceAction.fromJson(event.data);
        if (_shouldSuppressChoiceAction(action)) {
          client.sendActionResult(
            action.actionId,
            const AppVoiceActionResult.success('畫面上的確認按鈕已由口頭操作處理，沒有傳送新的聊天訊息。'),
          );
          return;
        }
        _pendingConfirmationPhrase = null;
        _pendingConfirmationId = null;
        unawaited(_execute(action));
      case 'confirmation_required':
        _pendingConfirmationPhrase = event.data['phrase']?.toString();
        _pendingConfirmationId = event.data['confirmation_id']?.toString();
        if (!_duplexMode && phase != AppVoicePhase.speaking) {
          phase = AppVoicePhase.idle;
          notifyListeners();
          _scheduleListeningResume();
        }
      case 'assistant_transcript':
        final responseId = event.data['response_id']?.toString() ?? '';
        if (responseId == _pendingResponseId && event.text.trim().isNotEmpty) {
          message = event.text.trim();
          _pendingAssistantText = message;
          _recordConversation(responseId, false, event.text);
          notifyListeners();
        }
      case 'user_transcript':
        transcript = event.text.trim();
        if (transcript.isNotEmpty) {
          _userTranscriptId ??= 'user-${++_userTranscriptSequence}';
          _recordConversation(_userTranscriptId!, true, transcript);
          if (event.data['final'] == true &&
              isAppVoiceCloseCommand(transcript)) {
            message = '好，我先休息。';
            notifyListeners();
            unawaited(stopAndCollapse());
            return;
          }
          final visibleAction = event.data['final'] == true
              ? appVoiceVisibleChoiceAction(transcript)
              : null;
          if (_pendingConfirmationId == null &&
              visibleAction != null &&
              AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice) {
            unawaited(_activateVisibleChoice(visibleAction));
            return;
          }
          _serverHearing = true;
          if (event.data['final'] == true && phase != AppVoicePhase.speaking) {
            phase = AppVoicePhase.processing;
            message = '已聽到，阿月正在理解…';
          }
          notifyListeners();
        }
      case 'microphone_state':
        final state = event.data['state']?.toString() ?? '';
        _serverHearing = state == 'speech_started';
        if (_serverHearing) {
          _userTranscriptId = null;
          phase = AppVoicePhase.listening;
          message = '已聽到你開口，請繼續說';
        } else if (_duplexMode && _pendingResponseId == null) {
          phase = AppVoicePhase.processing;
          message = '已聽到，阿月正在理解…';
        }
        notifyListeners();
      case 'state':
        final state = event.data['state']?.toString() ?? '';
        if (state == 'duplex_ready') {
          _duplexMode = true;
          _reconnectAttempts = 0;
          if (speech.listening) {
            phase = AppVoicePhase.listening;
            message = '麥克風已開啟，請直接說話';
          }
        } else if (state == 'reconnecting' || state == 'session_expired') {
          phase = AppVoicePhase.connecting;
          message = '語音連線恢復中…';
          if (state == 'session_expired') _scheduleReconnect();
        } else if (state == 'close_requested') {
          unawaited(stopAndCollapse());
        }
        notifyListeners();
      case 'error':
        _pendingConfirmationPhrase = null;
        _pendingConfirmationId = null;
        _resumeListeningTimer?.cancel();
        _audioResponseTimeoutTimer?.cancel();
        final code = event.data['code']?.toString() ?? '';
        if (_duplexMode &&
            <String>{
              'gemini_live_disconnected',
              'gemini_live_connect_failed',
              'websocket_error',
            }.contains(code)) {
          phase = AppVoicePhase.connecting;
          message = '語音連線中斷，正在恢復…';
          _scheduleReconnect();
        } else {
          phase = AppVoicePhase.failed;
          message = _errorMessage(code);
        }
        notifyListeners();
      case 'closed':
        _pendingConfirmationPhrase = null;
        _pendingConfirmationId = null;
        _resumeListeningTimer?.cancel();
        if (!_manualStop && _voiceModeActive && expanded) {
          phase = AppVoicePhase.connecting;
          message = '語音連線中斷，正在恢復…';
          _scheduleReconnect();
        } else if (phase != AppVoicePhase.failed &&
            phase != AppVoicePhase.speaking) {
          phase = AppVoicePhase.idle;
        }
        notifyListeners();
    }
  }

  Future<void> _execute(AppVoiceAction action) async {
    if (action.actionId.isEmpty || !_executedActionIds.add(action.actionId)) {
      return;
    }
    phase = AppVoicePhase.processing;
    notifyListeners();
    final executor = _executor ??= AppVoiceActionExecutor(navigatorKey);
    final result = await executor.execute(action);
    client.sendActionResult(action.actionId, result);
  }

  Future<void> _playGemini(AppVoiceAudio audio, String responseId) async {
    try {
      await speech.playGemini(audio.bytes);
    } finally {
      await _finishResponse(responseId);
    }
  }

  bool _shouldSuppressChoiceAction(AppVoiceAction action) {
    final until = _suppressChoiceActionsUntil;
    final active =
        _visibleChoiceActivationInFlight ||
        (until != null && DateTime.now().isBefore(until));
    if (!active) return false;
    return const <String>{
      'ui.choice.activate',
      'match.ayue_query',
      'ayue.public_query',
      'ayue.private_query',
      'chat.request_send',
    }.contains(action.intent);
  }

  Future<void> _activateVisibleChoice(String action) async {
    if (_visibleChoiceActivationInFlight || _disposed) return;
    _visibleChoiceActivationInFlight = true;
    _suppressChoiceActionsUntil = DateTime.now().add(
      const Duration(seconds: 5),
    );
    phase = AppVoicePhase.processing;
    message = action == 'confirm' ? '正在按下確認…' : '正在按下取消…';
    notifyListeners();
    final result = await AppVoiceVisibleChoiceRegistry.instance.activate(
      action,
    );
    _visibleChoiceActivationInFlight = false;
    _suppressChoiceActionsUntil = DateTime.now().add(
      const Duration(seconds: 3),
    );
    if (_disposed) return;
    message = result.message;
    if (_pendingResponseId == null) {
      phase = _duplexMode ? AppVoicePhase.listening : AppVoicePhase.idle;
    }
    notifyListeners();
    if (!_duplexMode) _scheduleListeningResume();
  }

  void _armAudioResponseTimeout(String responseId) {
    _audioResponseTimeoutTimer?.cancel();
    _audioResponseTimeoutTimer = Timer(audioResponseInactivityTimeout, () {
      if (_pendingResponseId == responseId) {
        unawaited(_finishResponse(responseId, audioUnavailable: true));
      }
    });
  }

  Future<void> _startBargeIn(String responseId) async {
    if (_disposed || responseId != _pendingResponseId || _bargeInActive) return;
    _bargeInActive = true;
    final started = await speech.startBargeIn(
      onPartial: (value) => unawaited(_handleBargeIn(value, isFinal: false)),
      onFinal: (value) => unawaited(_handleBargeIn(value, isFinal: true)),
      onError: (_) {},
      onListeningEnded: () => unawaited(_restartBargeIn(responseId)),
    );
    if (!started) _bargeInActive = false;
  }

  Future<void> _restartBargeIn(String responseId) async {
    if (!_bargeInActive ||
        _bargeInInterrupted ||
        _disposed ||
        responseId != _pendingResponseId) {
      return;
    }
    _bargeInActive = false;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await _startBargeIn(responseId);
  }

  Future<void> _handleBargeIn(String value, {required bool isFinal}) async {
    if (!_bargeInActive || _disposed || value.trim().isEmpty) return;
    if (!_bargeInInterrupted &&
        isLikelyAppVoiceAssistantEcho(value, _pendingAssistantText)) {
      return;
    }
    if (!_bargeInInterrupted) {
      _bargeInInterrupted = true;
      _audioResponseTimeoutTimer?.cancel();
      client.sendInterrupt();
      await speech.stopPlayback();
      _pendingResponseId = null;
      phase = AppVoicePhase.listening;
      message = '我在聽，請繼續說';
    }
    transcript = value.trim();
    notifyListeners();
    if (isFinal) {
      _bargeInActive = false;
      _submittedForTurn = false;
      await _submitTranscript(transcript);
    }
  }

  Future<void> _handleAudioInterrupted(String responseId) async {
    if (responseId != _pendingResponseId) return;
    _audioResponseTimeoutTimer?.cancel();
    _pendingResponseId = null;
    _bargeInEchoGate.endPlayback();
    await speech.stopPlayback();
    if (_duplexMode) {
      _serverHearing = true;
      phase = AppVoicePhase.listening;
      message = '已聽到你打斷，請繼續說';
      notifyListeners();
      return;
    }
    if (_bargeInInterrupted) return;
    _bargeInActive = false;
    await speech.stopListening();
    phase = AppVoicePhase.idle;
    notifyListeners();
    _scheduleListeningResume();
  }

  Future<void> _finishResponse(
    String responseId, {
    bool audioUnavailable = false,
  }) async {
    if (_disposed || responseId != _pendingResponseId) return;
    _audioResponseTimeoutTimer?.cancel();
    _bargeInEchoGate.endPlayback();
    if (audioUnavailable) {
      if (_duplexMode) {
        await speech.stopPlayback();
      } else {
        await speech.stopAll();
      }
    }
    _pendingResponseId = null;
    _pendingAssistantText = '';
    _bargeInActive = false;
    _bargeInInterrupted = false;
    if (audioUnavailable) {
      message = '$message（Gemini 語音暫時無法播放）';
    }
    if (_closeAfterResponse) {
      await stopAndCollapse();
      return;
    }
    phase = _duplexMode ? AppVoicePhase.listening : AppVoicePhase.idle;
    if (_duplexMode) message = '麥克風已開啟，請直接說話';
    notifyListeners();
    if (!_duplexMode) _scheduleListeningResume();
  }

  String _errorMessage(String code) => switch (code) {
    'app_voice_concurrency_limit' => '目前使用人數較多，請稍後再試',
    'app_voice_rate_limit' => '今天的示範語音額度已用完',
    _ => '語音助理暫時無法使用',
  };

  Future<void> stopAndCollapse() async {
    _identityLoadGeneration++;
    _profileDisplayName = '';
    _profileOwnerId = null;
    _conversation.clear();
    assistantReply = '';
    _userTranscriptId = null;
    _manualStop = true;
    expanded = false;
    _voiceModeActive = false;
    _closeAfterResponse = false;
    _pendingResponseId = null;
    _pendingConfirmationPhrase = null;
    _pendingConfirmationId = null;
    _pendingAssistantText = '';
    _bargeInActive = false;
    _bargeInInterrupted = false;
    _duplexMode = false;
    _serverHearing = false;
    _reconnecting = false;
    _reconnectAttempts = 0;
    _visibleChoiceActivationInFlight = false;
    _suppressChoiceActionsUntil = null;
    _seenResponseIds.clear();
    _playedResponseIds.clear();
    _executor?.clearVoiceSessionState();
    _bargeInEchoGate.endPlayback();
    _fallbackStopTimer?.cancel();
    _audioResponseTimeoutTimer?.cancel();
    _resumeListeningTimer?.cancel();
    _reconnectTimer?.cancel();
    _microphoneWatchdog?.cancel();
    _wakeWordRestartTimer?.cancel();
    _wakeWordListening = false;
    _lastMicrophoneFrameAt = null;
    await speech.stopAll();
    await client.close();
    phase = AppVoicePhase.idle;
    transcript = '';
    message = '點一下阿月，就可以開始對話';
    if (!_disposed) notifyListeners();
    if (!_disposed) _syncWakeWord();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    AppSession.instance.removeListener(_sessionChanged);
    preferences.removeListener(_voicePreferencesChanged);
    DeviceLocationService.instance.removeListener(_featureStatusChanged);
    PushNotificationService.instance.removeListener(_featureStatusChanged);
    AppVoiceScopeRegistry.instance.removeListener(_scopeChanged);
    AppVoiceVisibleChoiceRegistry.instance.removeListener(
      _visibleChoiceChanged,
    );
    _fallbackStopTimer?.cancel();
    _audioResponseTimeoutTimer?.cancel();
    _resumeListeningTimer?.cancel();
    _reconnectTimer?.cancel();
    _microphoneWatchdog?.cancel();
    _wakeWordRestartTimer?.cancel();
    unawaited(_events.cancel());
    unawaited(speech.dispose());
    unawaited(client.dispose());
    super.dispose();
  }
}
