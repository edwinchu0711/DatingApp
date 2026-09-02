import 'package:dating_app/widgets/chat_choice_controls.dart';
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
