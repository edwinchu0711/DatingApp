import 'dart:async';

import 'package:dating_app/services/visible_refresh_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('refreshes every five seconds only while visible', (
    tester,
  ) async {
    var calls = 0;
    final controller = VisibleRefreshController(
      interval: const Duration(seconds: 5),
      onRefresh: () async {
        calls++;
      },
    );

    controller.setVisible(true);
    await tester.pump();
    expect(calls, 1);

    await tester.pump(const Duration(milliseconds: 4999));
    expect(calls, 1);

    await tester.pump(const Duration(milliseconds: 1));
    expect(calls, 2);

    controller.setVisible(false);
    await tester.pump(const Duration(seconds: 10));
    expect(calls, 2);
    controller.dispose();
  });

  testWidgets('coalesces overlapping refreshes and refreshes on resume', (
    tester,
  ) async {
    var calls = 0;
    var gate = Completer<void>();
    final controller = VisibleRefreshController(
      interval: const Duration(seconds: 5),
      onRefresh: () {
        calls++;
        return gate.future;
      },
    );

    controller.setVisible(true);
    await tester.pump();
    expect(calls, 1);

    await tester.pump(const Duration(seconds: 10));
    expect(calls, 1);

    gate.complete();
    await tester.pump();
    gate = Completer<void>();
    controller.handleAppResumed();
    await tester.pump();
    expect(calls, 2);
    gate.complete();
    await tester.pump();
    controller.dispose();
  });
}
