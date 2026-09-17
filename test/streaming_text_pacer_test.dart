import 'package:characters/characters.dart';
import 'package:dating_app/services/streaming_text_pacer.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('bursts reveal graphemes gradually, including joined emoji', (
    tester,
  ) async {
    final emissions = <String>[];
    final pacer = StreamingTextPacer(onText: emissions.add);
    addTearDown(pacer.dispose);
    const text = '你好👨‍👩‍👧‍👦，這是一段平滑展開的文字。';
    pacer.add(text);
    await tester.pump();
    expect(emissions, ['你']);
    await frames(tester, 5);
    expect(pacer.visibleText.length, lessThan(text.length));
    await frames(tester, 40);
    expect(pacer.visibleText, text);
    for (final value in emissions) {
      expect(text.characters.take(value.characters.length).toString(), value);
    }
    final count = emissions.length;
    await frames(tester, 60);
    expect(emissions.length, count);
    pacer.add('接著說。');
    await tester.pump();
    expect(pacer.visibleText, '$text接');
    pacer.dispose();
  });

  testWidgets(
    'final drains smoothly with bounded tail and no later overwrite',
    (tester) async {
      final emissions = <String>[];
      var done = false;
      final pacer = StreamingTextPacer(onText: emissions.add);
      addTearDown(pacer.dispose);
      final text = List.filled(2000, '甲乙丙').join();
      pacer.add(text);
      pacer.drain().then((_) => done = true);
      await tester.pump();
      expect(done, isFalse);
      expect(emissions.single.length, lessThan(text.length));
      await frames(tester, 80);
      expect(done, isTrue);
      expect(pacer.visibleText, text);
      final count = emissions.length;
      await frames(tester, 80);
      expect(emissions.length, count);
    },
  );

  testWidgets('reset/dispose resolve a pending drain and cancel old frames', (
    tester,
  ) async {
    final emissions = <String>[];
    final pacer = StreamingTextPacer(onText: emissions.add);
    pacer.add('discard this turn');
    var resetDone = false;
    pacer.drain().then((_) => resetDone = true);
    pacer.reset();
    pacer.add('新回合');
    await tester.pump();
    expect(resetDone, isTrue);
    expect(emissions, ['新']);
    var disposedDone = false;
    pacer.drain().then((_) => disposedDone = true);
    pacer.dispose();
    await tester.pump();
    expect(disposedDone, isTrue);
    await frames(tester, 80);
    expect(emissions, ['新']);
  });
}
