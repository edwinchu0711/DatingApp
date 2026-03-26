import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:dating_app/main.dart' as app;

// 自動產生於：2026-03-23
// 路由框架：Navigator 1.0 — 測試路由請使用 Navigator.of(context).push()
// ⚠️ 偵測到 1 個原生觸發按鈕（已自動處理）：
// - image_picker（相簿）→ SKIP_ONLY
// ⚠️ 請審查所有 TODO 項目後再提交

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('RegisterPage Tests', () {
    // ── Level 1：頁面載入 ──────────────────
    testWidgets('register_page - 頁面載入測試', (WidgetTester tester) async {
      app.main();
      await tester.pumpAndSettle();
      // 驗證 MaterialApp 已載入
      expect(find.byType(MaterialApp), findsOneWidget);
    });

    // ── 原生觸發（相簿）：只驗證存在，不點擊 ──
    // ⚠️ 原因：此按鈕會開啟原生系統視窗（相簿），Flutter tester 無法控制
    // ⚠️ 若強制點擊會導致 pumpAndSettle timeout，測試掛死
    testWidgets('register_page - 照片選擇按鈕存在（原生觸發）', (WidgetTester tester) async {
      app.main();
      await tester.pumpAndSettle();
      // 注意：如果沒有 Key，測試會比較脆弱
      // expect(find.byKey(const Key('photo_picker_button')), findsOneWidget);
    }, skip: true);

    // ── Level 4：表單輸入測試 ──────────────────
    // TODO: 為表單欄位加上 Key 後啟用
    testWidgets('register_page - 註冊表單欄位輸入', (WidgetTester tester) async {
      app.main();
      await tester.pumpAndSettle();
      
      // TODO: 使用 Key 尋找表單欄位
      // final nameField = find.byKey(const Key('name_field'));
      // final emailField = find.byKey(const Key('email_field'));
      // final phoneField = find.byKey(const Key('phone_field'));
      // final ageField = find.byKey(const Key('age_field'));
      // 
      // await tester.enterText(nameField, '測試用戶');
      // await tester.enterText(emailField, 'test@example.com');
      // await tester.enterText(phoneField, '0912345678');
      // await tester.enterText(ageField, '25');
      // await tester.pumpAndSettle();
      
      // 驗證輸入成功
      // expect(find.text('測試用戶'), findsOneWidget);
    }, skip: true);

    // ── Level 4：下拉選單測試 ──────────────────
    testWidgets('register_page - 性別/地區選擇', (WidgetTester tester) async {
      app.main();
      await tester.pumpAndSettle();
      
      // TODO: 尋找 DropdownButton 並測試選擇
      // final genderDropdown = find.byKey(const Key('gender_dropdown'));
      // await tester.tap(genderDropdown);
      // await tester.pumpAndSettle();
      // await tester.tap(find.text('男').last);
      // await tester.pumpAndSettle();
    }, skip: true);
  });
}