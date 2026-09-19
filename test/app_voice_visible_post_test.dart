import 'package:dating_app/services/app_voice/app_voice_interaction.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'covered and offscreen posts are scrolled into the usable viewport before tapping',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final preferences = AppVoicePreferences();
      await preferences.load();
      final interaction = AppVoiceInteractionController(
        preferences: preferences,
        delay: (_) async {},
      );
      final scroll = ScrollController();
      addTearDown(interaction.dispose);
      addTearDown(scroll.dispose);
      Widget tile(String id) => AppVoiceInteractionAnchor(
        controller: interaction,
        anchorIds: [id],
        child: GestureDetector(
          onTap: () {},
          child: Container(key: Key(id), height: 160, color: Colors.blue),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    children: [
                      const SizedBox(height: 600),
                      tile('first'),
                      const SizedBox(height: 350),
                      tile('third'),
                      const SizedBox(height: 500),
                    ],
                  ),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: 180,
                  child: GestureDetector(
                    onTap: () {},
                    child: const ColoredBox(color: Colors.red),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      interaction.updateEnvironment(const Size(400, 800), reduceMotion: false);
      await tester.pump();
      expect(interaction.hasVisibleAnchor(['first']), isFalse);
      expect(interaction.hasVisibleAnchor(['third']), isFalse);
      for (final id in ['first', 'third']) {
        final revealing = interaction.waitForAnchor(
          id,
          timeout: const Duration(seconds: 3),
        );
        await tester.pump();
        await tester.pumpAndSettle();
        expect(await revealing, isTrue);
        expect(scroll.offset, greaterThan(0));
        await interaction.animateTap(anchorIds: [id]);
        expect(interaction.position.dy, lessThan(620));
        expect(interaction.position.dy, greaterThan(0));
      }
      interaction.cancelVisuals();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
