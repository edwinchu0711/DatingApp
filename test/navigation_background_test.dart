import 'package:dating_app/navigation/app_page_route.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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

  test('Android keeps the predictive transition with a themed fallback', () {
    final theme = AppTheme.getThemeData(
      ThemeType.etherealDrift,
      otterDarkMode: false,
    );
    expect(
      theme.pageTransitionsTheme.builders[TargetPlatform.android],
      isA<PredictiveBackPageTransitionsBuilder>(),
    );
  });
}
