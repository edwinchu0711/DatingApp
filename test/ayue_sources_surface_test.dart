import 'package:dating_app/widgets/ayue_sources_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('source parser accepts only public http links and keeps five', () {
    final parsed = parseAyueSources([
      {'title': 'A', 'url': 'https://example.com/a'},
      {'title': 'A duplicate', 'url': 'https://example.com/a#details'},
      {'title': 'unsafe', 'url': 'javascript:alert(1)'},
      {'title': 'local', 'url': 'http://localhost/a'},
      {'title': 'B', 'url': 'https://events.example.org/b'},
      {'title': '', 'url': 'https://third.example.net/c'},
      {'title': 'D', 'url': 'https://fourth.example.com/d'},
      {'title': 'E', 'url': 'https://fifth.example.com/e'},
      {'title': 'F', 'url': 'https://sixth.example.com/f'},
    ]);

    expect(parsed, hasLength(5));
    expect(parsed.first.title, 'A');
    expect(parsed[2].title, 'third.example.net');
    expect(parsed.map((item) => item.uri.host), isNot(contains('localhost')));
  });

  testWidgets('sources stay compact, expand to five, and open exact url', (
    tester,
  ) async {
    Uri? opened;
    final sources = List.generate(5, (index) {
      final number = index + 1;
      return {
        'title': '活動來源 $number',
        'url': 'https://source$number.example.com/story?edition=$number',
      };
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AyueSourcesSurface(
            sources: sources,
            openSource: (uri) async {
              opened = uri;
              return true;
            },
          ),
        ),
      ),
    );

    expect(find.text('參考來源 · 5'), findsOneWidget);
    expect(find.text('活動來源 1'), findsNothing);
    await tester.tap(find.text('參考來源 · 5'));
    await tester.pump();
    expect(find.text('活動來源 1'), findsOneWidget);
    expect(find.text('活動來源 5'), findsOneWidget);

    await tester.tap(find.text('活動來源 4'));
    await tester.pump();
    expect(opened.toString(), 'https://source4.example.com/story?edition=4');
  });

  testWidgets('failed source opening shows a short message', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AyueSourcesSurface(
            sources: const [
              {'title': '來源', 'url': 'https://example.com/article'},
            ],
            openSource: (_) async => false,
          ),
        ),
      ),
    );

    await tester.tap(find.text('參考來源 · 1'));
    await tester.pump();
    await tester.tap(find.text('來源'));
    await tester.pump();
    expect(find.text('目前無法開啟這個參考來源，請稍後再試。'), findsOneWidget);
  });
}
