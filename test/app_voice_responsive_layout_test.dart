import 'dart:async';
import 'dart:typed_data';

import 'package:dating_app/services/app_voice/app_voice_client.dart';
import 'package:dating_app/services/app_voice/app_voice_coordinator.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/services/app_voice/app_voice_speech.dart';
import 'package:dating_app/widgets/app_voice_assistant_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopClient implements AppVoiceClient {
  final StreamController<AppVoiceEvent> controller =
      StreamController<AppVoiceEvent>.broadcast();

  @override
  Stream<AppVoiceEvent> get events => controller.stream;

  @override
  bool get connected => false;

  @override
  String get consentVersion => 'responsive-layout-test';

  @override
  bool get supportsLiveAudio => false;

  @override
  bool get supportsFullDuplex => false;

  @override
  bool get supportsStructuredConfirmation => false;

  @override
  int get protocolVersion => 1;

  @override
  bool get supportsTasks => false;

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
  }) async {}

  @override
  void updateContext(AppVoicePageContext context) {}

  @override
  void sendUtterance(String text) {}

  @override
  void sendInterrupt() {}

  @override
  void sendScriptLine(String text) {}

  @override
  void sendConfirmationResponse({
    required String confirmationId,
    required String spokenPhrase,
  }) {}

  @override
  void sendAudio(Uint8List bytes) {}

  @override
  void endAudio() {}

  @override
  void sendActionResult(String actionId, AppVoiceActionResult result) {}

  @override
  void sendTaskCancel(String taskRef, {int? expectedRevision}) {}

  @override
  void sendTaskInteraction(
    String action,
    String taskRef, {
    int? expectedRevision,
    Map<String, dynamic>? values,
  }) {}

  @override
  Future<void> close() async {}

  @override
  Future<void> dispose() => controller.close();
}

class _NoopSpeech implements AppVoiceSpeechDriver {
  @override
  bool get listening => false;

  @override
  bool get usingFallback => false;

  @override
  bool get supportsLivePcm => false;

  @override
  bool get usingDuplex => false;

  @override
  bool get supportsDuplexInput => false;

  @override
  Future<bool> startOnDevice({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  }) async => false;

  @override
  Future<bool> startWakeWord({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  }) async => false;

  @override
  Future<bool> startGeminiFallback({
    required ValueChanged<Uint8List> onAudio,
    VoidCallback? onSpeechEnd,
  }) async => false;

  @override
  Future<bool> startBargeIn({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  }) async => false;

  @override
  Future<bool> startLiveDuplex({
    required ValueChanged<Uint8List> onAudio,
    ValueChanged<bool>? onCaptureState,
  }) async => false;

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> playGemini(Uint8List bytes) async {}

  @override
  Future<void> startLivePcm({int sampleRate = 24000}) async {}

  @override
  Future<void> addLivePcm(Uint8List bytes) async {}

  @override
  Future<void> finishLivePcm() async {}

  @override
  Future<void> stopPlayback() async {}

  @override
  Future<void> stopAll() async {}

  @override
  Future<void> dispose() async {}
}

Future<({AppVoiceCoordinator coordinator, _NoopClient client})> _pumpVoice(
  WidgetTester tester, {
  required Size size,
  required bool expanded,
  required VoidCallback onPressed,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final preferences = AppVoicePreferences();
  await preferences.load();
  final client = _NoopClient();
  final coordinator =
      AppVoiceCoordinator(
          navigatorKey: GlobalKey<NavigatorState>(),
          client: client,
          speech: _NoopSpeech(),
          preferences: preferences,
        )
        ..expanded = expanded
        ..message = '保留中的語音內容';
  addTearDown(coordinator.dispose);

  await tester.pumpWidget(
    MaterialApp(
      home: AppVoiceAssistantOverlay(
        navigatorKey: coordinator.navigatorKey,
        coordinator: coordinator,
        preferences: preferences,
        debugForceVisible: true,
        child: Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const Key('underlying-action'),
              onPressed: onPressed,
              child: const Text('原頁面按鈕'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return (coordinator: coordinator, client: client);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('wide fullscreen splits the live page and voice panel', (
    tester,
  ) async {
    var taps = 0;
    await _pumpVoice(
      tester,
      size: const Size(840, 600),
      expanded: true,
      onPressed: () => taps++,
    );

    await tester.tap(find.byKey(const Key('app_voice_expand')));
    await tester.pump();

    expect(find.byKey(const Key('app_voice_split_panel')), findsOneWidget);
    expect(find.byKey(const Key('app_voice_fullscreen')), findsOneWidget);
    final panel = tester.getSize(
      find.byKey(const Key('app_voice_split_panel')),
    );
    expect(panel.width, closeTo(360, .1));
    final page = tester.getSize(
      find.byKey(const Key('app_content_frame_content')),
    );
    expect(page.width, closeTo(480, .1));

    await tester.tap(find.byKey(const Key('underlying-action')));
    expect(taps, 1);
  });

  testWidgets('below the breakpoint keeps the existing fullscreen layout', (
    tester,
  ) async {
    await _pumpVoice(
      tester,
      size: const Size(839, 600),
      expanded: true,
      onPressed: () {},
    );

    await tester.tap(find.byKey(const Key('app_voice_expand')));
    await tester.pump();

    expect(find.byKey(const Key('app_voice_split_panel')), findsNothing);
    expect(find.byKey(const Key('app_voice_fullscreen')), findsOneWidget);
    expect(find.byKey(const Key('app_voice_fullscreen_layer')), findsOneWidget);
  });

  testWidgets('resizing across the breakpoint preserves voice content', (
    tester,
  ) async {
    final voice = await _pumpVoice(
      tester,
      size: const Size(1024, 768),
      expanded: true,
      onPressed: () {},
    );
    final coordinator = voice.coordinator;
    voice.client.controller.add(
      const AppVoiceEvent('user_transcript', <String, dynamic>{
        'text': '對話不會遺失',
        'final': false,
      }),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('app_voice_expand')));
    await tester.pump();
    expect(find.byKey(const Key('app_voice_split_panel')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('app_voice_split_panel'))).width,
      closeTo(409.6, .1),
    );

    expect(find.text('對話不會遺失'), findsOneWidget);

    tester.view.physicalSize = const Size(600, 1024);
    await tester.pump();
    expect(find.byKey(const Key('app_voice_split_panel')), findsNothing);
    expect(find.byKey(const Key('app_voice_fullscreen')), findsOneWidget);
    expect(find.text('對話不會遺失'), findsOneWidget);
    expect(coordinator.expanded, isTrue);

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pump();
    expect(find.byKey(const Key('app_voice_split_panel')), findsOneWidget);
    expect(find.text('對話不會遺失'), findsOneWidget);
    expect(coordinator.expanded, isTrue);
  });

  testWidgets('normal app content is capped on a wide viewport', (
    tester,
  ) async {
    await _pumpVoice(
      tester,
      size: const Size(1920, 1080),
      expanded: false,
      onPressed: () {},
    );

    final content = tester.getSize(
      find.byKey(const Key('app_content_frame_content')),
    );
    expect(content.width, closeTo(1200, .1));
    expect(find.byKey(const Key('app_voice_mascot')), findsOneWidget);
  });
}
