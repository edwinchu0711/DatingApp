import 'dart:async';

import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/login_page.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FailingAuthService extends AuthService {
  final Object failure;

  _FailingAuthService(this.failure);

  @override
  Future<models.Session> login(String email, String password) =>
      Future<models.Session>.error(failure);
}

void main() {
  testWidgets('invalid credentials render under password without raw code', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LoginPage(
          authService: _FailingAuthService(
            AppwriteException(
              'Invalid credentials. Please check the email and password.',
              401,
              'user_invalid_credentials',
            ),
          ),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('email_field')),
      'a@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.tap(find.byKey(const Key('login_button')));
    await tester.pump();

    expect(find.text('Email 或密碼錯誤，請重新輸入'), findsOneWidget);
    expect(find.textContaining('401'), findsNothing);
    expect(find.textContaining('Invalid credentials'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);

    await tester.enterText(find.byType(TextFormField).at(1), 'new-password123');
    await tester.pump();
    expect(find.text('Email 或密碼錯誤，請重新輸入'), findsNothing);
  });

  testWidgets('transport failures render a localized inline message', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LoginPage(
          authService: _FailingAuthService(TimeoutException('raw timeout')),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('email_field')),
      'a@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.tap(find.byKey(const Key('login_button')));
    await tester.pump();

    expect(find.text('目前無法連線，請檢查網路後再試。'), findsOneWidget);
    expect(find.textContaining('raw timeout'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
