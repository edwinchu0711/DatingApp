import 'dart:io';
import 'dart:ui' as ui;

import 'package:dating_app/pages/about_app_page.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _writeScreenshots = bool.fromEnvironment(
  'UX_SCREENSHOTS',
  defaultValue: false,
);

bool _fontsLoaded = false;

void main() {
  testWidgets('About App explains the available product areas', (tester) async {
    await _loadFonts(tester);
    await tester.pumpWidget(_app(const AboutAppPage(), textScale: 1.35));
    await tester.pumpAndSettle();

    expect(find.text('關於 App'), findsOneWidget);
    expect(find.text('阿月 AI 陪聊'), findsOneWidget);
    expect(find.text('牽線邀請'), findsOneWidget);
    expect(find.text('兩人聊天'), findsOneWidget);
    expect(find.text('阿月悄悄話'), findsOneWidget);
    expect(find.text('個人動態'), findsOneWidget);
    expect(find.text('記憶可檢視與修正'), findsOneWidget);
    expect(find.text('語音輔助'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('About App fits phone and desktop visual fixtures', (
    tester,
  ) async {
    await _loadFonts(tester);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final fixture in const [
      (name: 'about-app-phone', size: Size(390, 844), scale: 1.35),
      (name: 'about-app-desktop', size: Size(900, 800), scale: 1.0),
    ]) {
      tester.view.physicalSize = fixture.size;
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        _app(
          RepaintBoundary(key: boundaryKey, child: const AboutAppPage()),
          textScale: fixture.scale,
        ),
      );
      await _precacheAboutAssets(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (fixture.name == 'about-app-desktop') {
        final first = tester.getTopLeft(
          find.byKey(const ValueKey('about-feature-阿月 AI 陪聊')),
        );
        final second = tester.getTopLeft(
          find.byKey(const ValueKey('about-feature-牽線邀請')),
        );
        expect(second.dx, greaterThan(first.dx));
        expect((second.dy - first.dy).abs(), lessThan(24));
      }

      if (_writeScreenshots) {
        await tester.runAsync(() async {
          final boundary =
              boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory('/tmp/graduate-project-ux-fixtures');
          await directory.create(recursive: true);
          final file = File('${directory.path}/${fixture.name}.png');
          await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
          image.dispose();
          // ignore: avoid_print
          print('UX fixture (fake data, not account E2E): ${file.path}');
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}

Future<void> _precacheAboutAssets(WidgetTester tester) async {
  final context = tester.element(find.byType(AboutAppPage));
  await tester.runAsync(() async {
    await precacheImage(
      const AssetImage('assets/images/otter_mascot_1.webp'),
      context,
    );
    await precacheImage(
      const AssetImage('assets/images/otter_background_light.webp'),
      context,
    );
  });
}

Widget _app(Widget child, {required double textScale}) {
  final base = AppTheme.getThemeData(ThemeType.etherealDrift);
  final textTheme = base.textTheme.apply(fontFamily: 'NotoSansTC');
  final buttonTextStyle = WidgetStatePropertyAll<TextStyle?>(
    const TextStyle(fontFamily: 'NotoSansTC'),
  );
  final theme = base.copyWith(
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(textStyle: buttonTextStyle),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: 'NotoSansTC',
      ),
    ),
  );
  return MaterialApp(
    theme: theme,
    home: MediaQuery(
      data: MediaQueryData(
        disableAnimations: true,
        textScaler: TextScaler.linear(textScale),
      ),
      child: child,
    ),
  );
}

Future<void> _loadFonts(WidgetTester tester) async {
  if (_fontsLoaded) return;
  await tester.runAsync(() async {
    await (FontLoader(
      'NotoSansTC',
    )..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  _fontsLoaded = true;
}
