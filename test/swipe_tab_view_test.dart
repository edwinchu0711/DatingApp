import 'package:dating_app/widgets/swipe_tab_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

void main() {
  testWidgets('programmatic main-tab changes animate before completing', (
    tester,
  ) async {
    var selected = 0;
    var completed = -1;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return SwipeTabView(
              index: selected,
              onChanged: (value) => setState(() => selected = value),
              onTransitionCompleted: (value) => completed = value,
              children: const [Text('0'), Text('1'), Text('2'), Text('3')],
            );
          },
        ),
      ),
    );

    update(() => selected = 3);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final page = tester
        .widget<PageView>(find.byType(PageView))
        .controller!
        .page!;
    expect(page, greaterThan(0));
    expect(page, lessThan(3));
    expect(completed, -1);
    await tester.pumpAndSettle();
    expect(completed, 3);
  });

  testWidgets(
    'main stack keeps a full viewport beside an offstage controller',
    (tester) async {
      expect(
        File('lib/pages/main_page.dart').readAsStringSync(),
        contains('fit: StackFit.expand'),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: SwipeTabView(
                    index: 0,
                    onChanged: (_) {},
                    children: const [Center(child: Text('visible tab'))],
                  ),
                ),
                const Offstage(child: SizedBox()),
              ],
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(PageView)), const Size(800, 600));
      expect(find.text('visible tab').hitTestable(), findsOneWidget);
    },
  );
  for (final mouse in [false, true]) {
    testWidgets(
      'swipes and navigation agree; page state survives mouse=$mouse',
      (tester) async {
        var selected = 1;
        late StateSetter update;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return Scaffold(
                  body: SwipeTabView(
                    index: selected,
                    onChanged: (index) => setState(() => selected = index),
                    children: const [
                      _CounterPage(),
                      Center(child: Text('matching')),
                      Center(child: Text('profile')),
                      Center(child: Text('settings')),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        Future<void> swipe(double dx) async {
          final gesture = await tester.startGesture(
            const Offset(400, 200),
            kind: mouse ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
          );
          await gesture.moveBy(Offset(dx / 2, 0));
          await tester.pump(const Duration(milliseconds: 16));
          await gesture.moveBy(Offset(dx / 2, 0));
          await gesture.up();
          await tester.pumpAndSettle();
        }

        await swipe(-600);
        expect(selected, 2);
        expect(find.text('profile').hitTestable(), findsOneWidget);
        await swipe(600);
        expect(selected, 1);
        update(() => selected = 0);
        await tester.pumpAndSettle();
        await tester.tap(find.text('count 0'));
        await tester.pump();
        await swipe(-600);
        expect(selected, 1);
        await swipe(600);
        expect(selected, 0);
        expect(find.text('count 1').hitTestable(), findsOneWidget);
        await swipe(600);
        expect(selected, 0);
        update(() => selected = 3);
        await tester.pumpAndSettle();
        expect(find.text('settings').hitTestable(), findsOneWidget);
        await swipe(-600);
        expect(selected, 3);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  }
}

class _CounterPage extends StatefulWidget {
  const _CounterPage();
  @override
  State<_CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends State<_CounterPage> {
  int count = 0;
  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      onPressed: () => setState(() => count++),
      child: Text('count $count'),
    ),
  );
}
