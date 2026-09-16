import 'package:dating_app/widgets/chat_choice_controls.dart';
import 'package:dating_app/services/app_voice/app_voice_visible_choice_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({
  required Map<String, dynamic> choice,
  bool processing = false,
  Future<void> Function(String, String)? onSelected,
  double width = 260,
  double screenWidth = 800,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: Size(screenWidth, 800)),
      child: Scaffold(
        body: Center(
          child: Container(
            key: const Key('ai-bubble'),
            width: width,
            padding: const EdgeInsets.all(12),
            child: ChatChoiceControls(
              rawChoice: choice,
              processing: processing,
              onSelected: onSelected,
            ),
          ),
        ),
      ),
    ),
  );
}

Map<String, dynamic> _choice(String state, {String? selected}) => {
  'id': 'choice-1',
  'state': state,
  'selected': selected,
  'expires_at':
      DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch /
      1000,
};

void main() {
  test('visible choice wording is flexible but rejects mixed intent', () {
    for (final phrase in <String>[
      '確認',
      '好啊',
      '可以',
      '沒問題',
      '幫我確認',
      '可以開始了',
      '幫我開始',
      '來吧',
      '那我們開始吧',
      '重新開始探索',
      '繼續吧',
      'OK',
    ]) {
      expect(appVoiceVisibleChoiceAction(phrase), 'confirm', reason: phrase);
    }
    for (final phrase in <String>[
      '取消',
      '先不要',
      '這次先不用',
      '這次不用',
      '先不用',
      '算了',
      '幫我取消',
    ]) {
      expect(appVoiceVisibleChoiceAction(phrase), 'cancel', reason: phrase);
    }
    expect(appVoiceVisibleChoiceAction('不要取消'), isNull);
    expect(appVoiceVisibleChoiceAction('好，但是先等等'), isNull);
  });

  testWidgets(
    'voice activation invokes the same visible button callback once',
    (tester) async {
      final selections = <String>[];
      await tester.pumpWidget(
        _host(
          choice: _choice('pending'),
          onSelected: (id, action) async => selections.add('$id:$action'),
        ),
      );
      await tester.pump();
      expect(
        AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice,
        isTrue,
      );

      final first = await AppVoiceVisibleChoiceRegistry.instance.activate(
        'confirm',
      );
      final repeated = await AppVoiceVisibleChoiceRegistry.instance.activate(
        'confirm',
      );

      expect(first.activated, isTrue);
      expect(repeated.status, AppVoiceVisibleChoiceStatus.none);
      expect(selections, <String>['choice-1:confirm']);
      expect(
        AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice,
        isFalse,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('voice activation refuses an ambiguous pair of visible choices', (
    tester,
  ) async {
    final selections = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              ChatChoiceControls(
                rawChoice: {..._choice('pending'), 'id': 'choice-a'},
                onSelected: (id, action) async => selections.add('$id:$action'),
              ),
              ChatChoiceControls(
                rawChoice: {..._choice('pending'), 'id': 'choice-b'},
                onSelected: (id, action) async => selections.add('$id:$action'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final result = await AppVoiceVisibleChoiceRegistry.instance.activate(
      'confirm',
    );

    expect(result.status, AppVoiceVisibleChoiceStatus.ambiguous);
    expect(selections, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'pending controls render inside the AI bubble in cancel-confirm order',
    (tester) async {
      String? selected;
      await tester.pumpWidget(
        _host(
          choice: _choice('pending'),
          onSelected: (id, action) async => selected = '$id:$action',
        ),
      );

      final controls = find.byType(ChatChoiceControls);
      expect(
        find.descendant(
          of: find.byKey(const Key('ai-bubble')),
          matching: controls,
        ),
        findsOneWidget,
      );
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('確認'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('取消')).dx,
        lessThan(tester.getTopLeft(find.text('確認')).dx),
      );

      await tester.tap(find.text('取消'));
      await tester.pump();
      expect(selected, 'choice-1:cancel');
    },
  );

  testWidgets(
    'processing and terminal states replace the buttons with small text',
    (tester) async {
      await tester.pumpWidget(
        _host(choice: _choice('pending'), processing: true),
      );
      expect(find.text('處理中…'), findsOneWidget);
      expect(find.text('取消'), findsNothing);
      expect(find.text('確認'), findsNothing);

      await tester.pumpWidget(
        _host(choice: _choice('confirmed', selected: 'confirm')),
      );
      await tester.pump();
      expect(find.text('已選擇：確認'), findsOneWidget);

      await tester.pumpWidget(_host(choice: _choice('auto_cancelled')));
      await tester.pump();
      expect(find.text('已自動取消'), findsOneWidget);

      await tester.pumpWidget(_host(choice: _choice('superseded')));
      await tester.pump();
      expect(find.text('已由新的確認取代'), findsOneWidget);
    },
  );

  testWidgets('expired pending choice permanently hides both actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        choice: {
          ..._choice('pending'),
          'expires_at':
              DateTime.now()
                  .subtract(const Duration(seconds: 1))
                  .millisecondsSinceEpoch /
              1000,
        },
      ),
    );
    await tester.pump();

    expect(find.text('此選擇已逾期'), findsOneWidget);
    expect(find.text('取消'), findsNothing);
    expect(find.text('確認'), findsNothing);
  });

  testWidgets('narrow bubbles wrap while preserving cancel before confirm', (
    tester,
  ) async {
    await tester.pumpWidget(_host(choice: _choice('pending'), width: 150));

    expect(
      tester.getTopLeft(find.text('取消')).dy,
      lessThan(tester.getTopLeft(find.text('確認')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone buttons are shorter while desktop sizing is unchanged', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(choice: _choice('pending'), screenWidth: 390),
    );
    final phoneCancelHeight = tester
        .getSize(find.widgetWithText(OutlinedButton, '取消'))
        .height;
    final phoneConfirmHeight = tester
        .getSize(find.widgetWithText(ElevatedButton, '確認'))
        .height;

    expect(phoneCancelHeight, 36);
    expect(phoneConfirmHeight, 36);

    await tester.pumpWidget(
      _host(choice: _choice('pending'), screenWidth: 800),
    );
    await tester.pump();
    final desktopCancelHeight = tester
        .getSize(find.widgetWithText(OutlinedButton, '取消'))
        .height;
    final desktopConfirmHeight = tester
        .getSize(find.widgetWithText(ElevatedButton, '確認'))
        .height;

    expect(desktopCancelHeight, greaterThan(phoneCancelHeight));
    expect(desktopConfirmHeight, greaterThan(phoneConfirmHeight));
  });
}
