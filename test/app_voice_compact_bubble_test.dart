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
  testWidgets(
    'compact voice has a smaller outlined bubble and scales long text',
    (tester) async {
      final host = await _pumpVoice(
        tester,
        size: const Size(390, 844),
        expanded: true,
        onPressed: () {},
      );
      final bubble = find.byKey(const Key('app_voice_bubble'));
      expect(tester.getSize(bubble).width, lessThanOrEqualTo(264));
      final shortText = tester.widget<Text>(
        find.byKey(const Key('app_voice_message')),
      );
      expect(shortText.style!.fontSize, 15);
      final card = tester.widget<Material>(
        find.byKey(const Key('app_voice_compact_card')),
      );
      expect(
        (card.shape! as RoundedRectangleBorder).side.width,
        greaterThan(0),
      );
      host.coordinator.assistantReply = List.filled(
        12,
        '我會請配對阿月查詢當天高雄有哪些活動，整理時間和地點給你。',
      ).join();
      host.coordinator.notifyListeners();
      await tester.pump();
      final longText = tester.widget<Text>(
        find.byKey(const Key('app_voice_message')),
      );
      expect(longText.style!.fontSize, 13);
      expect(tester.getSize(bubble).height, lessThanOrEqualTo(248));
      expect(
        find.descendant(
          of: bubble,
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
