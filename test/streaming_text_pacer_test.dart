import 'package:dating_app/services/streaming_text_pacer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'one frame reveals the whole received burst without character pacing',
    (tester) async {
      final emissions = <String>[];
      final pacer = StreamingTextPacer(onText: emissions.add);
      addTearDown(pacer.dispose);

      pacer.add('你好👨‍👩‍👧‍👦');
      pacer.add('，這一整批都已經收到。');
      expect(emissions, isEmpty);
      await tester.pump();
      expect(emissions, ['你好👨‍👩‍👧‍👦，這一整批都已經收到。']);
      expect(pacer.visibleText, emissions.single);
      await tester.pump(const Duration(seconds: 2));
      expect(emissions, hasLength(1));
      pacer.add('\n接下來是模型兩秒後送來的一段。');
      await tester.pump();
      expect(emissions.last, '你好👨‍👩‍👧‍👦，這一整批都已經收到。\n接下來是模型兩秒後送來的一段。');
      expect(emissions, hasLength(2));
    },
  );

  testWidgets(
    'drain immediately flushes a large burst and does not replay later',
    (tester) async {
      var visible = '';
      var drained = false;
      var callbacks = 0;
      final pacer = StreamingTextPacer(
        onText: (text) {
          visible = text;
          callbacks++;
        },
      );
      addTearDown(pacer.dispose);

      final burst = List.filled(2000, '甲乙丙').join();
      pacer.add(burst);
      pacer.drain().then((_) => drained = true);
      expect(visible, burst);
      await tester.pump();
      expect(drained, isTrue);
      expect(callbacks, 1);
      await tester.pump(const Duration(seconds: 10));
      expect(callbacks, 1);
    },
  );

  testWidgets(
    'reset and dispose cancel queued frames and never issue late callbacks',
    (tester) async {
      final emissions = <String>[];
      final pacer = StreamingTextPacer(onText: emissions.add);
      pacer.add('discard this turn');
      pacer.reset();
      pacer.add('new turn');
      await tester.pump();
      expect(emissions, ['new turn']);
      pacer.add('must never appear');
      pacer.dispose();
      pacer.add('disposed');
      await pacer.drain();
      await tester.pump();
      expect(emissions, ['new turn']);
    },
  );
}
