import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/mock_auth_service.dart';
import 'package:dating_app/main.dart' as app;

// 自動產生於：2026-03-23
// 路由框架：Navigator 1.0 — 測試路由請使用 Navigator.of(context).push()
// ✅ 未偵測到原生觸發按鈕
// ⚠️ 請審查所有 TODO 項目後再提交

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('ProfileSetupPage Tests', () {
    // ── Level 1：頁面載入 ──────────────────
    testWidgets('profile_setup_page - 頁面載入測試', (WidgetTester tester) async {
      // 在 app.main() 之前啟用 Mock
      AuthService.useMock = true;
      MockAuthService.initializeMock(
        isLoggedIn: true,
        userId: 'test-user-id',
        email: 'test@example.com',
        name: '測試用戶',
      );
      
      app.main();
      await tester.pumpAndSettle();
      
      // 測試完成後重置
      addTearDown(() {
        AuthService.useMock = false;
        MockAuthService.resetMock();
      });
      
      expect(find.byType(AppBar), findsOneWidget);
    });

    // ── Level 2：表單欄位存在性 ──────────────────
    testWidgets('profile_setup_page - 個人資料表單存在', (WidgetTester tester) async {
      AuthService.useMock = true;
      MockAuthService.initializeMock(isLoggedIn: true);
      
      app.main();
      await tester.pumpAndSettle();
      
      addTearDown(() {
        AuthService.useMock = false;
        MockAuthService.resetMock();
      });
      
      // TODO: 驗證表單欄位存在
      // expect(find.byKey(const Key('profile_name_field')), findsOneWidget);
      // expect(find.byKey(const Key('profile_bio_field')), findsOneWidget);
    }, skip: true);

    // ── Level 3：儲存按�測試 ──────────────────
    testWidgets('profile_setup_page - 儲存個人資料', (WidgetTester tester) async {
      AuthService.useMock = true;
      MockAuthService.initializeMock(isLoggedIn: true);
      
      app.main();
      await tester.pumpAndSettle();
      
      addTearDown(() {
        AuthService.useMock = false;
        MockAuthService.resetMock();
      });
      
      // TODO: 填寫表單並儲存
      // await tester.enterText(find.byKey(const Key('profile_name_field')), '新名字');
      // await tester.tap(find.byKey(const Key('save_profile_button')));
      // await tester.pumpAndSettle();
    }, skip: true);
  });
}