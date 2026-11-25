import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/app_voice/app_voice_client.dart';
import 'package:dating_app/services/app_voice/app_voice_action_executor.dart';
import 'package:dating_app/services/app_voice/app_voice_draft.dart';
import 'package:dating_app/services/app_voice/app_voice_coordinator.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_platform.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/theme/app_typography.dart';
import 'package:dating_app/services/app_voice/app_voice_speech.dart';
import 'package:dating_app/services/app_voice/app_voice_visible_choice_registry.dart';
import 'package:dating_app/widgets/app_voice_assistant_overlay.dart';
import 'package:dating_app/pages/create_post_page.dart';
import 'package:dating_app/pages/settings_page.dart';
import 'package:dating_app/pages/voice_assistant_settings_page.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeClient implements AppVoiceClient {
  final StreamController<AppVoiceEvent> controller =
      StreamController<AppVoiceEvent>.broadcast();
  bool _connected = false;
  final List<String> utterances = <String>[];
  final List<Uint8List> audioFrames = <Uint8List>[];
  final List<Map<String, String>> confirmationResponses =
      <Map<String, String>>[];
  final List<(String, AppVoiceActionResult)> actionResults =
      <(String, AppVoiceActionResult)>[];
  int interruptCount = 0;
  int connectCount = 0;
  int closeCount = 0;
  String? lastInputMode;
  String? lastOutputMode;
  final List<String> scriptLines = <String>[];
  bool liveAudio = false;
  bool fullDuplex = false;
  bool structuredConfirmation = false;
  bool taskSupport = false;
  int advertisedProtocolVersion = 3;
  final List<(String, int?)> taskCancellations = <(String, int?)>[];
  final List<(String, String, int?, Map<String, dynamic>?)> taskInteractions =
      <(String, String, int?, Map<String, dynamic>?)>[];
  AppVoicePageContext? lastContext;

  @override
  bool get connected => _connected;

  @override
  String get consentVersion => 'demo-free-gemini-live-v2';

  @override
  bool get supportsLiveAudio => liveAudio;

  @override
  bool get supportsFullDuplex => fullDuplex;

  @override
  bool get supportsStructuredConfirmation => structuredConfirmation;

  @override
  int get protocolVersion => advertisedProtocolVersion;

  @override
  bool get supportsTasks => taskSupport;

  @override
  Stream<AppVoiceEvent> get events => controller.stream;

  @override
  Future<void> prepare() async {}

  @override
  Future<void> connect({
    required String userId,
    required AppVoicePageContext context,
    required String inputMode,
    required String outputMode,
    List<String>? scriptLines,
    bool resumeVoice = false,
    List<Map<String, String>>? recentTurns,
  }) async {
    connectCount++;
    lastContext = context;
    lastInputMode = inputMode;
    lastOutputMode = outputMode;
    _connected = true;
  }

  @override
  Future<void> close() async {
    closeCount++;
    _connected = false;
  }

  void disconnect() {
    _connected = false;
    controller.add(const AppVoiceEvent('closed'));
  }

  @override
  Future<void> dispose() async => controller.close();

  @override
  void endAudio() {}

  @override
  void sendActionResult(String actionId, AppVoiceActionResult result) =>
      actionResults.add((actionId, result));

  @override
  void sendTaskCancel(String taskRef, {int? expectedRevision}) =>
      taskCancellations.add((taskRef, expectedRevision));

  @override
  void sendTaskInteraction(
    String action,
    String taskRef, {
    int? expectedRevision,
    Map<String, dynamic>? values,
  }) => taskInteractions.add((action, taskRef, expectedRevision, values));

  @override
  void sendAudio(Uint8List bytes) => audioFrames.add(Uint8List.fromList(bytes));

  @override
  void sendUtterance(String text) => utterances.add(text);

  @override
  void sendInterrupt() => interruptCount++;

  @override
  void sendScriptLine(String text) {
    scriptLines.add(text);
  }

  @override
  void sendConfirmationResponse({
    required String confirmationId,
    required String spokenPhrase,
  }) {
    confirmationResponses.add(<String, String>{
      'confirmation_id': confirmationId,
      'spoken_phrase': spokenPhrase,
    });
  }

  @override
  void updateContext(AppVoicePageContext context) => lastContext = context;
}

class _DelayedVoiceExecutor extends AppVoiceActionExecutor {
  _DelayedVoiceExecutor() : super(GlobalKey<NavigatorState>());
  final result = Completer<AppVoiceActionResult>();
  int calls = 0;
  @override
  Future<AppVoiceActionResult> execute(AppVoiceAction action) {
    calls++;
    return result.future;
  }
}

class _BlockingConnectClient extends _FakeClient {
  final Completer<void> connectEntered = Completer<void>();
  final Completer<void> allowConnect = Completer<void>();
  final Completer<void> lateCloseCompleted = Completer<void>();

  @override
  Future<void> connect({
    required String userId,
    required AppVoicePageContext context,
    required String inputMode,
    required String outputMode,
    List<String>? scriptLines,
    bool resumeVoice = false,
    List<Map<String, String>>? recentTurns,
  }) async {
    connectCount++;
    lastContext = context;
    lastInputMode = inputMode;
    lastOutputMode = outputMode;
    if (!connectEntered.isCompleted) connectEntered.complete();
    await allowConnect.future;
    _connected = true;
  }

  @override
  Future<void> close() async {
    await super.close();
    if (allowConnect.isCompleted && !lateCloseCompleted.isCompleted) {
      lateCloseCompleted.complete();
    }
  }
}

class _Scope implements AppVoicePageScope {
  final String name;
  _Scope(this.name);

  @override
  AppVoicePageContext get voiceContext => AppVoicePageContext(scope: name);

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    return const AppVoiceActionResult.success('ok');
  }
}

class _FakeSpeech implements AppVoiceSpeechDriver {
  int startCount = 0;
  int wakeStartCount = 0;
  int onDeviceStartCount = 0;
  int playCount = 0;
  int stopPlaybackCount = 0;
  int liveStartCount = 0;
  int liveFinishCount = 0;
  int bargeInStartCount = 0;
  final List<Uint8List> liveChunks = <Uint8List>[];
  bool livePcm = false;
  bool duplexInput = false;
  bool _listening = false;
  bool _usingFallback = false;
  ValueChanged<String>? _onFinal;
  ValueChanged<String>? _bargePartial;
  ValueChanged<String>? _bargeFinal;
  ValueChanged<Uint8List>? _duplexAudio;

  @override
  bool get listening => _listening || _usingFallback;

  @override
  bool get usingFallback => _usingFallback;

  @override
  bool get supportsLivePcm => livePcm;

  @override
  bool get supportsDuplexInput => duplexInput;

  @override
  bool get usingDuplex => _usingDuplex;

  bool _usingDuplex = false;

  @override
  Future<bool> startWakeWord({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  }) async {
    startCount++;
    wakeStartCount++;
    _listening = true;
    _onFinal = onFinal;
    return true;
  }

  @override
  Future<bool> startOnDevice({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  }) async {
    startCount++;
    onDeviceStartCount++;
    _listening = true;
    _onFinal = onFinal;
    return true;
  }

  void finish(String text) {
    _listening = false;
    _onFinal?.call(text);
  }

  @override
  Future<bool> startGeminiFallback({
    required ValueChanged<Uint8List> onAudio,
    VoidCallback? onSpeechEnd,
  }) async {
    _usingFallback = true;
    return true;
  }

  @override
  Future<bool> startBargeIn({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  }) async {
    bargeInStartCount++;
    _listening = true;
    _bargePartial = onPartial;
    _bargeFinal = onFinal;
    return true;
  }

  @override
  Future<bool> startLiveDuplex({
    required ValueChanged<Uint8List> onAudio,
    ValueChanged<bool>? onCaptureState,
  }) async {
    if (!duplexInput) return false;
    _usingDuplex = true;
    _listening = true;
    _duplexAudio = onAudio;
    onCaptureState?.call(true);
    return true;
  }

  void sendDuplexAudio(Uint8List bytes) => _duplexAudio?.call(bytes);

  void bargePartial(String text) => _bargePartial?.call(text);
  void bargeFinal(String text) {
    _listening = false;
    _bargeFinal?.call(text);
  }

  @override
  Future<void> stopListening() async {
    _listening = false;
    _usingFallback = false;
    _usingDuplex = false;
  }

  @override
  Future<void> playGemini(Uint8List bytes) async {
    playCount++;
    _listening = false;
  }

  @override
  Future<void> startLivePcm({int sampleRate = 24000}) async {
    liveStartCount++;
  }

  @override
  Future<void> addLivePcm(Uint8List bytes) async => liveChunks.add(bytes);

  @override
  Future<void> finishLivePcm() async => liveFinishCount++;

  @override
  Future<void> stopPlayback() async => stopPlaybackCount++;

  @override
  Future<void> dispose() async {}

  @override
  Future<void> stopAll() async {
    _listening = false;
    _usingFallback = false;
    _usingDuplex = false;
  }
}

Uint8List _pcm16(int sample, Duration duration) {
  const sampleRate = 16000;
  final sampleCount = sampleRate * duration.inMilliseconds ~/ 1000;
  final data = ByteData(sampleCount * 2);
  for (var index = 0; index < sampleCount; index++) {
    data.setInt16(index * 2, sample, Endian.little);
  }
  return data.buffer.asUint8List();
}

Uint8List _pcmPattern(List<int> pattern, {int repeats = 80}) {
  final data = ByteData(pattern.length * repeats * 2);
  var index = 0;
  for (var repeat = 0; repeat < repeats; repeat++) {
    for (final sample in pattern) {
      data.setInt16(index * 2, sample, Endian.little);
      index++;
    }
  }
  return data.buffer.asUint8List();
}

Uint8List _pcmWav({int sampleRate = 24000, int durationMs = 1000}) {
  final audioBytes = sampleRate * 2 * durationMs ~/ 1000;
  final bytes = Uint8List(44 + audioBytes);
  final data = ByteData.sublistView(bytes);
  void text(int offset, String value) {
    for (var index = 0; index < value.length; index++) {
      bytes[offset + index] = value.codeUnitAt(index);
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + audioBytes, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, audioBytes, Endian.little);
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory identityTestDirectory;
  setUpAll(() async {
    identityTestDirectory = await Directory.systemTemp.createTemp(
      'voice-identity-test-',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => identityTestDirectory.path,
        );
  });
  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await identityTestDirectory.delete(recursive: true);
  });
  test(
    'greeting uses profile nickname and never the account login name',
    () async {
      SharedPreferences.setMockInitialValues({
        'app_voice_consent_demo-free-gemini-live-v2': true,
      });
      final previousUser = AppSession.instance.user;
      final previousReady = AppSession.instance.profileReady;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = {r'$id': 'nickname-owner', 'name': 'a'};
      AppSession.instance.profileReady = true;
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.profileReady = previousReady;
        AppSession.instance.mode = previousMode;
      });
      final client = _FakeClient();
      var fail = false;
      final coordinator = AppVoiceCoordinator(
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: _FakeSpeech(),
        profileNameLoader: (id) async {
          expect(id, 'nickname-owner');
          if (fail) throw StateError('profile temporarily unavailable');
          return 'candy';
        },
      );
      addTearDown(coordinator.dispose);
      await coordinator.toggle();
      expect(client.lastContext!.voiceConfig['self_name'], 'candy');
      await coordinator.stopAndCollapse();
      fail = true;
      await coordinator.toggle();
      expect(client.lastContext!.voiceConfig.containsKey('self_name'), isFalse);
    },
  );

  test('first voice session sends the persisted response language', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app_voice_consent_demo-free-gemini-live-v2': true,
      'app_voice_response_language_v1': 'en-US',
    });
    final previousUser = AppSession.instance.user;
    final previousReady = AppSession.instance.profileReady;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = <String, dynamic>{r'$id': 'language-owner'};
    AppSession.instance.profileReady = true;
    AppSession.instance.mode = SessionMode.online;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.profileReady = previousReady;
      AppSession.instance.mode = previousMode;
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    final client = _FakeClient();
    final coordinator = AppVoiceCoordinator(
      navigatorKey: GlobalKey<NavigatorState>(),
      client: client,
      speech: _FakeSpeech(),
      preferences: preferences,
    );
    addTearDown(coordinator.dispose);

    await coordinator.toggle();

    expect(client.lastContext?.voiceConfig['response_language'], 'en-US');
  });

  test(
    'stopping while nickname is loading cannot open a late voice session',
    () async {
      SharedPreferences.setMockInitialValues({
        'app_voice_consent_demo-free-gemini-live-v2': true,
      });
      final previousUser = AppSession.instance.user;
      final previousReady = AppSession.instance.profileReady;
      AppSession.instance.user = {r'$id': 'late-owner', 'name': 'a'};
      AppSession.instance.profileReady = true;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.profileReady = previousReady;
      });
      final result = Completer<String>();
      final loading = Completer<void>();
      final client = _FakeClient();
      final coordinator = AppVoiceCoordinator(
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: _FakeSpeech(),
        profileNameLoader: (_) {
          loading.complete();
          return result.future;
        },
      );
      addTearDown(coordinator.dispose);
      final starting = coordinator.toggle();
      await loading.future;
      await coordinator.stopAndCollapse();
      result.complete('candy');
      await starting;
      expect(client.connectCount, 0);
      expect(coordinator.voiceModeActive, isFalse);
    },
  );

  test('stopping while socket connects closes the late session', () async {
    SharedPreferences.setMockInitialValues({
      'app_voice_consent_demo-free-gemini-live-v2': true,
    });
    final previousUser = AppSession.instance.user;
    final previousReady = AppSession.instance.profileReady;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = {r'$id': 'late-connect-owner', 'name': 'a'};
    AppSession.instance.profileReady = true;
    AppSession.instance.mode = SessionMode.online;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.profileReady = previousReady;
      AppSession.instance.mode = previousMode;
    });
    final client = _BlockingConnectClient();
    final speech = _FakeSpeech();
    final coordinator = AppVoiceCoordinator(
      navigatorKey: GlobalKey<NavigatorState>(),
      client: client,
      speech: speech,
      profileNameLoader: (_) async => 'candy',
    );
    addTearDown(coordinator.dispose);

    final starting = coordinator.toggle();
    await client.connectEntered.future;
    await coordinator.stopAndCollapse();
    client.allowConnect.complete();
    await starting;
    client.controller.add(
      const AppVoiceEvent('assistant_reply', <String, dynamic>{
        'response_id': 'late-reply',
        'text': '不應在背景出現',
      }),
    );
    client.controller.add(
      const AppVoiceEvent('state', <String, dynamic>{'state': 'duplex_ready'}),
    );
    await Future<void>.delayed(Duration.zero);

    expect(client.connected, isFalse);
    expect(client.closeCount, greaterThanOrEqualTo(2));
    expect(speech.startCount, 0);
    expect(coordinator.voiceModeActive, isFalse);
    expect(coordinator.expanded, isFalse);
    expect(coordinator.conversation, isEmpty);
    expect(coordinator.phase, AppVoicePhase.idle);
  });

  test(
    'input language preference persists separately from output language',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = AppVoicePreferences();
      await preferences.load();
      expect(preferences.inputLanguage, 'zh-en');
      await preferences.setInputLanguage('en-US');
      final restored = AppVoicePreferences();
      await restored.load();
      expect(restored.inputLanguage, 'en-US');
      expect(restored.recognitionLocale, 'en-US');
      expect(restored.responseLanguage, 'zh-TW');
      await restored.setInputLanguage('zh-TW');
      expect(restored.recognitionLocale, 'zh-TW');
    },
  );
  test('voice is enabled on native Android/iOS; wake word is Android-only', () {
    for (final platform in TargetPlatform.values) {
      expect(
        appVoicePlatformSupported(isWeb: true, platform: platform),
        isFalse,
      );
      expect(
        appVoicePlatformSupported(isWeb: false, platform: platform),
        platform == TargetPlatform.android || platform == TargetPlatform.iOS,
      );
      expect(
        appVoiceWakeWordSupported(isWeb: true, platform: platform),
        isFalse,
      );
      expect(
        appVoiceWakeWordSupported(isWeb: false, platform: platform),
        platform == TargetPlatform.android,
      );
    }
  });
  test('iOS Live voice registers PCM and status channels without wake word', () {
    final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    final voiceAudio = File('ios/Runner/AppVoiceAudio.swift').readAsStringSync();
    final pbxproj = File(
      'ios/Runner.xcodeproj/project.pbxproj',
    ).readAsStringSync();
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

    expect(appDelegate, contains('folks/app_voice_pcm'));
    expect(appDelegate, contains('folks/app_voice_status'));
    expect(appDelegate, isNot(contains('folks/app_voice_wake')));
    expect(voiceAudio, contains('AVAudioEngine'));
    expect(voiceAudio, contains('AVAudioPlayerNode'));
    expect(voiceAudio, contains('.voiceChat'));
    expect(voiceAudio, contains('requiresOnDeviceRecognition = true'));
    expect(pbxproj, contains('AppVoiceAudio.swift'));
    expect(infoPlist, contains('NSMicrophoneUsageDescription'));
    expect(infoPlist, contains('NSSpeechRecognitionUsageDescription'));
  });
  test('Android Live playback stays on the voice-call audio route', () {
    final source = File(
      'android/app/src/main/kotlin/com/misproject/dating_app/MainActivity.kt',
    ).readAsStringSync();

    expect(source, contains('AudioManager.STREAM_VOICE_CALL'));
    expect(source, contains('AudioAttributes.USAGE_VOICE_COMMUNICATION'));
    expect(source, contains('AudioManager.MODE_IN_COMMUNICATION'));
    expect(source, contains('setCommunicationDevice'));
    expect(source, contains('AudioDeviceInfo.TYPE_BUILTIN_SPEAKER'));
    expect(source, contains('audioManager.isSpeakerphoneOn = true'));
    expect(source, isNot(contains('AudioAttributes.USAGE_MEDIA')));
    expect(source, isNot(contains('AudioManager.STREAM_MUSIC')));
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, contains('android.permission.MODIFY_AUDIO_SETTINGS'));
  });

  test(
    'client accepts capability when demo-only restriction is disabled',
    () async {
      final client = AppVoiceSocketClient(
        httpClient: MockClient((request) async {
          expect(request.url.path, '/api/app-voice/capability');
          return http.Response(
            jsonEncode(<String, dynamic>{
              'enabled': true,
              'demo_only': false,
              'consent_version': 'demo-free-gemini-live-v2',
              'protocol_version': 4,
              'task_protocol_version': 1,
              'task_service': true,
              'authenticated_session_required': true,
              'gemini_live_audio': true,
              'full_duplex_live': true,
              'structured_confirmation': true,
            }),
            200,
          );
        }),
      );
      addTearDown(client.dispose);

      await client.prepare();

      expect(client.consentVersion, 'demo-free-gemini-live-v2');
      expect(client.supportsLiveAudio, isTrue);
      expect(client.supportsFullDuplex, isTrue);
      expect(client.supportsStructuredConfirmation, isTrue);
      expect(client.protocolVersion, 4);
      expect(client.supportsTasks, isTrue);
    },
  );

  test('protocol v4 task snapshot REST is JWT scoped and parsed', () async {
    http.Request? taskRequest;
    final client = AppVoiceSocketClient(
      jwtProvider: () async => 'task-jwt',
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/app-voice/capability') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'enabled': true,
              'protocol_version': 4,
              'task_protocol_version': 1,
              'task_service': true,
              'authenticated_session_required': true,
            }),
            200,
          );
        }
        taskRequest = request;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'task_protocol_version': 1,
              'tasks': <Map<String, dynamic>>[
                <String, dynamic>{
                  'task_ref': 'task_rest',
                  'batch_ref': 'batch_rest',
                  'title': '查詢天氣',
                  'capability_id': 'weather.query',
                  'status': 'running',
                  'stage': 'weather_lookup',
                  'progress_percent': 140,
                  'revision': 3,
                  'cancellable': true,
                },
              ],
            }),
          ),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      }),
    );
    addTearDown(client.dispose);

    await client.prepare();
    final tasks = await client.loadTasks();

    expect(taskRequest?.url.path, '/api/app-voice/tasks');
    expect(taskRequest?.headers['authorization'], 'Bearer task-jwt');
    expect(tasks.single.taskRef, 'task_rest');
    expect(tasks.single.progressPercent, 100);
    expect(tasks.single.revision, 3);
  });

  testWidgets('voice consent dialog is compact and grouped by purpose', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final previousUser = AppSession.instance.user;
    final previousReady = AppSession.instance.profileReady;
    final previousMode = AppSession.instance.mode;
    final previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AppSession.instance.user = <String, dynamic>{r'$id': 'consent-owner'};
    AppSession.instance.profileReady = true;
    AppSession.instance.mode = SessionMode.online;
    final navigatorKey = GlobalKey<NavigatorState>();
    final coordinator = AppVoiceCoordinator(
      navigatorKey: navigatorKey,
      client: _FakeClient(),
      speech: _FakeSpeech(),
      profileNameLoader: (_) async => '測試者',
    );
    addTearDown(() {
      coordinator.dispose();
      AppSession.instance.user = previousUser;
      AppSession.instance.profileReady = previousReady;
      AppSession.instance.mode = previousMode;
      debugDefaultTargetPlatformOverride = previousPlatform;
    });
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: SizedBox.shrink()),
      ),
    );

    final starting = coordinator.toggle();
    await tester.pumpAndSettle();

    expect(find.text('開啟阿月語音助理'), findsOneWidget);
    expect(find.byKey(const Key('app_voice_consent_audio')), findsOneWidget);
    expect(find.byKey(const Key('app_voice_consent_summary')), findsOneWidget);
    expect(find.byKey(const Key('app_voice_consent_notice')), findsOneWidget);
    const summary = '系統只保存精簡的文字摘要，讓下次對話更連貫；不保存原始錄音。';
    final summaryText = tester.widget<Text>(find.text(summary));
    expect(summaryText.style?.fontSize, AppFontSize.small);
    expect(find.textContaining('Ollama DeepSeek'), findsNothing);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await starting;
    debugDefaultTargetPlatformOverride = previousPlatform;
  });

  test('memory-enabled session sends a fresh Appwrite JWT', () async {
    var jwtCalls = 0;
    http.Request? sessionRequest;
    final client = AppVoiceSocketClient(
      jwtProvider: () async {
        jwtCalls++;
        return 'appwrite-jwt';
      },
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/app-voice/capability') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'enabled': true,
              'demo_only': false,
              'consent_version': 'memory-v1',
              'protocol_version': 4,
              'task_protocol_version': 1,
              'authenticated_session_required': true,
              'gemini_live_audio': true,
              'full_duplex_live': true,
              'structured_confirmation': true,
              'session_memory': true,
            }),
            200,
          );
        }
        sessionRequest = request;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'ticket': 'ticket',
            'websocket_url': 'https://invalid.example/socket',
          }),
          200,
        );
      }),
    );
    addTearDown(client.dispose);

    await expectLater(
      client.connect(
        userId: 'owner',
        context: const AppVoicePageContext(),
        inputMode: 'gemini_live_audio',
        outputMode: 'gemini_live_duplex',
      ),
      throwsA(isA<StateError>()),
    );

    expect(jwtCalls, 1);
    expect(sessionRequest?.headers['authorization'], 'Bearer appwrite-jwt');
    expect(jsonDecode(sessionRequest!.body)['user_id'], 'owner');
    expect(jsonDecode(sessionRequest!.body)['client_protocol_version'], 4);
  });

  test('scope registry restores the previous page scope', () {
    final first = _Scope('profile');
    final second = _Scope('post');
    AppVoiceScopeRegistry.instance.register(first);
    AppVoiceScopeRegistry.instance.register(second);
    expect(AppVoiceScopeRegistry.instance.context.scope, 'post');

    AppVoiceScopeRegistry.instance.unregister(second);
    expect(AppVoiceScopeRegistry.instance.context.scope, 'profile');
    AppVoiceScopeRegistry.instance.unregister(first);
    expect(AppVoiceScopeRegistry.instance.context.scope, 'global');
  });

  test('Gemini fallback VAD ends a turn after speech and silence', () {
    final detector = Pcm16SpeechEndDetector(
      speechRmsThreshold: 100,
      trailingSilence: const Duration(milliseconds: 900),
    );

    expect(
      detector.add(_pcm16(1500, const Duration(milliseconds: 200))),
      isFalse,
    );
    expect(detector.add(_pcm16(0, const Duration(milliseconds: 800))), isFalse);
    expect(detector.add(_pcm16(0, const Duration(milliseconds: 120))), isTrue);
  });

  test('duplex PCM chunker emits exact 40ms frames', () {
    final chunker = Pcm16LiveChunker();
    expect(chunker.add(Uint8List(600)), isEmpty);
    final first = chunker.add(Uint8List(1000)).toList();
    expect(first, hasLength(1));
    expect(first.single, hasLength(1280));
    final second = chunker.add(Uint8List(960)).toList();
    expect(second, hasLength(1));
    expect(second.single, hasLength(1280));
  });

  test('playback echo is muted but sustained nearby speech can interrupt', () {
    final gate = Pcm16BargeInEchoGate(
      calibrationFrames: 2,
      requiredLoudFrames: 2,
      minimumInterruptRms: 500,
      echoMultiplier: 1.5,
    )..beginPlayback();
    final echo = _pcm16(1000, const Duration(milliseconds: 40));
    final user = _pcm16(4000, const Duration(milliseconds: 40));

    expect(gate.filterMicrophone(echo).every((byte) => byte == 0), isTrue);
    expect(gate.filterMicrophone(echo).every((byte) => byte == 0), isTrue);
    expect(gate.filterMicrophone(echo).every((byte) => byte == 0), isTrue);
    expect(gate.filterMicrophone(user).every((byte) => byte == 0), isTrue);
    expect(gate.filterMicrophone(user), orderedEquals(user));
    expect(gate.bargeInDetected, isTrue);

    gate.endPlayback();
    expect(gate.filterMicrophone(echo), same(echo));
  });

  test('playback reference correlation suppresses delayed self audio', () {
    final gate = Pcm16BargeInEchoGate(
      calibrationFrames: 0,
      minimumInterruptRms: 500,
    )..beginPlayback();
    final rendered = _pcmPattern(<int>[-4200, -700, 3500, 900, 2600, -1800]);
    gate.addPlaybackReference(rendered, sampleRate: 16000);

    final filtered = gate.filterMicrophone(rendered);
    expect(filtered.every((byte) => byte == 0), isTrue);
    expect(gate.bargeInDetected, isFalse);
  });

  test('default echo gate ignores short loud bursts before interrupting', () {
    final gate = Pcm16BargeInEchoGate()..beginPlayback();
    final echo = _pcm16(900, const Duration(milliseconds: 40));
    final nearbySpeech = _pcm16(6000, const Duration(milliseconds: 40));
    for (var index = 0; index < 11; index++) {
      gate.filterMicrophone(echo);
    }
    for (var index = 0; index < 5; index++) {
      expect(
        gate.filterMicrophone(nearbySpeech).every((byte) => byte == 0),
        isTrue,
      );
    }
    expect(gate.filterMicrophone(nearbySpeech), orderedEquals(nearbySpeech));
    expect(gate.bargeInDetected, isTrue);
  });

  test('spoken close command is distinct and punctuation tolerant', () {
    expect(isAppVoiceCloseCommand('關閉語音模式'), isTrue);
    expect(isAppVoiceCloseCommand('關閉語音助理！'), isTrue);
    expect(isAppVoiceCloseCommand('你休息一下'), isTrue);
    expect(isAppVoiceCloseCommand('先不要聽'), isTrue);
    expect(isAppVoiceCloseCommand('安靜一下'), isTrue);
    expect(isAppVoiceCloseCommand('stop listening'), isTrue);
    expect(isAppVoiceCloseCommand('取消目前操作'), isFalse);
  });

  test('confirmation variants become the exact pending phrase safely', () {
    const expected = '確認關閉訊息通知';
    expect(canonicalizeAppVoiceConfirmation('確定關閉通知', expected), expected);
    expect(canonicalizeAppVoiceConfirmation('確認關閉訊息通知。', expected), expected);
    expect(canonicalizeAppVoiceConfirmation('確認', expected), expected);
    expect(canonicalizeAppVoiceConfirmation('同意', expected), expected);
    expect(canonicalizeAppVoiceConfirmation('confirm', expected), expected);
    expect(canonicalizeAppVoiceConfirmation('關閉訊息通知', expected), '關閉訊息通知');
  });

  test('matching start confirmation accepts natural permission safely', () {
    const expected = '確認開始配對';
    for (final phrase in <String>[
      '開始',
      '開始吧',
      '可以',
      '可以開始了',
      '好喔',
      '好，那就開始吧',
      '嗯，可以開始',
      '對，可以開始',
      '幫我開始配對',
      '來吧',
      '繼續',
      'start',
      'go ahead',
    ]) {
      expect(
        canonicalizeAppVoiceConfirmation(phrase, expected),
        expected,
        reason: phrase,
      );
    }
    for (final phrase in <String>[
      '不要開始',
      '先不要',
      '取消',
      '還沒開始',
      '等一下',
      '我不想開始',
    ]) {
      expect(
        canonicalizeAppVoiceConfirmation(phrase, expected),
        isNot(expected),
        reason: phrase,
      );
    }
    expect(canonicalizeAppVoiceConfirmation('開始', '確認發布'), '開始');
  });

  test('confirmation event exposes the complete prompt immediately', () async {
    final client = _FakeClient();
    final coordinator = AppVoiceCoordinator(
      navigatorKey: GlobalKey<NavigatorState>(),
      client: client,
      speech: _FakeSpeech(),
    );
    addTearDown(coordinator.dispose);

    client.controller.add(
      const AppVoiceEvent('confirmation_required', <String, dynamic>{
        'confirmation_id': 'confirmation-1',
        'phrase': '確認修改行程',
        'spoken_prompt': '如果要繼續，請說「確認」。',
      }),
    );
    await Future<void>.delayed(Duration.zero);

    expect(coordinator.message, '如果要繼續，請說「確認」。');
    expect(coordinator.conversation.last.text, '如果要繼續，請說「確認」。');
  });

  test(
    'matching confirmation fallback teaches the short start phrase',
    () async {
      final client = _FakeClient();
      final coordinator = AppVoiceCoordinator(
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: _FakeSpeech(),
      );
      addTearDown(coordinator.dispose);

      client.controller.add(
        const AppVoiceEvent('confirmation_required', <String, dynamic>{
          'confirmation_id': 'matching-confirmation',
          'phrase': '確認開始配對',
        }),
      );
      await Future<void>.delayed(Duration.zero);

      expect(coordinator.message, '要開始配對的話，說「開始」或「可以開始」。');
    },
  );

  test('assistant echo detection keeps a real interruption', () {
    expect(isLikelyAppVoiceAssistantEcho('我幫你關閉', '我幫你關閉訊息通知。'), isTrue);
    expect(isLikelyAppVoiceAssistantEcho('我帮你关闭消息通知', '我幫你關閉訊息通知。'), isTrue);
    expect(isLikelyAppVoiceAssistantEcho('等一下', '我幫你關閉訊息通知。'), isFalse);
  });

  test(
    'wake phrase accepts common Mandarin homophones but not plain names',
    () {
      for (final phrase in <String>['嘿！阿月！', '嗨 阿月', '嘿，阿岳', '黑阿悅', 'Hey 阿玥']) {
        expect(isAppVoiceWakePhrase(phrase), isTrue, reason: phrase);
      }
      expect(isAppVoiceWakePhrase('我今天和阿月去打球'), isFalse);
      expect(isAppVoiceWakePhrase('嘿，我想調整通知'), isFalse);
    },
  );

  test('Gemini WAV duration is derived from its PCM header', () {
    expect(appVoiceWavDuration(_pcmWav()), const Duration(seconds: 1));
    expect(appVoiceWavDuration(Uint8List.fromList(<int>[1, 2, 3])), isNull);
    expect(
      appVoiceRemainingPlaybackGuard(
        const Duration(seconds: 5),
        const Duration(milliseconds: 100),
      ),
      const Duration(milliseconds: 4820),
    );
  });

  test('voice visibility and mascot position persist locally', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final first = AppVoicePreferences();
    await first.load();
    await first.setMascotVisible(false);
    await first.setMascotPosition(0.25, 0.75);

    final restored = AppVoicePreferences();
    await restored.load();

    expect(restored.mascotVisible, isFalse);
    expect(restored.positionX, 0.25);
    expect(restored.positionY, 0.75);
  });

  test(
    'voice permissions wake word voice speed and language persist',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final first = AppVoicePreferences();
      await first.load();
      await first.setWakeWordEnabled(true);
      await first.setSpeakerphoneEnabled(false);
      await first.setPermission('profile', false);
      await first.setPermission('match_ayue', false);
      await first.setVoiceName('Sulafat');
      await first.setSpeechSpeed('fast');
      await first.setResponseLanguage('en-US');
      await first.setInteractionMode(AppVoiceInteractionMode.direct);

      final restored = AppVoicePreferences();
      await restored.load();
      expect(restored.wakeWordEnabled, isTrue);
      expect(restored.speakerphoneEnabled, isFalse);
      expect(restored.allows('profile'), isFalse);
      expect(restored.allows('settings'), isTrue);
      expect(restored.allows('match_ayue'), isFalse);
      expect(restored.voiceName, 'Sulafat');
      expect(AppVoicePreferences.voiceNames, hasLength(30));
      expect(restored.speechSpeed, 'fast');
      expect(restored.responseLanguage, 'en-US');
      expect(restored.interactionMode, AppVoiceInteractionMode.direct);
      expect(restored.allows('navigation'), isTrue);
      expect(restored.allows('match_read'), isTrue);
      expect(restored.allows('private_ayue'), isFalse);
      expect(restored.allows('chat_content'), isFalse);
    },
  );

  testWidgets(
    'voice assistant settings expose permissions status and voice controls',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final preferences = AppVoicePreferences();
      await preferences.load();
      final theme = ThemeProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<ThemeProvider>.value(
          value: theme,
          child: MaterialApp(
            theme: theme.themeData,
            home: VoiceAssistantSettingsPage(
              proactiveCareEnabled: true,
              preferences: preferences,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('阿月語音助理'), findsOneWidget);
      expect(find.text('「嘿！阿月！」喊醒'), findsOneWidget);
      expect(find.text('可使用的功能權限'), findsOneWidget);
      expect(find.byKey(const Key('voice_permission_profile')), findsOneWidget);
      final profileSwitch = find.descendant(
        of: find.byKey(const Key('voice_permission_profile')),
        matching: find.byType(Switch),
      );
      await tester.tap(profileSwitch);
      await tester.pump();
      expect(preferences.allows('profile'), isFalse);
      for (final group in <String>[
        'core',
        'posts',
        'matching',
        'chat',
        'calendar_search',
        'memory_status',
      ]) {
        expect(
          find.byKey(Key('voice_permission_group_$group')),
          findsOneWidget,
        );
      }
      await tester.scrollUntilVisible(
        find.byKey(const Key('voice_assistant_speed')),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.byKey(const Key('voice_assistant_speakerphone_switch')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('voice_assistant_speed')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('voice_assistant_language')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('voice_assistant_voice')), findsOneWidget);
      expect(find.byKey(const Key('voice_assistant_language')), findsOneWidget);
      expect(find.byType(OtterDropdownField<String>), findsNWidgets(5));
      expect(
        find.byKey(const Key('voice_assistant_interaction_mode')),
        findsOneWidget,
      );
      expect(preferences.interactionMode, AppVoiceInteractionMode.animated);
      final voiceDropdown = find.descendant(
        of: find.byKey(const Key('voice_assistant_voice')),
        matching: find.byType(OtterDropdownField<String>),
      );
      expect(tester.getSize(voiceDropdown).width, 190);
      expect(
        tester.widget<OtterDropdownField<String>>(voiceDropdown).items.length,
        30,
      );
      final selectedVoice = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('voice_assistant_voice')),
          matching: find.text('Achird（親切）'),
        ),
      );
      expect(selectedVoice.maxLines, 1);
      expect(selectedVoice.softWrap, isFalse);
      final compactTheme = tester.widget<ListTileTheme>(
        find.byType(ListTileTheme).first,
      );
      expect(compactTheme.data.titleTextStyle?.fontSize, 15);
    },
  );

  testWidgets(
    'iOS voice assistant settings hide wake word controls while keeping voice settings',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final preferences = AppVoicePreferences();
      await preferences.load();
      final theme = ThemeProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<ThemeProvider>.value(
          value: theme,
          child: MaterialApp(
            theme: theme.themeData,
            home: VoiceAssistantSettingsPage(
              proactiveCareEnabled: true,
              preferences: preferences,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('阿月語音助理'), findsOneWidget);
      expect(
        find.byKey(const Key('voice_assistant_enabled_switch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('voice_assistant_wake_word_switch')),
        findsNothing,
      );
      expect(find.text('「嘿！阿月！」喊醒'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  test('personal voice routines persist only allowlisted templates', () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    expect(
      await preferences.saveRoutine(
        name: '早安小幫手',
        templateId: 'search_memory',
        arguments: const <String, dynamic>{'query': '咖啡'},
      ),
      isTrue,
    );
    expect(
      await preferences.saveRoutine(name: '危險', templateId: 'send_message'),
      isFalse,
    );
    expect(preferences.routineSummaries, <Map<String, String>>[
      <String, String>{'name': '早安小幫手', 'template_id': 'search_memory'},
    ]);

    final restored = AppVoicePreferences();
    await restored.load();
    expect(restored.routineNamed('早安小幫手')?['arguments'], <String, dynamic>{
      'query': '咖啡',
    });
    expect(await restored.deleteRoutine('早安小幫手'), isTrue);
    expect(restored.routineSummaries, isEmpty);
  });

  testWidgets(
    'guide permission repair and structured task controls are interactive',
    (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final fakeClient = _FakeClient()
        ..taskSupport = true
        ..advertisedProtocolVersion = 4;
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: navigatorKey,
        client: fakeClient,
        speech: _FakeSpeech(),
      )..expanded = true;
      addTearDown(coordinator.dispose);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: AppVoiceAssistantOverlay(
            navigatorKey: navigatorKey,
            coordinator: coordinator,
            debugForceVisible: true,
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );
      fakeClient.controller
        ..add(
          const AppVoiceEvent('guide_update', <String, dynamic>{
            'guide': <String, dynamic>{
              'guide_id': 'calendar',
              'title': '行事曆教學',
              'summary': '如何使用行事曆',
              'steps': <Map<String, dynamic>>[
                <String, dynamic>{
                  'title': '步驟 1',
                  'instruction': '先開啟行事曆',
                  'destination': 'calendar',
                },
                <String, dynamic>{'title': '步驟 2', 'instruction': '說出日期與時間'},
              ],
            },
          }),
        )
        ..add(
          const AppVoiceEvent('permission_repair', <String, dynamic>{
            'repair': <String, dynamic>{
              'title': '需要開啟權限',
              'message': '請開啟行事曆讀取。',
              'destination': 'voice_settings',
              'missing_permissions': <String>['calendar_read'],
            },
          }),
        )
        ..add(
          const AppVoiceEvent('task_snapshot', <String, dynamic>{
            'tasks': <Map<String, dynamic>>[
              <String, dynamic>{
                'task_ref': 'task_edit',
                'batch_ref': 'batch_edit',
                'title': '修改搜尋',
                'capability_id': 'memory.query',
                'status': 'waiting_input',
                'stage': 'needs_input',
                'revision': 4,
                'cancellable': false,
                'retryable': true,
                'undoable': false,
                'updated_at': 12,
                'interaction': <String, dynamic>{
                  'kind': 'form',
                  'prompt': '請修改搜尋內容。',
                  'fields': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'key': 'query',
                      'label': '搜尋內容',
                      'type': 'string',
                      'required': true,
                      'value': '舊內容',
                    },
                  ],
                  'options': <Map<String, dynamic>>[
                    <String, dynamic>{'action': 'retry', 'label': '重試'},
                    <String, dynamic>{'action': 'edit', 'label': '修改'},
                  ],
                },
              },
            ],
          }),
        );
      await tester.pump();
      await tester.tap(find.byKey(const Key('app_voice_expand')));
      await tester.pump();
      expect(find.byKey(const Key('app_voice_guide_card')), findsOneWidget);
      expect(
        find.byKey(const Key('app_voice_permission_repair')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('app_voice_retry_task_edit')),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('app_voice_retry_task_edit')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('app_voice_retry_task_edit')));
      expect(fakeClient.taskInteractions.last, ('retry', 'task_edit', 4, null));
      await tester.ensureVisible(
        find.byKey(const ValueKey('app_voice_edit_task_edit')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('app_voice_edit_task_edit')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const Key('app_voice_task_edit_dialog')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('app_voice_task_field_query')),
        '新內容',
      );
      await tester.tap(find.byKey(const Key('app_voice_task_edit_submit')));
      await tester.pump(const Duration(milliseconds: 250));
      final submitted = fakeClient.taskInteractions.last;
      expect(submitted.$1, 'input');
      expect(submitted.$2, 'task_edit');
      expect(submitted.$3, 4);
      expect(submitted.$4, <String, dynamic>{'query': '新內容'});
    },
  );

  test('foreground wake phrase opens one voice session', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app_voice_consent_demo-free-gemini-live-v2': true,
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setWakeWordEnabled(true);
    final previousUser = AppSession.instance.user;
    final previousReady = AppSession.instance.profileReady;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = <String, dynamic>{r'$id': 'wake-test-user'};
    AppSession.instance.profileReady = true;
    AppSession.instance.mode = SessionMode.online;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.profileReady = previousReady;
      AppSession.instance.mode = previousMode;
    });
    final client = _FakeClient();
    final speech = _FakeSpeech();
    final coordinator = AppVoiceCoordinator(
      profileNameLoader: (_) async => 'Sunny',
      navigatorKey: GlobalKey<NavigatorState>(),
      client: client,
      speech: speech,
      preferences: preferences,
    );
    addTearDown(coordinator.dispose);

    await Future<void>.delayed(const Duration(milliseconds: 420));
    expect(coordinator.wakeWordListening, isTrue);
    expect(speech.startCount, 1);
    expect(speech.wakeStartCount, 1);
    expect(speech.onDeviceStartCount, 0);
    expect(preferences.wakeWordStatus, 'listening');

    speech.finish('嘿！阿月！');
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(coordinator.voiceModeActive, isTrue);
    expect(coordinator.expanded, isTrue);
    expect(client.connected, isTrue);
    expect(speech.startCount, 2);
    expect(speech.onDeviceStartCount, 1);
  });

  test(
    'Gemini response id prevents the same audio from playing twice',
    () async {
      final client = _FakeClient();
      final speech = _FakeSpeech();
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: speech,
      );
      addTearDown(coordinator.dispose);
      final audio = base64Encode(<int>[1, 2, 3, 4]);

      client.controller.add(
        const AppVoiceEvent('assistant_reply', <String, dynamic>{
          'response_id': 'reply-1',
          'text': '通知已關閉。',
        }),
      );
      client.controller.add(
        AppVoiceEvent('audio', <String, dynamic>{
          'response_id': 'reply-1',
          'base64': audio,
        }),
      );
      client.controller.add(
        AppVoiceEvent('audio', <String, dynamic>{
          'response_id': 'reply-1',
          'base64': audio,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(speech.playCount, 1);
    },
  );

  test('Gemini Live PCM chunks play once and complete once', () async {
    final client = _FakeClient()..liveAudio = true;
    final speech = _FakeSpeech()..livePcm = true;
    final coordinator = AppVoiceCoordinator(
      profileNameLoader: (_) async => 'Sunny',
      navigatorKey: GlobalKey<NavigatorState>(),
      client: client,
      speech: speech,
    );
    addTearDown(coordinator.dispose);

    client.controller.add(
      const AppVoiceEvent('assistant_reply', <String, dynamic>{
        'response_id': 'live-1',
        'text': '好，我幫你處理。',
      }),
    );
    client.controller.add(
      AppVoiceEvent('audio_chunk', <String, dynamic>{
        'response_id': 'live-1',
        'sequence': 0,
        'base64': base64Encode(<int>[1, 2]),
      }),
    );
    client.controller.add(
      AppVoiceEvent('audio_chunk', <String, dynamic>{
        'response_id': 'live-1',
        'sequence': 1,
        'base64': base64Encode(<int>[3, 4]),
      }),
    );
    client.controller.add(
      const AppVoiceEvent('audio_complete', <String, dynamic>{
        'response_id': 'live-1',
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(speech.liveStartCount, 1);
    expect(speech.liveChunks, hasLength(2));
    expect(speech.liveFinishCount, 1);
  });

  test('active PCM chunks renew the audio inactivity watchdog', () async {
    final client = _FakeClient()..liveAudio = true;
    final speech = _FakeSpeech()..livePcm = true;
    final coordinator = AppVoiceCoordinator(
      profileNameLoader: (_) async => 'Sunny',
      navigatorKey: GlobalKey<NavigatorState>(),
      client: client,
      speech: speech,
      audioResponseInactivityTimeout: const Duration(milliseconds: 60),
    );
    addTearDown(coordinator.dispose);

    client.controller.add(
      const AppVoiceEvent('assistant_reply', <String, dynamic>{
        'response_id': 'slow-live-reply',
        'text': '這是一段比較長的回答。',
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));
    client.controller.add(
      AppVoiceEvent('audio_chunk', <String, dynamic>{
        'response_id': 'slow-live-reply',
        'sequence': 0,
        'base64': base64Encode(<int>[1, 2, 3, 4]),
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(coordinator.phase, AppVoicePhase.speaking);
    expect(speech.liveFinishCount, 0);

    client.controller.add(
      const AppVoiceEvent('audio_complete', <String, dynamic>{
        'response_id': 'slow-live-reply',
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(speech.liveFinishCount, 1);
    expect(coordinator.phase, AppVoicePhase.idle);
  });

  for (final outcome in [
    'timeout',
    'reply',
    'confirmation',
    'stopped',
    'speaking',
  ]) {
    test(
      'first reply watchdog handles $outcome without replaying requests',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'app_voice_consent_demo-free-gemini-live-v2': true,
        });
        final previousUser = AppSession.instance.user;
        final previousReady = AppSession.instance.profileReady;
        final previousMode = AppSession.instance.mode;
        AppSession.instance.user = <String, dynamic>{r'$id': 'watchdog-user'};
        AppSession.instance.profileReady = true;
        AppSession.instance.mode = SessionMode.online;
        addTearDown(() {
          AppSession.instance.user = previousUser;
          AppSession.instance.profileReady = previousReady;
          AppSession.instance.mode = previousMode;
        });
        final prefs = AppVoicePreferences();
        await prefs.load();
        final client = _FakeClient()
          ..liveAudio = true
          ..fullDuplex = true;
        final speech = _FakeSpeech()
          ..livePcm = true
          ..duplexInput = true;
        final coordinator = AppVoiceCoordinator(
          navigatorKey: GlobalKey<NavigatorState>(),
          client: client,
          speech: speech,
          preferences: prefs,
          profileNameLoader: (_) async => 'Sunny',
          audioResponseInactivityTimeout: const Duration(milliseconds: 60),
        );
        addTearDown(coordinator.dispose);
        await coordinator.toggle();
        client.controller.add(
          const AppVoiceEvent('user_transcript', {
            'text': '今天你好嗎',
            'final': true,
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(coordinator.phase, AppVoicePhase.processing);
        if (outcome == 'reply') {
          client.controller.add(
            const AppVoiceEvent('assistant_reply', {
              'response_id': 'ready',
              'text': '很好',
            }),
          );
          client.controller.add(
            const AppVoiceEvent('audio_complete', {'response_id': 'ready'}),
          );
        } else if (outcome == 'confirmation') {
          client.controller.add(
            const AppVoiceEvent('confirmation_required', {
              'confirmation_id': 'pending',
              'phrase': '確認',
            }),
          );
        } else if (outcome == 'stopped') {
          await coordinator.stopAndCollapse();
        } else if (outcome == 'speaking') {
          client.controller.add(
            const AppVoiceEvent('microphone_state', {
              'state': 'speech_started',
            }),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 650));
        expect(client.connectCount, outcome == 'timeout' ? 2 : 1);
        expect(client.utterances, isEmpty);
        expect(client.actionResults, isEmpty);
        if (outcome == 'timeout') expect(coordinator.microphoneActive, isTrue);
      },
    );
  }

  for (final receiveReply in [false, true]) {
    test(
      'tool completion restarts reply watchdog, reply=$receiveReply, without replay',
      () async {
        SharedPreferences.setMockInitialValues({
          'app_voice_consent_demo-free-gemini-live-v2': true,
        });
        final previousUser = AppSession.instance.user;
        final previousReady = AppSession.instance.profileReady;
        final previousMode = AppSession.instance.mode;
        AppSession.instance.user = {r'$id': 'tool-wait-owner'};
        AppSession.instance.profileReady = true;
        AppSession.instance.mode = SessionMode.online;
        addTearDown(() {
          AppSession.instance.user = previousUser;
          AppSession.instance.profileReady = previousReady;
          AppSession.instance.mode = previousMode;
        });
        final client = _FakeClient()
          ..liveAudio = true
          ..fullDuplex = true;
        final speech = _FakeSpeech()
          ..livePcm = true
          ..duplexInput = true;
        final executor = _DelayedVoiceExecutor();
        final prefs = AppVoicePreferences();
        await prefs.load();
        final coordinator = AppVoiceCoordinator(
          navigatorKey: GlobalKey<NavigatorState>(),
          client: client,
          speech: speech,
          executor: executor,
          preferences: prefs,
          profileNameLoader: (_) async => 'Sunny',
          audioResponseInactivityTimeout: const Duration(milliseconds: 80),
        );
        addTearDown(coordinator.dispose);
        await coordinator.toggle();
        client.controller.add(
          const AppVoiceEvent('action_proposal', {
            'action_id': 'stable-send',
            'intent': 'chat.request_send',
            'arguments': {},
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(client.connectCount, 1);
        expect(coordinator.waitLabel, contains('傳送'));
        executor.result.complete(
          const AppVoiceActionResult.success('這則訊息已送出。'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 15));
        expect(coordinator.waitLabel, contains('資料已取得'));
        expect(client.actionResults, hasLength(1));
        if (receiveReply) {
          client.controller.add(
            const AppVoiceEvent('assistant_reply', {
              'response_id': 'delivery-reply',
              'text': '這則已送出。',
            }),
          );
          client.controller.add(
            const AppVoiceEvent('audio_complete', {
              'response_id': 'delivery-reply',
            }),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 650));
        expect(client.connectCount, receiveReply ? 1 : 2);
        expect(executor.calls, 1);
        expect(client.actionResults, hasLength(1));
        expect(client.utterances, isEmpty);
        await coordinator.stopAndCollapse();
        expect(coordinator.waitLabel, isEmpty);
      },
    );
  }

  test(
    'full duplex keeps the real microphone open across reply and reconnect',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app_voice_consent_demo-free-gemini-live-v2': true,
      });
      final previousUser = AppSession.instance.user;
      final previousReady = AppSession.instance.profileReady;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = <String, dynamic>{r'$id': 'duplex-test-user'};
      AppSession.instance.profileReady = true;
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.profileReady = previousReady;
        AppSession.instance.mode = previousMode;
      });

      final client = _FakeClient()
        ..liveAudio = true
        ..fullDuplex = true;
      final speech = _FakeSpeech()
        ..livePcm = true
        ..duplexInput = true;
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: speech,
      );
      addTearDown(coordinator.dispose);

      await coordinator.toggle();
      expect(client.lastInputMode, 'gemini_live_audio');
      expect(client.lastOutputMode, 'gemini_live_duplex');
      expect(coordinator.duplexMode, isTrue);
      expect(coordinator.microphoneActive, isTrue);

      client.controller.add(
        const AppVoiceEvent('assistant_reply', <String, dynamic>{
          'response_id': 'duplex-reply',
          'text': '我是阿月。',
        }),
      );
      client.controller.add(
        AppVoiceEvent('audio_chunk', <String, dynamic>{
          'response_id': 'duplex-reply',
          'sequence': 0,
          'base64': base64Encode(<int>[1, 2]),
        }),
      );
      client.controller.add(
        const AppVoiceEvent('audio_complete', <String, dynamic>{
          'response_id': 'duplex-reply',
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(speech.usingDuplex, isTrue);
      expect(speech.bargeInStartCount, 0);
      expect(coordinator.microphoneActive, isTrue);
      expect(coordinator.phase, AppVoicePhase.listening);

      client.controller.add(
        const AppVoiceEvent('assistant_reply', <String, dynamic>{
          'response_id': 'duplex-interrupt',
          'text': '我正在回答。',
        }),
      );
      client.controller.add(
        AppVoiceEvent('audio_chunk', <String, dynamic>{
          'response_id': 'duplex-interrupt',
          'sequence': 0,
          'base64': base64Encode(<int>[3, 4]),
        }),
      );
      client.controller.add(
        const AppVoiceEvent('microphone_state', <String, dynamic>{
          'state': 'speech_started',
        }),
      );
      client.controller.add(
        const AppVoiceEvent('audio_interrupted', <String, dynamic>{
          'response_id': 'duplex-interrupt',
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(coordinator.serverHearing, isTrue);
      expect(speech.usingDuplex, isTrue);
      expect(coordinator.message, contains('已聽到'));

      client.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 650));
      expect(client.connectCount, 2);
      expect(coordinator.microphoneActive, isTrue);
    },
  );

  test(
    'full duplex filters playback echo before sending it to Gemini',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app_voice_consent_demo-free-gemini-live-v2': true,
      });
      final previousUser = AppSession.instance.user;
      final previousReady = AppSession.instance.profileReady;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = <String, dynamic>{r'$id': 'echo-test-user'};
      AppSession.instance.profileReady = true;
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.profileReady = previousReady;
        AppSession.instance.mode = previousMode;
      });

      final client = _FakeClient()
        ..liveAudio = true
        ..fullDuplex = true;
      final speech = _FakeSpeech()
        ..livePcm = true
        ..duplexInput = true;
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: speech,
      );
      addTearDown(coordinator.dispose);
      await coordinator.toggle();

      client.controller.add(
        const AppVoiceEvent('assistant_reply', <String, dynamic>{
          'response_id': 'echo-reply',
          'text': '這是一段正在播放的回答。',
        }),
      );
      client.controller.add(
        AppVoiceEvent('audio_chunk', <String, dynamic>{
          'response_id': 'echo-reply',
          'sequence': 0,
          'base64': base64Encode(<int>[1, 2]),
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final echo = _pcm16(1000, const Duration(milliseconds: 40));
      for (var index = 0; index < 11; index++) {
        speech.sendDuplexAudio(echo);
      }
      expect(client.audioFrames.last.every((byte) => byte == 0), isTrue);

      final user = _pcm16(5000, const Duration(milliseconds: 40));
      for (var index = 0; index < 7; index++) {
        speech.sendDuplexAudio(user);
      }
      expect(client.audioFrames.last, orderedEquals(user));
    },
  );

  test(
    'final spoken confirmation presses the visible button before Gemini tools',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app_voice_consent_demo-free-gemini-live-v2': true,
      });
      final previousUser = AppSession.instance.user;
      final previousReady = AppSession.instance.profileReady;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = <String, dynamic>{
        r'$id': 'visible-choice-user',
        'name': 'Sunny',
      };
      AppSession.instance.profileReady = true;
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.profileReady = previousReady;
        AppSession.instance.mode = previousMode;
      });
      final client = _FakeClient()
        ..liveAudio = true
        ..fullDuplex = true;
      final speech = _FakeSpeech()
        ..livePcm = true
        ..duplexInput = true;
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: speech,
      );
      addTearDown(coordinator.dispose);
      await coordinator.toggle();
      expect(client.lastContext?.voiceConfig['self_name'], 'Sunny');
      final owner = Object();
      var pressed = '';
      AppVoiceVisibleChoiceRegistry.instance.register(
        owner,
        choiceId: 'original-choice-id',
        isCurrentRoute: () => true,
        isVisible: () => true,
        isAvailable: () => true,
        onSelected: (choiceId, action) async {
          pressed = '$choiceId:$action';
        },
      );
      addTearDown(
        () => AppVoiceVisibleChoiceRegistry.instance.unregister(owner),
      );

      client.controller.add(
        const AppVoiceEvent('user_transcript', <String, dynamic>{
          'text': '確認',
          'final': true,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(pressed, 'original-choice-id:confirm');

      client.controller.add(
        const AppVoiceEvent('action_proposal', <String, dynamic>{
          'action_id': 'wrong-new-message',
          'intent': 'ayue.private_query',
          'arguments': <String, dynamic>{
            'contact_name': '朋友',
            'question': '確認',
          },
          'confirmed': true,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(client.actionResults, hasLength(1));
      expect(client.actionResults.single.$1, 'wrong-new-message');
      expect(client.actionResults.single.$2.success, isTrue);
      expect(client.actionResults.single.$2.message, contains('沒有傳送新的聊天訊息'));
    },
  );

  test(
    'structured protocol lets the canonical action return the choice result',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app_voice_consent_demo-free-gemini-live-v2': true,
      });
      final previousUser = AppSession.instance.user;
      final previousReady = AppSession.instance.profileReady;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = <String, dynamic>{
        r'$id': 'structured-choice-user',
        'name': 'Sunny',
      };
      AppSession.instance.profileReady = true;
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.profileReady = previousReady;
        AppSession.instance.mode = previousMode;
      });
      final client = _FakeClient()
        ..liveAudio = true
        ..fullDuplex = true
        ..structuredConfirmation = true;
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: _FakeSpeech()
          ..livePcm = true
          ..duplexInput = true,
      );
      addTearDown(coordinator.dispose);
      await coordinator.toggle();
      final owner = Object();
      var pressed = '';
      AppVoiceVisibleChoiceRegistry.instance.register(
        owner,
        choiceId: 'restart-personality',
        isCurrentRoute: () => true,
        isVisible: () => true,
        isAvailable: () => true,
        onSelected: (choiceId, action) async {
          pressed = '$choiceId:$action';
        },
      );
      addTearDown(
        () => AppVoiceVisibleChoiceRegistry.instance.unregister(owner),
      );

      client.controller.add(
        const AppVoiceEvent('user_transcript', <String, dynamic>{
          'text': '那我們開始吧',
          'final': true,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(pressed, isEmpty);

      client.controller.add(
        const AppVoiceEvent('action_proposal', <String, dynamic>{
          'action_id': 'canonical-visible-choice',
          'intent': 'ui.choice.activate',
          'arguments': <String, dynamic>{'action': 'confirm'},
          'confirmed': true,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(pressed, 'restart-personality:confirm');
      expect(client.actionResults, hasLength(1));
      expect(client.actionResults.single.$1, 'canonical-visible-choice');
      expect(client.actionResults.single.$2.success, isTrue);
    },
  );

  test(
    'background action immediately shows a waiting acknowledgement',
    () async {
      final client = _FakeClient();
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: _FakeSpeech(),
      );
      addTearDown(coordinator.dispose);

      client.controller.add(
        const AppVoiceEvent('action_proposal', <String, dynamic>{
          'action_id': 'background-routine',
          'intent': 'routine.run',
          'arguments': <String, dynamic>{'name': '不存在'},
          'confirmed': true,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(coordinator.phase, AppVoicePhase.processing);
      expect(coordinator.message, contains('稍等一下'));
      expect(
        coordinator.conversation.map((entry) => entry.text),
        contains('我找一下，稍等一下。'),
      );
    },
  );

  test(
    'network-backed direct actions immediately show a waiting acknowledgement',
    () async {
      final client = _FakeClient();
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: _FakeSpeech(),
      );
      addTearDown(coordinator.dispose);

      client.controller.add(
        const AppVoiceEvent('action_proposal', <String, dynamic>{
          'action_id': 'calendar-query',
          'intent': 'calendar.query',
          'arguments': <String, dynamic>{'range': 'upcoming'},
          'confirmed': true,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(coordinator.phase, AppVoicePhase.processing);
      expect(coordinator.message, contains('稍等一下'));
      expect(
        coordinator.conversation.map((entry) => entry.text),
        contains('正在查詢行事曆，稍等一下。'),
      );
    },
  );

  test(
    'waiting acknowledgement follows the selected response language',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app_voice_response_language_v1': 'en-US',
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      final client = _FakeClient();
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: _FakeSpeech(),
        preferences: preferences,
      );
      addTearDown(coordinator.dispose);

      client.controller.add(
        const AppVoiceEvent('action_proposal', <String, dynamic>{
          'action_id': 'calendar-query-en',
          'intent': 'calendar.query',
          'arguments': <String, dynamic>{'range': 'upcoming'},
          'confirmed': true,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(coordinator.message, 'Let me check. One moment.');
      expect(
        coordinator.conversation.map((entry) => entry.text),
        contains('Let me check. One moment.'),
      );
    },
  );

  test('spoken barge-in stops Live audio and becomes the next turn', () async {
    final client = _FakeClient()..liveAudio = true;
    final speech = _FakeSpeech()..livePcm = true;
    final coordinator = AppVoiceCoordinator(
      profileNameLoader: (_) async => 'Sunny',
      navigatorKey: GlobalKey<NavigatorState>(),
      client: client,
      speech: speech,
    );
    addTearDown(coordinator.dispose);

    client.controller.add(
      const AppVoiceEvent('assistant_reply', <String, dynamic>{
        'response_id': 'live-interrupt',
        'text': '我幫你關閉訊息通知。',
      }),
    );
    client.controller.add(
      AppVoiceEvent('audio_chunk', <String, dynamic>{
        'response_id': 'live-interrupt',
        'sequence': 0,
        'base64': base64Encode(<int>[1, 2, 3, 4]),
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    speech.bargePartial('我幫你關閉');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(client.interruptCount, 0);

    speech.bargePartial('等一下');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(client.interruptCount, 1);
    expect(speech.stopPlaybackCount, 1);

    speech.bargeFinal('不要關閉');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(client.utterances, <String>['不要關閉']);
  });

  test('structured notification confirmation is sent once', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app_voice_consent_demo-free-gemini-live-v2': true,
    });
    final previousUser = AppSession.instance.user;
    final previousReady = AppSession.instance.profileReady;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = <String, dynamic>{r'$id': 'voice-test-user'};
    AppSession.instance.profileReady = true;
    AppSession.instance.mode = SessionMode.online;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.profileReady = previousReady;
      AppSession.instance.mode = previousMode;
    });

    final scope = _Scope('calendar');
    AppVoiceScopeRegistry.instance.register(scope);
    addTearDown(() => AppVoiceScopeRegistry.instance.unregister(scope));
    final client = _FakeClient()..structuredConfirmation = true;
    final speech = _FakeSpeech();
    final coordinator = AppVoiceCoordinator(
      profileNameLoader: (_) async => 'Sunny',
      navigatorKey: GlobalKey<NavigatorState>(),
      client: client,
      speech: speech,
    );
    addTearDown(coordinator.dispose);

    await coordinator.toggle();
    speech.finish('幫我關閉訊息通知');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    client.controller.add(
      const AppVoiceEvent('assistant_reply', <String, dynamic>{
        'response_id': 'confirm-reply',
        'code': 'confirmation_required',
        'text': '請說確認關閉訊息通知。',
      }),
    );
    client.controller.add(
      const AppVoiceEvent('confirmation_required', <String, dynamic>{
        'confirmation_id': 'confirm-notifications-off',
        'phrase': '確認關閉訊息通知',
      }),
    );
    client.controller.add(
      AppVoiceEvent('audio', <String, dynamic>{
        'response_id': 'confirm-reply',
        'base64': base64Encode(<int>[1, 2]),
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 360));

    expect(
      coordinator.conversation.map((entry) => entry.text),
      contains('請說確認關閉訊息通知。'),
    );

    // A selection/metadata refresh must not discard an unchanged confirmation.
    AppVoiceScopeRegistry.instance.navigationChanged();
    speech.finish('確認');
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(client.utterances, <String>['幫我關閉訊息通知']);
    expect(client.confirmationResponses, <Map<String, String>>[
      <String, String>{
        'confirmation_id': 'confirm-notifications-off',
        'spoken_phrase': '確認關閉訊息通知',
      },
    ]);
  });

  test('duplex final transcript sends one structured confirmation', () async {
    final client = _FakeClient()..structuredConfirmation = true;
    final coordinator = AppVoiceCoordinator(
      profileNameLoader: (_) async => 'Sunny',
      navigatorKey: GlobalKey<NavigatorState>(),
      client: client,
      speech: _FakeSpeech(),
    );
    addTearDown(coordinator.dispose);

    client.controller.add(
      const AppVoiceEvent('confirmation_required', <String, dynamic>{
        'confirmation_id': 'duplex-private-confirmation',
        'phrase': '確認讀取私人聊天',
      }),
    );
    client.controller.add(
      const AppVoiceEvent('user_transcript', <String, dynamic>{
        'text': '確認。',
        'final': true,
      }),
    );
    client.controller.add(
      const AppVoiceEvent('user_transcript', <String, dynamic>{
        'text': '確認。',
        'final': true,
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(client.confirmationResponses, <Map<String, String>>[
      <String, String>{
        'confirmation_id': 'duplex-private-confirmation',
        'spoken_phrase': '確認讀取私人聊天',
      },
    ]);
    expect(coordinator.message, '確認已收到，正在執行…');
  });

  test(
    'duplex matching permission sends the exact structured phrase',
    () async {
      final client = _FakeClient()..structuredConfirmation = true;
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: _FakeSpeech(),
      );
      addTearDown(coordinator.dispose);

      client.controller.add(
        const AppVoiceEvent('confirmation_required', <String, dynamic>{
          'confirmation_id': 'start-matching-confirmation',
          'phrase': '確認開始配對',
        }),
      );
      client.controller.add(
        const AppVoiceEvent('user_transcript', <String, dynamic>{
          'text': '可以開始了',
          'final': true,
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(client.confirmationResponses, <Map<String, String>>[
        <String, String>{
          'confirmation_id': 'start-matching-confirmation',
          'spoken_phrase': '確認開始配對',
        },
      ]);
      expect(coordinator.message, '確認已收到，正在執行…');
    },
  );

  test(
    'legacy server keeps notification confirmation after audio ends',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app_voice_consent_demo-free-gemini-live-v2': true,
      });
      final previousUser = AppSession.instance.user;
      final previousReady = AppSession.instance.profileReady;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = <String, dynamic>{r'$id': 'voice-test-user'};
      AppSession.instance.profileReady = true;
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.profileReady = previousReady;
        AppSession.instance.mode = previousMode;
      });

      final client = _FakeClient();
      final speech = _FakeSpeech();
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: speech,
      );
      addTearDown(coordinator.dispose);

      await coordinator.toggle();
      speech.finish('幫我關閉訊息通知');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      client.controller.add(
        const AppVoiceEvent('assistant_reply', <String, dynamic>{
          'response_id': 'legacy-confirm-reply',
          'code': 'confirmation_required',
          'text': '請說確認關閉訊息通知。',
        }),
      );
      client.controller.add(
        const AppVoiceEvent('confirmation_required', <String, dynamic>{
          'confirmation_id': 'legacy-confirm-notifications-off',
          'phrase': '確認關閉訊息通知',
        }),
      );
      client.controller.add(
        AppVoiceEvent('audio', <String, dynamic>{
          'response_id': 'legacy-confirm-reply',
          'base64': base64Encode(<int>[1, 2]),
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 360));

      speech.finish('確定關閉通知');
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(client.confirmationResponses, isEmpty);
      expect(client.utterances, <String>['幫我關閉訊息通知', '確認關閉訊息通知']);
    },
  );

  test('late audio from an older reply never replaces a newer reply', () async {
    final client = _FakeClient();
    final speech = _FakeSpeech();
    final coordinator = AppVoiceCoordinator(
      profileNameLoader: (_) async => 'Sunny',
      navigatorKey: GlobalKey<NavigatorState>(),
      client: client,
      speech: speech,
    );
    addTearDown(coordinator.dispose);
    final audio = base64Encode(<int>[1, 2, 3, 4]);

    client.controller.add(
      const AppVoiceEvent('assistant_reply', <String, dynamic>{
        'response_id': 'old-reply',
        'text': '舊回覆',
      }),
    );
    client.controller.add(
      const AppVoiceEvent('assistant_reply', <String, dynamic>{
        'response_id': 'new-reply',
        'text': '新回覆',
      }),
    );
    client.controller.add(
      AppVoiceEvent('audio', <String, dynamic>{
        'response_id': 'old-reply',
        'base64': audio,
      }),
    );
    client.controller.add(
      AppVoiceEvent('audio', <String, dynamic>{
        'response_id': 'new-reply',
        'base64': audio,
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(speech.stopPlaybackCount, 1);
    expect(speech.playCount, 1);
    expect(coordinator.message, '新回覆');
  });

  test(
    'conversation resumes and spoken close ends it after Gemini reply',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app_voice_consent_demo-free-gemini-live-v2': true,
      });
      final previousUser = AppSession.instance.user;
      final previousReady = AppSession.instance.profileReady;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = <String, dynamic>{r'$id': 'voice-test-user'};
      AppSession.instance.profileReady = true;
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.profileReady = previousReady;
        AppSession.instance.mode = previousMode;
      });

      final client = _FakeClient();
      final speech = _FakeSpeech();
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: speech,
      );
      addTearDown(coordinator.dispose);

      await coordinator.toggle();
      expect(speech.startCount, 1);
      speech.finish('幫我開啟設定');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(client.utterances, <String>['幫我開啟設定']);
      client.controller.add(
        const AppVoiceEvent('assistant_reply', <String, dynamic>{
          'response_id': 'reply-open',
          'text': '設定已開啟。',
        }),
      );
      client.controller.add(
        AppVoiceEvent('audio', <String, dynamic>{
          'response_id': 'reply-open',
          'base64': base64Encode(<int>[1, 2]),
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 360));
      expect(speech.startCount, 2);

      speech.finish('關閉語音模式');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      client.controller.add(
        const AppVoiceEvent('assistant_reply', <String, dynamic>{
          'response_id': 'reply-close',
          'code': 'voice_mode_closed',
          'text': '好，語音模式已關閉。',
        }),
      );
      client.controller.add(
        AppVoiceEvent('audio', <String, dynamic>{
          'response_id': 'reply-close',
          'base64': base64Encode(<int>[3, 4]),
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(coordinator.voiceModeActive, isFalse);
      expect(coordinator.expanded, isFalse);
    },
  );

  testWidgets('global mascot opens a compact assistant bubble', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final fakeClient = _FakeClient();
    final coordinator = AppVoiceCoordinator(
      profileNameLoader: (_) async => 'Sunny',
      navigatorKey: navigatorKey,
      client: fakeClient,
      speech: _FakeSpeech(),
    );
    addTearDown(coordinator.dispose);

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: AppVoiceAssistantOverlay(
          navigatorKey: navigatorKey,
          coordinator: coordinator,
          debugForceVisible: true,
          child: const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );

    expect(find.byKey(const Key('app_voice_mascot')), findsOneWidget);
    expect(find.byKey(const Key('app_voice_bubble')), findsNothing);
    await tester.tap(find.byKey(const Key('app_voice_mascot')));
    await tester.pump();
    expect(find.byKey(const Key('app_voice_bubble')), findsOneWidget);
    expect(find.byTooltip('回報語音體驗'), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(find.text('Gemini 自然聲音'), findsNothing);
    expect(find.text('本機聲音'), findsNothing);
  });

  testWidgets(
    'task snapshot drives compact summary full-screen tray and cancel',
    (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final fakeClient = _FakeClient()
        ..taskSupport = true
        ..advertisedProtocolVersion = 4;
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: navigatorKey,
        client: fakeClient,
        speech: _FakeSpeech(),
      )..expanded = true;
      addTearDown(coordinator.dispose);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: AppVoiceAssistantOverlay(
            navigatorKey: navigatorKey,
            coordinator: coordinator,
            debugForceVisible: true,
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );
      fakeClient.controller.add(
        const AppVoiceEvent('task_snapshot', <String, dynamic>{
          'tasks': <Map<String, dynamic>>[
            <String, dynamic>{
              'task_ref': 'task_one',
              'batch_ref': 'batch_one',
              'title': '查詢天氣',
              'capability_id': 'weather.query',
              'status': 'running',
              'stage': 'weather_lookup',
              'progress_percent': 40,
              'revision': 2,
              'cancellable': true,
              'updated_at': 10,
            },
            <String, dynamic>{
              'task_ref': 'task_done',
              'batch_ref': 'batch_done',
              'title': '已完成的查詢',
              'capability_id': 'weather.query',
              'status': 'completed',
              'stage': 'completed',
              'progress_percent': 100,
              'revision': 1,
              'cancellable': false,
              'updated_at': 9,
            },
            <String, dynamic>{
              'task_ref': 'task_attention',
              'batch_ref': 'batch_attention',
              'title': '需要確認的查詢',
              'capability_id': 'ayue.private_query',
              'status': 'waiting_input',
              'stage': 'confirmation_expired',
              'revision': 3,
              'cancellable': true,
              'updated_at': 11,
            },
          ],
        }),
      );
      await tester.pump();

      expect(find.byKey(const Key('app_voice_task_summary')), findsOneWidget);
      expect(find.textContaining('1 項需要處理，1 項執行中'), findsOneWidget);
      await tester.tap(find.byKey(const Key('app_voice_expand')));
      await tester.pump();
      expect(find.byKey(const Key('app_voice_task_tray')), findsOneWidget);
      expect(find.byKey(const Key('app_voice_task_header')), findsOneWidget);
      expect(
        find.byKey(const Key('app_voice_task_chat_boundary')),
        findsOneWidget,
      );
      expect(find.text('需要你處理'), findsOneWidget);
      expect(find.text('執行中'), findsOneWidget);
      // A reconnect snapshot is used to recover active work, but a new voice
      // session must not resurrect the previous session's completed history.
      expect(find.text('最近完成'), findsNothing);
      expect(find.text('已完成的查詢'), findsNothing);
      expect(find.text('查詢天氣'), findsOneWidget);
      final tray = tester.widget<Material>(
        find.byKey(const Key('app_voice_task_tray')),
      );
      expect(tray.elevation, 8);
      expect(tray.shape, isA<RoundedRectangleBorder>());
      await tester.tap(
        find.byKey(const ValueKey('app_voice_cancel_task_attention')),
      );
      expect(fakeClient.taskCancellations, <(String, int?)>[
        ('task_attention', 3),
      ]);

      fakeClient.controller.add(
        const AppVoiceEvent('task_update', <String, dynamic>{
          'task': <String, dynamic>{
            'task_ref': 'task_one',
            'batch_ref': 'batch_one',
            'title': '過期更新',
            'capability_id': 'weather.query',
            'status': 'completed',
            'stage': 'completed',
            'progress_percent': 100,
            'revision': 1,
            'cancellable': false,
            'updated_at': 11,
          },
        }),
      );
      await tester.pump();
      expect(find.text('過期更新'), findsNothing);

      fakeClient.controller.add(
        const AppVoiceEvent('task_snapshot', <String, dynamic>{
          'tasks': <Map<String, dynamic>>[
            <String, dynamic>{
              'task_ref': 'task_one',
              'batch_ref': 'batch_one',
              'title': '過期快照',
              'capability_id': 'weather.query',
              'status': 'queued',
              'stage': 'queued',
              'revision': 1,
              'cancellable': true,
              'updated_at': 9,
            },
          ],
        }),
      );
      await tester.pump();
      expect(find.text('過期快照'), findsNothing);
      expect(find.text('查詢天氣'), findsOneWidget);
    },
  );

  test(
    'a new voice session keeps active tasks but drops terminal history',
    () async {
      final client = _FakeClient()..taskSupport = true;
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: _FakeSpeech(),
      );
      addTearDown(coordinator.dispose);

      client.controller.add(
        const AppVoiceEvent('task_snapshot', <String, dynamic>{
          'tasks': <Map<String, dynamic>>[
            <String, dynamic>{
              'task_ref': 'old-completed',
              'batch_ref': 'old-batch',
              'title': '上一個工作階段',
              'status': 'completed',
              'stage': 'completed',
              'revision': 4,
              'cancellable': false,
            },
            <String, dynamic>{
              'task_ref': 'active-now',
              'batch_ref': 'new-batch',
              'title': '現在進行中',
              'status': 'running',
              'stage': 'working',
              'revision': 1,
              'cancellable': true,
            },
          ],
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(coordinator.tasks.map((task) => task.taskRef), ['active-now']);
    },
  );

  testWidgets(
    'second mascot tap cancels startup before a late socket can listen',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'app_voice_consent_demo-free-gemini-live-v2': true,
      });
      final previousUser = AppSession.instance.user;
      final previousReady = AppSession.instance.profileReady;
      final previousMode = AppSession.instance.mode;
      final previousPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AppSession.instance.user = {r'$id': 'double-tap-owner', 'name': 'a'};
      AppSession.instance.profileReady = true;
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = previousPlatform;
        AppSession.instance.user = previousUser;
        AppSession.instance.profileReady = previousReady;
        AppSession.instance.mode = previousMode;
      });
      final navigatorKey = GlobalKey<NavigatorState>();
      final client = _BlockingConnectClient();
      final speech = _FakeSpeech();
      final preferences = AppVoicePreferences();
      await preferences.load();
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: navigatorKey,
        client: client,
        speech: speech,
        preferences: preferences,
      );
      addTearDown(coordinator.dispose);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: AppVoiceAssistantOverlay(
            navigatorKey: navigatorKey,
            coordinator: coordinator,
            debugForceVisible: true,
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('app_voice_mascot')));
      await tester.pump();
      await client.connectEntered.future;
      expect(find.byKey(const Key('app_voice_bubble')), findsOneWidget);

      await tester.tap(find.byKey(const Key('app_voice_mascot')));
      await tester.pump();
      expect(find.byKey(const Key('app_voice_bubble')), findsNothing);
      client.allowConnect.complete();
      await client.lateCloseCompleted.future.timeout(
        const Duration(seconds: 5),
      );
      await tester.pump();
      // Advance the widget-test clock instead of awaiting an unpumped Timer.
      await tester.pump();
      debugDefaultTargetPlatformOverride = previousPlatform;

      expect(client.connected, isFalse);
      expect(speech.listening, isFalse);
      expect(coordinator.voiceModeActive, isFalse);
      expect(coordinator.expanded, isFalse);
    },
  );

  testWidgets('fullscreen outside Navigator uses small neutral status text', (
    tester,
  ) async {
    final key = GlobalKey<NavigatorState>();
    final coordinator =
        AppVoiceCoordinator(
            profileNameLoader: (_) async => 'Sunny',
            navigatorKey: key,
            client: _FakeClient(),
            speech: _FakeSpeech(),
          )
          ..expanded = true
          ..message = '正在準備語音助理…';
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        builder: (context, child) => AppVoiceAssistantOverlay(
          navigatorKey: key,
          coordinator: coordinator,
          debugForceVisible: true,
          child: child!,
        ),
        home: const Scaffold(body: Text('原頁面')),
      ),
    );
    await tester.tap(find.byKey(const Key('app_voice_expand')));
    await tester.pump();
    final layeredStack = tester.widget<Stack>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Stack &&
            widget.children.any(
              (child) =>
                  child.key ==
                  const Key('app_voice_interaction_cursor_position'),
            ) &&
            widget.children.any(
              (child) => child.key == const Key('app_voice_fullscreen_layer'),
            ),
      ),
    );
    final cursorLayer = layeredStack.children.indexWhere(
      (child) =>
          child.key == const Key('app_voice_interaction_cursor_position'),
    );
    final fullScreenLayer = layeredStack.children.indexWhere(
      (child) => child.key == const Key('app_voice_fullscreen_layer'),
    );
    expect(cursorLayer, lessThan(fullScreenLayer));
    final status = tester.widget<Text>(
      find.byKey(const Key('app_voice_fullscreen_status')),
    );
    expect(status.style?.fontSize, 13);
    expect(status.style?.decoration, TextDecoration.none);
    final context = tester.element(
      find.byKey(const Key('app_voice_fullscreen_status')),
    );
    expect(status.style?.color, Theme.of(context).colorScheme.onSurfaceVariant);
    final statusSurface = tester.widget<Material>(
      find.byKey(const Key('app_voice_fullscreen_status_surface')),
    );
    expect(
      statusSurface.color,
      Theme.of(context).colorScheme.surface.withValues(alpha: .94),
    );
    expect(statusSurface.borderRadius, BorderRadius.circular(14));
    expect(find.byKey(const Key('app_voice_mascot')), findsNothing);
    expect(find.text('原頁面'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.linux,
    TargetPlatform.windows,
  ]) {
    testWidgets('signed-in $platform follows the mobile voice policy', (
      tester,
    ) async {
      final isMobileSupported =
          platform == TargetPlatform.android || platform == TargetPlatform.iOS;
      final priorUser = AppSession.instance.user;
      final priorReady = AppSession.instance.profileReady;
      debugDefaultTargetPlatformOverride = platform;
      AppSession.instance.user = {r'$id': 'voice-entry-test', 'name': 'Sunny'};
      AppSession.instance.profileReady = true;
      SharedPreferences.setMockInitialValues({});
      final preferences = AppVoicePreferences();
      await preferences.load();
      final navigatorKey = GlobalKey<NavigatorState>();
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: navigatorKey,
        client: _FakeClient(),
        speech: _FakeSpeech(),
        preferences: preferences,
      );
      addTearDown(() {
        coordinator.dispose();
        AppSession.instance.user = priorUser;
        AppSession.instance.profileReady = priorReady;
        debugDefaultTargetPlatformOverride = null;
      });
      await tester.pumpWidget(
        MaterialApp(
          home: AppVoiceAssistantOverlay(
            navigatorKey: navigatorKey,
            coordinator: coordinator,
            preferences: preferences,
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('app_voice_mascot')).hitTestable(),
        isMobileSupported ? findsOneWidget : findsNothing,
      );
      if (!isMobileSupported) {
        await coordinator.toggle();
        expect(coordinator.expanded, isFalse);
        expect(coordinator.voiceModeActive, isFalse);
        expect(coordinator.client.connected, isFalse);
      }
      await preferences.setMascotVisible(false);
      await tester.pump();
      expect(find.byKey(const Key('app_voice_mascot')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('mascot can be dragged and hidden by preferences', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    final coordinator = AppVoiceCoordinator(
      profileNameLoader: (_) async => 'Sunny',
      navigatorKey: GlobalKey<NavigatorState>(),
      client: _FakeClient(),
      speech: _FakeSpeech(),
    );
    addTearDown(coordinator.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: AppVoiceAssistantOverlay(
          navigatorKey: GlobalKey<NavigatorState>(),
          coordinator: coordinator,
          preferences: preferences,
          debugForceVisible: true,
          child: const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );
    final before = tester.getTopLeft(find.byKey(const Key('app_voice_mascot')));
    await tester.drag(
      find.byKey(const Key('app_voice_mascot')),
      const Offset(-140, 180),
    );
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(find.byKey(const Key('app_voice_mascot')));

    expect(after.dx, lessThan(before.dx));
    expect(after.dy, greaterThan(before.dy));
    expect(preferences.positionX, lessThan(1));
    expect(preferences.positionY, greaterThan(0));

    await preferences.setMascotVisible(false);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app_voice_mascot')), findsNothing);
  });

  testWidgets('mascot stays visible and tappable above the keyboard', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setMascotPosition(1, 1);
    final key = GlobalKey<NavigatorState>();
    final coordinator = AppVoiceCoordinator(
      profileNameLoader: (_) async => 'Sunny',
      navigatorKey: key,
      client: _FakeClient(),
      speech: _FakeSpeech(),
      preferences: preferences,
    );
    final keyboard = ValueNotifier<double>(0);
    addTearDown(coordinator.dispose);
    addTearDown(keyboard.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        home: ValueListenableBuilder<double>(
          valueListenable: keyboard,
          builder: (context, inset, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(viewInsets: EdgeInsets.only(bottom: inset)),
            child: AppVoiceAssistantOverlay(
              navigatorKey: key,
              coordinator: coordinator,
              preferences: preferences,
              debugForceVisible: true,
              child: const Scaffold(body: SizedBox.expand()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final mascot = find.byKey(const Key('app_voice_mascot'));
    expect(mascot.hitTestable(), findsOneWidget);
    keyboard.value = 340;
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(mascot).dy, lessThanOrEqualTo(844 - 340));
    await tester.tap(mascot);
    await tester.pump();
    expect(coordinator.expanded, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'voice modes preserve the underlying app and show both transcript sides',
    (tester) async {
      final key = GlobalKey<NavigatorState>();
      final client = _FakeClient();
      final coordinator = AppVoiceCoordinator(
        profileNameLoader: (_) async => 'Sunny',
        navigatorKey: key,
        client: client,
        speech: _FakeSpeech(),
      );
      addTearDown(coordinator.dispose);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          home: AppVoiceAssistantOverlay(
            navigatorKey: key,
            coordinator: coordinator,
            debugForceVisible: true,
            child: const Scaffold(
              body: Text('原本的 App 畫面', key: Key('original_app')),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('app_voice_mascot')));
      await tester.pump();
      client.controller.add(
        const AppVoiceEvent('user_transcript', {
          'text': 'Do I have any date invitations?',
          'final': true,
        }),
      );
      client.controller.add(
        const AppVoiceEvent('assistant_reply', {
          'response_id': 'ui-response',
          'text': 'Let me check.',
        }),
      );
      await tester.pump();
      client.controller.add(
        const AppVoiceEvent('assistant_transcript', {
          'response_id': 'ui-response',
          'text': 'You have one date invitation from Sunny.',
        }),
      );
      await tester.pump();
      expect(find.text('Do I have any date invitations?'), findsNothing);
      expect(
        find.text('You have one date invitation from Sunny.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('app_voice_expand')));
      await tester.pump();
      expect(find.byKey(const Key('app_voice_fullscreen')), findsOneWidget);
      expect(
        find.byKey(const Key('app_voice_mascot')).hitTestable(),
        findsNothing,
      );
      expect(find.byKey(const Key('original_app')), findsOneWidget);
      expect(find.text('Do I have any date invitations?'), findsOneWidget);
      expect(
        find.text('You have one date invitation from Sunny.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('app_voice_minimize')));
      await tester.pump();
      expect(find.byKey(const Key('app_voice_bubble')), findsOneWidget);
      expect(coordinator.conversation.length, 2);
      await coordinator.stopAndCollapse();
      expect(coordinator.conversation, isEmpty);
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('voice caption opens as an editable unpublished post draft', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CreatePostPage(
          userId: 'test-user-id',
          userName: '小歌',
          initialCaption: '今天去了海邊，想把風和浪花記下來。',
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('今天去了海邊'), findsOneWidget);
    expect(AppVoiceScopeRegistry.instance.context.scope, 'post');
    final result = await AppVoiceScopeRegistry.instance.current!
        .executeVoiceAction(
          const AppVoiceAction(
            actionId: 'publish-1',
            intent: 'post.request_publish',
            scope: 'post',
            baseRevision: 0,
            confirmed: true,
          ),
        );
    expect(result.success, isFalse);
    expect(result.message, contains('圖片'));
  });

  testWidgets('voice can add the three newest photos to the current draft', (
    tester,
  ) async {
    var requestedCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: CreatePostPage(
          userId: 'test-user-id',
          userName: '小歌',
          initialCaption: '最近的三張照片。',
          recentPhotoPicker: (count) async {
            requestedCount = count;
            return <XFile>[
              XFile('/tmp/recent-1.jpg'),
              XFile('/tmp/recent-2.jpg'),
              XFile('/tmp/recent-3.jpg'),
            ];
          },
        ),
      ),
    );
    await tester.pump();

    final result = await AppVoiceScopeRegistry.instance.current!
        .executeVoiceAction(
          const AppVoiceAction(
            actionId: 'recent-photos',
            intent: 'post.select_recent_photos',
            scope: 'post',
            baseRevision: 0,
            confirmed: true,
            arguments: <String, dynamic>{'count': 3},
          ),
        );
    await tester.pump();

    expect(result.success, isTrue);
    expect(result.message, contains('3 張'));
    expect(requestedCount, 3);
    expect(AppVoiceScopeRegistry.instance.context.mediaCount, 3);
    expect(AppVoiceScopeRegistry.instance.context.canPublish, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('recent-photo voice action can open a draft and select photos', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AppVoiceActionResult? selectionResult;
    await tester.pumpWidget(
      MaterialApp(
        home: CreatePostPage(
          userId: 'new-photo-draft-user',
          userName: '小歌',
          initialRecentPhotoCount: 3,
          onInitialRecentPhotoResult: (result) => selectionResult = result,
          recentPhotoPicker: (count) async => <XFile>[
            for (var index = 0; index < count; index++)
              XFile('/tmp/open-recent-$index.jpg'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(selectionResult?.success, isTrue);
    expect(AppVoiceScopeRegistry.instance.context.mediaCount, 3);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('voice can select the exact newest-photo position', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    List<int>? requestedPositions;
    await tester.pumpWidget(
      MaterialApp(
        home: CreatePostPage(
          userId: 'positioned-photo-user',
          userName: '小歌',
          positionedPhotoPicker: (positions) async {
            requestedPositions = positions;
            return <XFile>[XFile('/tmp/newest-position-3.jpg')];
          },
        ),
      ),
    );
    await tester.pump();

    final result = await AppVoiceScopeRegistry.instance.current!
        .executeVoiceAction(
          const AppVoiceAction(
            actionId: 'positioned-photo',
            intent: 'post.select_recent_photos',
            scope: 'post',
            baseRevision: 0,
            confirmed: true,
            arguments: <String, dynamic>{
              'positions': <int>[3],
            },
          ),
        );
    await tester.pump();

    expect(result.success, isTrue, reason: result.message);
    expect(result.message, contains('第 3 張'));
    expect(requestedPositions, <int>[3]);
    expect(AppVoiceScopeRegistry.instance.context.mediaCount, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('profile voice patch fills only the supported draft fields', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileEditPage(
          userId: null,
          userData: const <String, dynamic>{
            'name': '原本暱稱',
            'phone': '0911111111',
            'age': 25,
            'region': '台北市',
            'userinfo': '',
          },
          initialVoicePatch: const <String, dynamic>{
            'name': '海邊旅人',
            'phone': '0922222222',
            'age': 28,
            'region': '台東縣',
            'userinfo': '喜歡海風與籃球。',
            'email': 'must-not-be-applied@example.com',
          },
          onProfileUpdated: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('海邊旅人'), findsOneWidget);
    expect(find.text('0922222222'), findsOneWidget);
    expect(find.text('28'), findsOneWidget);
    expect(find.text('喜歡海風與籃球。'), findsOneWidget);
    expect(find.text('must-not-be-applied@example.com'), findsNothing);
    expect(AppVoiceScopeRegistry.instance.context.scope, 'profile');
  });
  draftExperienceTests();
}

void draftExperienceTests() {
  test('recovery options are specific and never offer an automatic resend', () {
    expect(voiceNextSteps('risk_cooldown').map((s) => s.action), [
      'cooldown',
      'delivery',
    ]);
    expect(voiceNextSteps('delivery_unknown').map((s) => s.action), [
      'delivery',
    ]);
    expect(voiceNextSteps('agent_quota_exhausted').map((s) => s.action), [
      'quota',
      'calendar',
    ]);
    expect(voiceNextSteps('unrelated_error'), isEmpty);
  });

  testWidgets(
    'draft card shows corrections and sends only changed fields on a narrow phone',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey<NavigatorState>();
      final preferences = AppVoicePreferences();
      await preferences.load();
      final client = _FakeClient()
        ..taskSupport = true
        ..structuredConfirmation = true;
      final coordinator = AppVoiceCoordinator(
        navigatorKey: key,
        client: client,
        speech: _FakeSpeech(),
        preferences: preferences,
      )..expanded = true;
      addTearDown(coordinator.dispose);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          home: AppVoiceAssistantOverlay(
            navigatorKey: key,
            coordinator: coordinator,
            preferences: preferences,
            debugForceVisible: true,
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );
      client.controller.add(
        const AppVoiceEvent('task_update', {
          'task': {
            'task_ref': 'task_draft',
            'batch_ref': 'batch_draft',
            'title': '傳送聊天訊息',
            'capability_id': 'chat.request_send',
            'status': 'waiting_confirmation',
            'stage': 'waiting_confirmation',
            'revision': 4,
            'cancellable': true,
            'draft': {
              'summary': '傳給小美：週六喝咖啡？',
              'editable': true,
              'values': {'contact_name': '小美', 'message': '週六喝咖啡？'},
              'changed_fields': ['contact_name'],
            },
            'interaction': {
              'kind': 'form',
              'prompt': '可以直接改口',
              'fields': [
                {
                  'key': 'contact_name',
                  'label': '對象',
                  'type': 'string',
                  'value': '小美',
                },
                {
                  'key': 'message',
                  'label': '訊息內容',
                  'type': 'string',
                  'value': '週六喝咖啡？',
                },
              ],
            },
          },
        }),
      );
      client.controller.add(
        const AppVoiceEvent('confirmation_required', {
          'confirmation_id': 'confirmation-new',
          'task_id': 'draft',
          'phrase': '確認傳送',
          'spoken_prompt': '傳給小美，請確認最新內容。',
        }),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final summary = find.byKey(
        const ValueKey('voice_draft_summary_task_draft'),
      );
      await tester.tap(find.byKey(const Key('app_voice_expand')));
      await tester.pump();
      if (summary.evaluate().isEmpty) {
        await tester.tap(find.byKey(const Key('app_voice_task_header')));
        await tester.pump();
      }
      expect(summary, findsOneWidget);
      expect(find.text('剛修改：對象'), findsOneWidget);
      final task = coordinator.tasks.single;
      coordinator.pauseDraft(task);
      expect(client.taskInteractions.last.$1, 'pause');
      expect(client.taskInteractions.last.$3, 4);
      coordinator.confirmDraft(task);
      expect(
        client.confirmationResponses.single['confirmation_id'],
        'confirmation-new',
      );
      // The dialog must submit a patch, not echo and overwrite unchanged fields.
      final edit = find.byKey(const ValueKey('app_voice_edit_task_draft'));
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('app_voice_task_field_message')),
        '星期日喝咖啡？',
      );
      await tester.tap(find.byKey(const Key('app_voice_task_edit_submit')));
      await tester.pumpAndSettle();
      expect(client.taskInteractions.last.$1, 'input');
      expect(client.taskInteractions.last.$4, {'message': '星期日喝咖啡？'});
      expect(tester.takeException(), isNull);
      client.controller.add(
        const AppVoiceEvent('confirmation_expired', {
          'confirmation_id': 'confirmation-new',
        }),
      );
      await tester.pump();
      coordinator.confirmDraft(task);
      expect(client.confirmationResponses, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
