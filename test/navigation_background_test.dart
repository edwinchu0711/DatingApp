import 'package:dating_app/navigation/app_page_route.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('card stays opaque while sliding in and out', (tester) async {
    final theme = AppTheme.getThemeData(ThemeType.etherealDrift);
    late NavigatorState navigator;
    const cardKey = ValueKey('sliding-card');
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Builder(
          builder: (context) {
            navigator = Navigator.of(context);
            return const Scaffold(body: Text('underlying'));
          },
        ),
      ),
    );
    navigator.push(
      AppPageRoute<void>(
        builder: (_) => const Scaffold(key: cardKey, body: Text('card')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final incomingX = tester.getTopLeft(find.byKey(cardKey)).dx;
    expect(incomingX, greaterThan(0));
    expect(incomingX, lessThan(800));
    expect(
      find.ancestor(
        of: find.byKey(cardKey),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(cardKey)).dx, closeTo(0, 0.1));
    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getTopLeft(find.byKey(cardKey)).dx, greaterThan(0));
    expect(
      find.ancestor(
        of: find.byKey(cardKey),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );
    await tester.pumpAndSettle();
    expect(find.text('underlying'), findsOneWidget);
  });

  testWidgets('app page routes keep live painting during system pop', (
    tester,
  ) async {
    late AppPageRoute<void> route;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              route = AppPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('next')),
              );
              Navigator.of(context).push(route);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(route.allowSnapshotting, isFalse);
    expect(find.text('next'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  test('every platform uses the same non-fading card transition', () {
    final theme = AppTheme.getThemeData(
      ThemeType.etherealDrift,
      otterDarkMode: false,
    );
    for (final platform in TargetPlatform.values) {
      expect(
        theme.pageTransitionsTheme.builders[platform],
        isA<AppPageTransitionsBuilder>(),
      );
    }
  });
}
