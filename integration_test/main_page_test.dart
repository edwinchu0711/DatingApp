import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:dating_app/main.dart' as app;

// 自動產生於：2026-03-23
// 路由框架：Navigator 1.0 — 測試路由請使用 Navigator.of(context).push()
// ✅ 未偵測到原生觸發按鈕
// ⚠️ 請審查所有 TODO 項目後再提交

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('MainPage Tests', () {
    // ── Level 1：頁面載入 ──────────────────
    testWidgets('main_page - 頁面載入測試', (WidgetTester tester) async {
      app.main();
      await tester.pumpAndSettle();
      // 此頁面無 AppBar
    });

    // ── Level 2：底部導航測試 ──────────────────
    testWidgets('main_page - 底部導航欄存在', (WidgetTester tester) async {
      app.main();
      await tester.pumpAndSettle();
      
      // 驗證底部導航項目存在
      // 注意：由於沒有 Key，使用文字尋找可能較脆弱
      // expect(find.byKey(const Key('chat_nav')), findsOneWidget);
      // expect(find.byKey(const Key('matching_nav')), findsOneWidget);
      // expect(find.byKey(const Key('settings_nav')), findsOneWidget);
    }, skip: true);

    // ── Level 3：導航切換測試 ──────────────────
    testWidgets('main_page - 底部導航切換', (WidgetTester tester) async {
      app.main();
      await tester.pumpAndSettle();
      
      // TODO: 測試點擊不同導航項目切換頁面
      // await tester.tap(find.byKey(const Key('matching_nav')));
      // await tester.pumpAndSettle();
      // expect(find.byType(MatchingPage), findsOneWidget);
      // 
      // await tester.tap(find.byKey(const Key('settings_nav')));
      // await tester.pumpAndSettle();
      // expect(find.byType(SettingsPage), findsOneWidget);
    }, skip: true);
  });
}