import 'package:dating_app/services/assistant_text_presentation.dart';
import 'package:dating_app/widgets/chat_choice_controls.dart';
import 'package:dating_app/widgets/custom_widgets/markdown_message_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(String text, {bool assistant = true, Widget? controls}) =>
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 268,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MarkdownMessageText(
                  key: const ValueKey('answer'),
                  text: text,
                  assistant: assistant,
                  color: Colors.black,
                  fontSize: 15,
                ),
                ?controls,
              ],
            ),
          ),
        ),
      ),
    );

void main() {
  test('venue lists separate name, exact distance, and description', () {
    const raw =
        '-- **koou coffee**(約 174 公尺)—老屋二樓，空間安靜。\n'
        '-- **森林咖啡**（1.2km）';
    expect(
      formatAssistantPresentation(raw),
      '- **koou coffee**  \n  距離約 174 公尺  \n  老屋二樓，空間安靜。\n'
      '- **森林咖啡**  \n  距離 1.2 km',
    );
    expect(raw, contains('(約 174 公尺)'));
  });

  test('numbering, link destinations, and distance qualifications survive', () {
    const raw =
        '12. [河岸咖啡](https://example.test/a--b)(距離你約 1,200 公尺，步行 15 分鐘) -- 靠窗座位';
    final result = formatAssistantPresentation(raw);
    expect(
      result,
      '12. [河岸咖啡](https://example.test/a--b)  \n'
      '    距離你約 1,200 公尺 · 步行 15 分鐘  \n    靠窗座位',
    );
    expect(formatAssistantPresentation(result), result);
  });

  test('ordinary parentheses, commands, code and links are not rewritten', () {
    const examples = [
      '這家店（週日公休），請先確認。',
      '今天跑步（5公里）很舒服。',
      '咖啡 A（1km）和咖啡 B（2km）都可以。',
      'git checkout -- file.dart',
      '`-- 店名 (300m)`',
      '[參考](https://example.test/(300m))',
      '- https://example.test/route/(300m)',
      '**路線** https://example.test/search?q=(300m)',
      '| **咖啡**（300m） | 安靜 |',
      '    -- code (300m)',
      '```text\n-- 店名 (300m)\n```',
      '````text\n```\n-- 店名 (300m)\n````',
      '1. **店名（300公尺）**',
    ];
    for (final value in examples) {
      expect(formatAssistantPresentation(value), value, reason: value);
    }
  });

  testWidgets('Markdown tables retain their rows and column associations', (
    tester,
  ) async {
    const raw = '| 地點 | 特色 |\n| --- | --- |\n| **咖啡**（300m） | 安靜 |';
    expect(formatAssistantPresentation(raw), raw);
    await tester.pumpWidget(host(raw));
    final table = tester.widget<Table>(find.byType(Table));
    expect(table.children, hasLength(2));
    expect(table.children.last.children, hasLength(2));
    expect(find.textContaining('300m', findRichText: true), findsOneWidget);
    expect(find.text('安靜', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('incomplete streamed distance is preserved until complete', () {
    expect(formatAssistantPresentation('-- **咖啡**（約 1.'), '- **咖啡**（約 1.');
    expect(
      formatAssistantPresentation('-- **咖啡**（約 1.2 公里）'),
      '- **咖啡**  \n  距離約 1.2 公里',
    );
    expect(
      formatAssistantPresentation('前一段\n--\n後一段'),
      '前一段\n\n---\n\n後一段',
    );
  });

  testWidgets('a bare double dash separates paragraphs without a heading', (
    tester,
  ) async {
    await tester.pumpWidget(host('前一段\n--\n後一段'));
    final firstParagraph = tester.widget<EditableText>(
      find.text('前一段', findRichText: true),
    );
    expect(firstParagraph.style.fontSize, 15);
    expect(firstParagraph.style.fontWeight, isNot(FontWeight.w700));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'assistant keeps the same renderer from plain token to final list',
    (tester) async {
      await tester.pumpWidget(host('好'));
      final renderer = tester.element(find.byType(MarkdownBody));
      await tester.pumpWidget(host('好，這裡有幾間：\n-- **森林咖啡**（300公尺）'));
      expect(
        identical(tester.element(find.byType(MarkdownBody)), renderer),
        isTrue,
      );
      final body = tester.widget<MarkdownBody>(find.byType(MarkdownBody));
      expect(body.data, contains('距離 300 公尺'));
      expect(body.data, isNot(contains('（300公尺）')));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('user text retains its existing literal appearance', (
    tester,
  ) async {
    const raw = '-- 店名（300公尺）';
    await tester.pumpWidget(host(raw, assistant: false));
    expect(find.text(raw), findsOneWidget);
    expect(find.byType(MarkdownBody), findsNothing);
  });

  testWidgets(
    'formatting changes only text and preserves confirmation action',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? selected;
      final choice = {
        'id': 'original-choice-id',
        'state': 'pending',
        'expires_at':
            DateTime.now()
                .add(const Duration(minutes: 5))
                .millisecondsSinceEpoch /
            1000,
      };
      await tester.pumpWidget(
        host(
          '1. **森林咖啡**（約 1.2 公里）—適合安靜聊天。',
          controls: ChatChoiceControls(
            rawChoice: choice,
            onSelected: (id, action) async {
              selected = '$id:$action';
            },
          ),
        ),
      );
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('確認'), findsOneWidget);
      await tester.tap(find.text('確認'));
      await tester.pump();
      expect(selected, 'original-choice-id:confirm');
      expect(choice['state'], 'pending');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
