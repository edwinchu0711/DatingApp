import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:dating_app/main.dart' as app;

// 自動產生於：2026-03-23
// 路由框架：Navigator 1.0 — 測試路由請使用 Navigator.of(context).push()
// ⚠️ 偵測到 1 個原生觸發按鈕（已自動處理）：
// - google_sign_in（Google 登入）→ MOCKABLE
// ⚠️ 請審查所有 TODO 項目後再提交

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('LoginPage Tests', () {
    // ── Level 1：頁面載入 ──────────────────
    testWidgets('login_page - 頁面載入測試', (WidgetTester tester) async {
      app.main();
      await tester.pumpAndSettle();
      // 驗證 MaterialApp 已載入
      expect(find.byType(MaterialApp), findsOneWidget);
    });

    // ── 原生觸發（Google 登入）：只驗證存在，不點擊 ──
    // ⚠️ 原因：此按鈕會開啟第三方原生視窗（Google 登入），Flutter tester 無法控制
    // ⚠️ 若強制點擊會導致 pumpAndSettle timeout，測試掛死
    testWidgets('login_page - Google 登入按鈕存在（原生觸發）', (WidgetTester tester) async {
      app.main();
      await tester.pumpAndSettle();
      // 注意：如果沒有 Key，測試會比較脆弱
      // expect(find.byKey(const Key('google_sign_in_button')), findsOneWidget);
    }, skip: true);

    // ── Mock 版本（Google 登入）────────────────
    // TODO: 完成以下步驟後移除 skip 標記：
    // 1. 建立 MockGoogleAuthService 類別（可使用 mockito 或 mocktail）
    // 2. 在 main.dart 支援依賴注入（或使用 ProviderScope override）
    // 3. 將 TODO 的 expect 改為實際預期結果
    testWidgets('login_page - Google 登入成功（Mock）', (WidgetTester tester) async {
      // Step 1：建立 Mock Service
      // final mockGoogleAuthService = MockGoogleAuthService();
      // when(mockGoogleAuthService.signIn())
      //     .thenAnswer((_) async => MockUser(uid: 'test-uid', email: 'test@example.com'));

      // Step 2：注入 Mock 並啟動 App
      // app.mainWithOverrides(authService: mockGoogleAuthService);
      app.main(); // ← 替換為上方注入版本
      await tester.pumpAndSettle();

      // Step 3：點擊 Google 登入按鈕
      // await tester.tap(find.byKey(const Key('google_sign_in_button')));
      // await tester.pumpAndSettle();

      // Step 4：驗證登入後 UI 狀態
      // TODO: 改為實際預期結果，例如：
      // expect(find.text('歡迎回來'), findsOneWidget);
      // expect(find.byType(MainPage), findsOneWidget);
    }, skip: true);

    // ── Level 3：表單驗證測試 ──────────────────
    // TODO: 為表單欄位加上 Key 後啟用
    testWidgets('login_page - Email/Password 表單驗證', (WidgetTester tester) async {
      app.main();
      await tester.pumpAndSettle();
      
      // TODO: 使用 Key 尋找表單欄位
      // final emailField = find.byKey(const Key('email_field'));
      // final passwordField = find.byKey(const Key('password_field'));
      // 
      // await tester.enterText(emailField, 'test@example.com');
      // await tester.enterText(passwordField, 'password123');
      // await tester.pumpAndSettle();
      
      // 驗證輸入成功
      // expect(find.text('test@example.com'), findsOneWidget);
    }, skip: true);
  });
}