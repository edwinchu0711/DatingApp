import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dating_app/pages/agent_quota_page.dart';
import 'package:dating_app/pages/ayue_memory_page.dart';
import 'package:dating_app/services/agent_quota_service.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/custom_widgets/animated_widgets.dart';
import 'package:dating_app/widgets/custom_widgets/glass_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/preference_source_fixture.dart';

const _writeScreenshots = bool.fromEnvironment(
  'UX_SCREENSHOTS',
  defaultValue: false,
);
bool _fixtureFontsLoaded = false;

http.Response _jsonResponse(Object body) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    200,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

Future<void> _loadFixtureFonts(WidgetTester tester) async {
  if (_fixtureFontsLoaded) return;
  await tester.runAsync(() async {
    await (FontLoader(
      'NotoSansTC',
    )..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  _fixtureFontsLoaded = true;
}

/// Visual review fixture only. These images use fake service responses and do
/// not represent an authenticated account or a production E2E flow.
void main() {
  testWidgets(
    'FloatingNavBar exposes selected semantics and keyboard actions',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      var semanticsDisposed = false;
      void disposeSemantics() {
        if (semanticsDisposed) return;
        semanticsDisposed = true;
        semanticsHandle.dispose();
      }

      addTearDown(disposeSemantics);
      SharedPreferences.setMockInitialValues({});
      final themeProvider = ThemeProvider();
      addTearDown(themeProvider.dispose);
      var selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider.value(
            value: themeProvider,
            child: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: FloatingNavBar(
                  selectedIndex: selected,
                  onSelected: (index) => setState(() => selected = index),
                  items: const [
                    FloatingNavItem(icon: Icons.home_outlined, label: '首頁'),
                    FloatingNavItem(
                      icon: Icons.auto_awesome_outlined,
                      label: '阿月',
                    ),
                    FloatingNavItem(icon: Icons.person_outline, label: '我的'),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final homeFinder = find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == '首頁',
      );
      expect(homeFinder, findsOneWidget);
      final homeSemantics = tester.getSemantics(homeFinder);
      expect(homeSemantics.label, '首頁');
      final homeData = homeSemantics.getSemanticsData();
      expect(homeData.flagsCollection.isSelected, ui.Tristate.isTrue);
      expect(homeData.hasAction(ui.SemanticsAction.tap), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focusedSecond = tester.widget<Container>(
        find.byKey(const ValueKey('floating-nav-focus-1')),
      );
      expect((focusedSecond.decoration! as BoxDecoration).border, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(selected, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(selected, 2);
      final mineFinder = find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == '我的',
      );
      expect(mineFinder, findsOneWidget);
      final mineSemantics = tester.getSemantics(mineFinder);
      expect(
        mineSemantics.getSemanticsData().flagsCollection.isSelected,
        ui.Tristate.isTrue,
      );
      // Dispose before the test framework's end-of-test semantics verification.
      disposeSemantics();
    },
  );

  testWidgets('reduced motion stops loading loops and rotating labels', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Column(
            children: [
              TypingIndicator(label: '正在載入'),
              AppLoadingIndicator(showImage: false),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(loadingLabels.first), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text(loadingLabels.first), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'memory and quota layouts stay within compact large-text viewport',
    (tester) async {
      final previousUser = AppSession.instance.user,
          previousMode = AppSession.instance.mode;
      AppSession.instance.user = {r'$id': 'fixture-user'};
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      await _loadFixtureFonts(tester);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final memoryApi = AyueV3ApiService(
        agentJwtProvider: () async => 'fixture-owner-jwt',
        baseUrl: 'https://service.misproject.us.ci',
        client: MockClient((request) async {
          if (request.url.path == '/api/profile/preferences/bootstrap/source') {
            return _jsonResponse(
              preferenceSourceFixture([
                {
                  'key': 'coffee',
                  'label': '喜歡安靜的咖啡店',
                  'stance': 'require',
                  'category': '生活',
                },
                {
                  'key': 'weekend',
                  'label': '週末偏好慢慢散步',
                  'stance': 'require',
                  'category': '活動',
                },
              ]),
            );
          }
          if (request.url.path == '/api/relationship/memories') {
            return _jsonResponse({
              'memories': [
                {
                  'memory_id': 'memory-1',
                  'other_user_id': 'other-user',
                  'other_display_name': '小安',
                  'topic': '相處方式',
                  'statement': '在熟悉的地方聊天，會比較自在。',
                  'schema_version': 1,
                  'facets': [
                    {
                      'facet_id': 'facet-1',
                      'text': '喜歡先聽對方分享，再慢慢回應。',
                      'updated_at': 1,
                    },
                    {
                      'facet_id': 'facet-2',
                      'text': '下雨天適合安排室內行程。',
                      'updated_at': 1,
                    },
                  ],
                  'version': 1,
                  'updated_at': 1,
                },
              ],
            });
          }
          return _jsonResponse(<String, dynamic>{});
        }),
      );

      await _render(
        tester,
        const Size(390, 844),
        1.15,
        AyueMemoryPage(userId: 'fixture-user', api: memoryApi),
        'ayue-memory-phone.png',
      );
      await tester.pumpWidget(const SizedBox.shrink());

      await _render(
        tester,
        const Size(900, 800),
        1,
        AyueMemoryPage(
          userId: 'fixture-user',
          otherUserName: '小安',
          api: memoryApi,
        ),
        'ayue-memory-desktop.png',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      memoryApi.dispose();

      await _render(
        tester,
        const Size(900, 800),
        1,
        AgentQuotaPage(service: _FixtureQuotaService()),
        'agent-quota-desktop.png',
      );
      await tester.pumpWidget(const SizedBox.shrink());

      await _render(
        tester,
        const Size(390, 844),
        1.15,
        AgentQuotaPage(service: _FixtureQuotaService()),
        'agent-quota-phone.png',
      );
    },
  );
}

Future<void> _render(
  WidgetTester tester,
  Size size,
  double textScale,
  Widget child,
  String filename,
) async {
  tester.view.physicalSize = size;
  final boundaryKey = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: _fixtureTheme(),
      home: MediaQuery(
        data: MediaQueryData(
          disableAnimations: true,
          textScaler: TextScaler.linear(textScale),
        ),
        child: RepaintBoundary(key: boundaryKey, child: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);

  if (_writeScreenshots) {
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final outputDirectory = Directory('/tmp/graduate-project-ux-fixtures');
      await outputDirectory.create(recursive: true);
      final output = File('${outputDirectory.path}/$filename');
      await output.writeAsBytes(data!.buffer.asUint8List(), flush: true);
      image.dispose();
      // Keep the path visible in the test log so the reviewer can open the fixture.
      // ignore: avoid_print
      print('UX fixture (fake data, not account E2E): ${output.path}');
    });
  }
}

ThemeData _fixtureTheme() {
  final base = AppTheme.getThemeData(ThemeType.etherealDrift);
  final textTheme = base.textTheme.apply(fontFamily: 'NotoSansTC');
  final buttonTextStyle = WidgetStatePropertyAll<TextStyle?>(
    const TextStyle(fontFamily: 'NotoSansTC'),
  );
  return base.copyWith(
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(textStyle: buttonTextStyle),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: (base.outlinedButtonTheme.style ?? const ButtonStyle()).copyWith(
        textStyle: buttonTextStyle,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: base.elevatedButtonTheme.style?.copyWith(
        textStyle: buttonTextStyle,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(textStyle: buttonTextStyle),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: 'NotoSansTC',
      ),
    ),
  );
}

class _FixtureQuotaService extends AgentQuotaService {
  final Map<String, dynamic> _quota = {
    'infinity': false,
    'remaining_percent': 72,
    'used_tokens': 42000,
    'refill_time': '00:00',
    'matching_tokens': 18500,
    'private_tokens': 9200,
    'voice_tokens': 4300,
  };

  @override
  Future<Map<String, dynamic>> load({bool forceFresh = false}) async =>
      Map.of(_quota);
}
