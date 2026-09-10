import 'dart:async';
import 'package:dating_app/theme/app_typography.dart';

import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/widgets/intervention_widgets.dart';
import 'package:dating_app/widgets/report_user_sheet.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('receiver actions preserve backend label and order', (
    tester,
  ) async {
    final dispatched = <String>[];
    const directive = InterventionDirective(
      action: 'show_safety_card',
      showOptions: true,
      actionOptions: <InterventionActionOption>[
        InterventionActionOption(action: 'report_user', label: '先檢舉'),
        InterventionActionOption(action: 'dismiss', label: '稍後再說'),
        InterventionActionOption(action: 'block_user', label: '封鎖對方'),
        InterventionActionOption(action: 'leave_conversation', label: '離開聊天室'),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReceiverSafetyCard(
            directive: directive,
            onAction: (option) => dispatched.add(option.action),
          ),
        ),
      ),
    );

    final expectedLabels = <String>['先檢舉', '稍後再說', '封鎖對方', '離開聊天室'];
    final renderedLabels = find
        .descendant(
          of: find.byType(ReceiverSafetyCard),
          matching: find.byType(Text),
        )
        .evaluate()
        .map((element) => (element.widget as Text).data)
        .whereType<String>()
        .where(expectedLabels.contains)
        .toList();
    expect(renderedLabels, expectedLabels);

    for (final label in expectedLabels) {
      await tester.tap(find.text(label));
      await tester.pump();
    }
    expect(dispatched, <String>[
      'report_user',
      'dismiss',
      'block_user',
      'leave_conversation',
    ]);
  });

  testWidgets('sender modal keeps confirm and appeal enabled during cooldown', (
    tester,
  ) async {
    const directive = InterventionDirective(
      action: 'show_modal_warning',
      cooldownSeconds: 60,
      requireAcknowledgment: true,
      allowReportText: true,
      title: '先停一下',
      body: '請重新確認內容。',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SenderInterventionModal(
            directive: directive,
            onSubmitAppeal: (_) async {},
          ),
        ),
      ),
    );

    final confirm = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '確認'),
    );
    final appeal = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, '送出說明'),
    );
    expect(confirm.onPressed, isNotNull);
    expect(appeal.onPressed, isNotNull);
    expect(find.text('01:00'), findsNothing);
  });

  testWidgets(
    'receiver safety card reacts immediately and stays until closed',
    (tester) async {
      const directive = InterventionDirective(
        action: 'show_safety_info_card',
        title: '已加強保護這段對話',
        body: '這是一則新的安全提示。',
        showFeedbackButtons: true,
      );
      var visible = true;
      final submitted = <String>[];
      final responseGate = Completer<void>();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => visible
                  ? TransientReceiverSafetyCard(
                      interventionId: 'risk-new-1',
                      directive: directive,
                      onDismiss: () => setState(() => visible = false),
                      onSubmitFeedback: (feedback) async {
                        submitted.add(feedback);
                        await responseGate.future;
                      },
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      );

      expect(find.byType(ReceiverSafetyCard), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(ReceiverSafetyCard), findsOneWidget);

      await tester.tap(find.text('沒問題'));
      await tester.pump();
      expect(submitted, <String>['comfortable']);
      expect(find.textContaining('正在送出'), findsOneWidget);

      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(ReceiverSafetyCard), findsOneWidget);
      responseGate.complete();
      await tester.pumpAndSettle();
      expect(find.text('已收到你的回覆'), findsOneWidget);
      expect(find.byTooltip('關閉提示'), findsOneWidget);

      await tester.tap(find.byTooltip('關閉提示'));
      await tester.pump();
      expect(find.byType(ReceiverSafetyCard), findsNothing);
    },
  );

  testWidgets(
    'receiver safety card stays open when feedback submission fails',
    (tester) async {
      const directive = InterventionDirective(
        action: 'show_safety_info_card',
        title: '已加強保護這段對話',
        showFeedbackButtons: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransientReceiverSafetyCard(
              interventionId: 'risk-failed-feedback',
              directive: directive,
              onDismiss: () {},
              onSubmitFeedback: (_) async {
                throw StateError('offline');
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('有問題'));
      await tester.pump();
      expect(find.text('已收到你的回覆'), findsNothing);
      expect(find.text('沒問題'), findsOneWidget);
      expect(find.text('有問題'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      expect(find.byType(ReceiverSafetyCard), findsOneWidget);
    },
  );

  testWidgets('every non-blocking sender banner exposes a close button', (
    tester,
  ) async {
    const directive = InterventionDirective(
      action: 'show_reflection_banner',
      body: '好的對話建立在雙方都舒適的節奏上。',
    );
    var visible = true;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => visible
                ? SenderReflectionBanner(
                    directive: directive,
                    onDismiss: () => setState(() => visible = false),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );

    expect(find.text(directive.body!), findsOneWidget);
    expect(find.byTooltip('關閉提示'), findsOneWidget);
    await tester.tap(find.byTooltip('關閉提示'));
    await tester.pump();
    expect(find.text(directive.body!), findsNothing);
  });

  testWidgets(
    'person report sheet exposes six categories and 2000 char field',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: UserReportSheet())),
      );

      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(SystemInputField), findsOneWidget);
      expect(kUserReportReasonLabels, hasLength(6));
      for (final label in kUserReportReasonLabels.values) {
        expect(find.text(label), findsOneWidget);
      }
      final detailField = tester.widget<TextField>(find.byType(TextField));
      expect(detailField.maxLength, 2000);
      expect(detailField.style?.fontSize, AppFontSize.medium);

      var submit = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '送出檢舉'),
      );
      expect(submit.onPressed, isNull);
      await tester.tap(find.text('騷擾'));
      await tester.pump();
      submit = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '送出檢舉'),
      );
      expect(submit.onPressed, isNotNull);
    },
  );

  test('cooldown controller exposes server-provided remaining time', () {
    final controller = SenderCooldownController();
    addTearDown(controller.dispose);
    controller.start(41);

    expect(controller.isCooling, isTrue);
    expect(controller.remainingSeconds, 41);
    expect(controller.label, '冷卻中 00:41');

    controller.stop();
    expect(controller.isCooling, isFalse);
  });

  test('cooldown seconds round up instead of expiring early', () {
    final now = DateTime.utc(2026, 9, 1, 12);
    expect(
      SenderCooldownController.secondsRemainingBetween(
        now.add(const Duration(milliseconds: 999)),
        now,
      ),
      1,
    );
    expect(SenderCooldownController.secondsRemainingBetween(now, now), 0);
  });
}
