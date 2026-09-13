import 'package:dating_app/widgets/app_onboarding_dialog.dart';
import 'package:dating_app/widgets/decline_reason_dialog.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('personality response keeps only two non-empty answer templates', () {
    final response = PersonalityChatResponse.fromJson({
      'reply': '你會怎麼做？',
      'is_complete': false,
      'answer_templates': ['先觀察', '', '主動加入', '第三個答案'],
    });

    expect(response.answerTemplates, ['先觀察', '主動加入']);
  });

  testWidgets('decline dialog returns candidate-specific reasons', (
    tester,
  ) async {
    List<String>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showDeclineReasonDialog(
                  context,
                  reasons: const ['近期情境：喜歡夜生活', '價值觀：重視自由'],
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('要記住這次婉拒的原因嗎？'), findsOneWidget);

    expect(find.byType(TextField), findsNothing);
    expect(find.text('先不拒絕'), findsOneWidget);
    await tester.tap(find.text('喜歡夜生活'));
    await tester.pump();
    await tester.tap(find.text('記錄原因並婉拒'));
    await tester.pumpAndSettle();

    expect(result, ['近期情境：喜歡夜生活']);
  });

  testWidgets('onboarding presents all five guide steps', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAppOnboardingDialog(context),
              child: const Text('guide'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('guide'));
    await tester.pumpAndSettle();
    expect(find.text('聊天：回到聊天歷史'), findsOneWidget);

    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('配對：和阿月聊聊'), findsOneWidget);

    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('越聊越懂你，遇到機會就幫你牽線'), findsOneWidget);

    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('個人：更新你的資料'), findsOneWidget);

    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('悄悄話：需要時，讓阿月陪你社交'), findsOneWidget);

    await tester.tap(find.text('開始使用'));
    await tester.pumpAndSettle();
    expect(find.text('悄悄話：需要時，讓阿月陪你社交'), findsNothing);
  });
}
