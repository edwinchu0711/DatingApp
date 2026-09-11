import 'dart:convert';
import 'dart:io';

import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/widgets/chat_choice_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> choice(String id, String state) => {
  'id': id,
  'state': state,
  'selected': state == 'confirmed' ? 'confirm' : null,
  'expires_at':
      DateTime.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch /
      1000,
};

void main() {
  test('hub-only choices survive parsing and serialization', () {
    final parsed = AyueChatChoice.tryParse({
      ...choice('hub-choice', 'pending'),
      'hub_only': true,
      'confirm_label': '接受邀請',
    });

    expect(parsed, isNotNull);
    expect(parsed!.hubOnly, isTrue);
    expect(parsed.toJson()['hub_only'], isTrue);
  });

  testWidgets(
    'resolved withdrawal and new search choice coexist after final response and reload',
    (tester) async {
      final decoder = AyueNdjsonDecoder();
      final events = decoder.add(
        utf8.encode(
          '${jsonEncode({
            'type': 'final',
            'response': {'reply': '目前提案已結束。要開始新的配對搜尋嗎？', 'match_state_changed': true, 'choice_resolution': choice('withdrawal', 'confirmed'), 'choice_prompt': choice('search', 'pending')},
          })}\n',
        ),
      );
      final response = events.single.response!;
      expect(response.matchStateChanged, isTrue);
      final oldChoice = response.choiceResolution!.toJson();
      final newChoice = response.choicePrompt!.toJson();
      final selections = <String>[];

      Widget history() => MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const Text('要撤回目前提案嗎？'),
              ChatChoiceControls(
                rawChoice: oldChoice,
                onSelected: (id, action) async => selections.add('$id:$action'),
              ),
              Text(response.reply),
              ChatChoiceControls(
                rawChoice: newChoice,
                onSelected: (id, action) async => selections.add('$id:$action'),
              ),
            ],
          ),
        ),
      );

      await tester.pumpWidget(history());
      expect(find.text('已選擇：確認'), findsOneWidget);
      expect(find.text('確認'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(selections, isEmpty); // Presenting step 2 never starts the search.
      await tester.tap(find.text('確認'));
      await tester.pump();
      expect(selections, ['search:confirm']);

      // Both projections survive serialized history reconstruction.
      final saved = jsonDecode(jsonEncode([oldChoice, newChoice])) as List;
      expect(AyueChatChoice.tryParse(saved.first)!.state, 'confirmed');
      expect(AyueChatChoice.tryParse(saved.last)!.id, 'search');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(history());
      expect(find.text('已選擇：確認'), findsOneWidget);
      expect(find.text('確認'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'public page applies old projection before adding new choice and does not navigate',
    () {
      final source = File('lib/pages/match_chat_page.dart').readAsStringSync();
      final send = source.substring(
        source.indexOf('Future<void> _sendMessage('),
        source.indexOf('Future<void> _sendChoice('),
      );
      expect(
        send.indexOf('_applyChoiceProjection(response.choiceResolution!)'),
        lessThan(
          send.indexOf("'choice_prompt': response.choicePrompt!.toJson()"),
        ),
      );
      expect(send, contains('_applyFinalState(response)'));
      expect(send, isNot(contains('Navigator.')));
      expect(send, isNot(contains('_openProposalRoom(')));
    },
  );
}
