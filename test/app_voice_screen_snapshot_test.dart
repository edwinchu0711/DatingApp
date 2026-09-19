import 'dart:convert';
import 'package:dating_app/services/app_voice/app_voice_interaction.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_visible_choice_registry.dart';
import 'package:dating_app/widgets/chat_choice_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'screen describes the current confirmation without leaking its ID',
    (tester) async {
      final registry = AppVoiceVisibleChoiceRegistry.instance;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatChoiceControls(
              rawChoice: {
                'id': 'secret-choice-id',
                'state': 'pending',
                'expires_at':
                    DateTime.now()
                        .add(const Duration(minutes: 5))
                        .millisecondsSinceEpoch /
                    1000,
                'display': {'title': '套用探索結果', 'subtitle': '更新個人資料'},
              },
              processing: false,
              onSelected: (_, _) async {},
            ),
          ),
        ),
      );
      await tester.pump();
      final controls = registry.screenControls;
      expect(controls.single['title'], '套用探索結果');
      expect(controls.single['enabled'], isTrue);
      expect(controls.single['confirm_label'], '確認');
      expect(jsonEncode(controls), isNot(contains('secret-choice-id')));
      await registry.activate('confirm');
      expect(registry.screenControls, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('screen permission gates controls and composer state', () {
    const screen = {
      'controls': [
        {'kind': 'confirmation', 'title': '套用結果'},
      ],
      'composer': {'has_draft': true},
    };
    expect(
      const AppVoicePageContext(screen: screen).toJson().containsKey('screen'),
      isFalse,
    );
    final json = const AppVoicePageContext(
      screen: screen,
      permissions: {'screen_read': true},
    ).toJson();
    expect(json['screen']['composer']['has_draft'], isTrue);
  });

  testWidgets(
    'input snapshot reports draft presence without sending its contents',
    (tester) async {
      final interaction = AppVoiceInteractionController.instance;
      final controller = TextEditingController(text: 'private unsent draft');
      interaction.updateEnvironment(const Size(800, 600), reduceMotion: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppVoiceInteractionAnchor(
              anchorIds: const ['voice.chat.composer'],
              textController: controller,
              child: TextField(controller: controller),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(interaction.screenInputState['present'], isTrue);
      expect(interaction.screenInputState['has_draft'], isTrue);
      expect(
        jsonEncode(interaction.screenInputState),
        isNot(contains('private unsent draft')),
      );
      controller.clear();
      expect(interaction.screenInputState['has_draft'], isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      interaction.clearEnvironment();
      controller.dispose();
    },
  );
}
