import 'dart:ui' show PointerDeviceKind;

import 'package:dating_app/widgets/custom_title_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:window_manager/window_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('window_manager');
  final methodCalls = <String>[];

  setUp(() {
    methodCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          methodCalls.add(call.method);
          if (call.method == 'isMaximized') return false;
          if (call.method == 'isMinimized') return false;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('window caption buttons remain individually clickable', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizedBox(height: 32, child: CustomTitleBar())),
      ),
    );
    await tester.pump();

    final buttons = find.byType(WindowCaptionButton);
    expect(buttons, findsNWidgets(3));

    methodCalls.clear();
    await tester.tap(buttons.at(0));
    await tester.pump();
    await tester.tap(buttons.at(1));
    await tester.pump();
    await tester.tap(buttons.at(2));
    await tester.pump();

    expect(
      methodCalls,
      containsAllInOrder(['isMinimized', 'minimize', 'maximize', 'close']),
    );
  });

  testWidgets('hover highlight is limited to one caption button', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizedBox(height: 32, child: CustomTitleBar())),
      ),
    );
    await tester.pump();

    final buttons = find.byType(WindowCaptionButton);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(buttons.at(0)));
    await tester.pump();

    Color buttonBackground(int index) {
      final container = tester.widget<Container>(
        find
            .descendant(of: buttons.at(index), matching: find.byType(Container))
            .first,
      );
      return (container.decoration! as BoxDecoration).color!;
    }

    expect(buttonBackground(0), isNot(Colors.transparent));
    expect(buttonBackground(1), Colors.transparent);
    expect(buttonBackground(2), Colors.transparent);

    await mouse.removePointer();
  });
}
