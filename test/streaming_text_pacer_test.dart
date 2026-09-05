import 'package:dating_app/services/streaming_text_pacer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders the first grapheme immediately and paces the rest', (
    tester,
  ) async {
    var visible = '';
    final pacer = StreamingTextPacer(onText: (text) => visible = text);
    addTearDown(pacer.dispose);

    pacer.add('你好👨‍👩‍👧‍👦');
    expect(visible, '你');

    await tester.pump(const Duration(milliseconds: 25));
    expect(visible, '你好');
    await tester.pump(const Duration(milliseconds: 25));
    expect(visible, '你好👨‍👩‍👧‍👦');
  });

  testWidgets('drain completes only after every received grapheme is visible', (
    tester,
  ) async {
    var visible = '';
    var drained = false;
    final pacer = StreamingTextPacer(onText: (text) => visible = text);
    addTearDown(pacer.dispose);

    pacer.add('甲乙丙');
    pacer.drain().then((_) => drained = true);
    expect(visible, '甲');
    expect(drained, isFalse);

    await tester.pump(const Duration(milliseconds: 25));
    expect(visible, '甲乙');
    expect(drained, isFalse);
    await tester.pump(const Duration(milliseconds: 25));
    await tester.pump();
    expect(visible, '甲乙丙');
    expect(drained, isTrue);
  });
}
