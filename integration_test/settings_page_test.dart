import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/mock_auth_service.dart';
import 'package:dating_app/main.dart' as app;

// 自動產生於：2026-03-23
// 路由框架：Navigator 1.0 — 測試路由請使用 Navigator.of(context).push()
// ⚠️ 偵測到 1 個原生觸發按鈕（已自動處理）：
// - image_picker（相簿）→ SKIP_ONLY
// ⚠️ 請審查所有 TODO 項目後再提交

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsPage Tests', () {
    // ── Level 1：頁面載入 ──────────────────
    testWidgets('settings_page - 頁面載入測試', (WidgetTester tester) async {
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

    // ── 原生觸發（相簿）：只驗證存在，不點擊 ──
    testWidgets('settings_page - 頭像上傳按鈕存在（原生觸發）', (WidgetTester tester) async {
      AuthService.useMock = true;
      MockAuthService.initializeMock(isLoggedIn: true);
      
      app.main();
      await tester.pumpAndSettle();
      
      addTearDown(() {
        AuthService.useMock = false;
        MockAuthService.resetMock();
      });
      
      // 注意：如果沒有 Key，測試會比較脆弱
      // expect(find.byKey(const Key('avatar_upload_button')), findsOneWidget);
    }, skip: true);

    // ── Level 3：登出按鈕測試 ──────────────────
    testWidgets('settings_page - 登出按鈕點擊', (WidgetTester tester) async {
      AuthService.useMock = true;
      MockAuthService.initializeMock(isLoggedIn: true);
      
      app.main();
      await tester.pumpAndSettle();
      
      addTearDown(() {
        AuthService.useMock = false;
        MockAuthService.resetMock();
      });
      
      // TODO: 尋找登出按鈕並點擊
      // await tester.tap(find.byKey(const Key('logout_button')));
      // await tester.pumpAndSettle();
      // 
      // 驗證回到登入頁面
      // expect(find.byType(LoginPage), findsOneWidget);
    }, skip: true);
  });
}