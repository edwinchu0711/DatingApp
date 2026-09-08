import 'dart:async';

import 'package:dating_app/services/chat_image_prefetcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'limits different image downloads to three and deduplicates ids',
    (tester) async {
      final gates = <String, Completer<void>>{};
      final started = <String>[];
      var running = 0;
      var peak = 0;
      final controller = ChatImagePrefetcher(
        prefetch: (id) async {
          started.add(id);
          running++;
          if (running > peak) peak = running;
          await (gates[id] = Completer<void>()).future;
          running--;
        },
      );
      controller.setVisible(true);
      controller.schedule(['a', 'a', 'b', 'c', 'd', 'e']);
      expect(started, ['a', 'b', 'c']);
      gates['a']!.complete();
      await tester.pump();
      expect(started, ['a', 'b', 'c', 'd']);
      expect(peak, 3);
      controller.schedule(['a', 'b', 'c', 'd', 'e']);
      controller.dispose();
      for (final gate in gates.values) {
        if (!gate.isCompleted) gate.complete();
      }
      await tester.pump();
      expect(started.where((id) => id == 'a').length, 1);
      expect(started, isNot(contains('e')));
    },
  );

  testWidgets('new viewport intent replaces queued old images', (tester) async {
    final gates = <String, Completer<void>>{};
    final started = <String>[];
    final controller = ChatImagePrefetcher(
      maxConcurrent: 1,
      prefetch: (id) {
        started.add(id);
        return (gates[id] = Completer<void>()).future;
      },
    );
    controller.setVisible(true);
    controller.schedule(['old-visible', 'old-offscreen']);
    controller.schedule(['new-visible', 'new-nearby']);
    gates['old-visible']!.complete();
    await tester.pump();
    expect(started, ['old-visible', 'new-visible']);
    controller.dispose();
    gates['new-visible']!.complete();
    await tester.pump();
    expect(started, isNot(contains('old-offscreen')));
    expect(started, isNot(contains('new-nearby')));
  });

  testWidgets('hidden pages pause queued work and resume current work only', (
    tester,
  ) async {
    final gates = <String, Completer<void>>{};
    final started = <String>[];
    final controller = ChatImagePrefetcher(
      maxConcurrent: 1,
      prefetch: (id) {
        started.add(id);
        return (gates[id] = Completer<void>()).future;
      },
    );
    controller.schedule(['a', 'b']);
    expect(started, isEmpty);
    controller.setVisible(true);
    controller.setVisible(false);
    gates['a']!.complete();
    await tester.pump();
    expect(started, ['a']);
    controller.schedule(['c']);
    controller.setVisible(true);
    expect(started, ['a', 'c']);
    controller.dispose();
    gates['c']!.complete();
    await tester.pump();
    controller.schedule(['d']);
    controller.setVisible(true);
    expect(started, ['a', 'c']);
  });

  testWidgets('a failed image does not stop the queue or create retry loops', (
    tester,
  ) async {
    final started = <String>[];
    final controller = ChatImagePrefetcher(
      maxConcurrent: 1,
      prefetch: (id) async {
        started.add(id);
        if (id == 'bad') throw StateError('offline');
      },
    );
    controller.setVisible(true);
    controller.schedule(['bad', 'good']);
    await tester.pump();
    expect(started, ['bad', 'good']);
    controller.dispose();
  });
}
