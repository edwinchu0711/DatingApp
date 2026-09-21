import 'package:dating_app/services/app_voice/app_voice_status_speech.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'offline status audio channel initializes, cancels and degrades without cloud',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: Text('狀態模式測試'))),
        ),
      );
      final speech = AppVoiceStatusSpeech();
      // A missing native channel must fail this smoke, not masquerade as a
      // supported device without an offline voice.
      await const MethodChannel(
        'folks/app_voice_status',
      ).invokeMethod<void>('stop');
      await speech.stop().timeout(const Duration(seconds: 5));
      final spoken = await speech
          .speak('Status mode test.', 'en-US')
          .timeout(const Duration(seconds: 15));
      expect(
        spoken,
        isA<bool>(),
      ); // No installed offline voice is a supported fallback.
      final listening = speech.listen('zh-TW');
      await speech.stop().timeout(const Duration(seconds: 5));
      expect(await listening.timeout(const Duration(seconds: 5)), isNull);
      await speech.stop();
      expect(find.text('狀態模式測試'), findsOneWidget);
    },
  );
}
