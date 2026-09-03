import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dating_app/widgets/chat_composer_input.dart';
import 'package:dating_app/services/app_session.dart';

void main() {
  testWidgets('chat input grows to five lines and Enter is a newline action', (
    tester,
  ) async {
    final controller = TextEditingController();
    var sent = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatComposerInput(
            controller: controller,
            onSubmitted: (_) => sent++,
          ),
        ),
      ),
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.keyboardType, TextInputType.multiline);
    expect(field.textInputAction, TextInputAction.newline);
    expect(field.minLines, 1);
    expect(field.maxLines, 5);
    await tester.enterText(
      find.byType(TextField),
      'one\ntwo\n\nthree\nfour\nfive\nsix',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, 0);
    expect(controller.text, contains('two\n\nthree'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(sent, 1);
  });
  testWidgets(
    'composing text, blank text and offline mode cannot trigger send shortcut',
    (tester) async {
      final controller = TextEditingController(text: '中文');
      var sent = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatComposerInput(
              controller: controller,
              onSubmitted: (_) => sent++,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      controller.value = const TextEditingValue(
        text: '中文',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sent, 0);
      controller.text = '\n  \n';
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sent, 0);
      controller.text = 'message';
      AppSession.instance.user = {'\$id': 'alice'};
      AppSession.instance.mode = SessionMode.offline;
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(sent, 0);
      AppSession.instance.user = null;
      AppSession.instance.mode = SessionMode.signedOut;
    },
  );
}
