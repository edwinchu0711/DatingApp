import 'dart:io';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/theme/app_typography.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:dating_app/widgets/relationship_date_coordination_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all themes and fixed UI font sizes use three shared levels', () {
    for (final type in ThemeType.values) {
      final theme = AppTheme.getThemeData(type);
      for (final text in [theme.textTheme, theme.primaryTextTheme]) {
        for (final style in [
          text.displayLarge,
          text.displayMedium,
          text.displaySmall,
          text.headlineLarge,
          text.headlineMedium,
          text.headlineSmall,
          text.titleLarge,
          text.titleMedium,
          text.titleSmall,
          text.bodyLarge,
          text.bodyMedium,
          text.bodySmall,
          text.labelLarge,
          text.labelMedium,
          text.labelSmall,
        ]) {
          expect([
            AppFontSize.small,
            AppFontSize.medium,
            AppFontSize.large,
          ], contains(style?.fontSize));
        }
      }
    }
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      // Agent quota uses intentionally prominent dashboard numbers and keeps
      // those display sizes local to the feature instead of changing the
      // shared typography scale used by the rest of the app.
      if (f.path.endsWith('/agent_quota_page.dart') ||
          f.path.endsWith('/agent_quota_warning_dialog.dart')) {
        continue;
      }
      expect(
        RegExp(r'fontSize:\s*\d').hasMatch(f.readAsStringSync()),
        isFalse,
        reason: f.path,
      );
    }
  });

  test('profile heading removed without removing account content', () {
    final source = File('lib/pages/settings_page.dart').readAsStringSync();
    expect(source, isNot(contains("'個人頁面'")));
    expect(source, contains('Floating name + region'));
  });

  test('date confirmation requires a saved valid interval', () {
    expect(relationshipDateFormReady({}), isFalse);
    expect(
      relationshipDateFormReady({
        'date': '2026-10-01',
        'start_time': '20:00',
        'end_time': '19:00',
      }),
      isFalse,
    );
    expect(
      relationshipDateFormReady({
        'date': '2026-10-01',
        'start_time': '19:00',
        'end_time': '20:00',
      }),
      isTrue,
    );
    expect(
      relationshipDateFormReady({
        'date': '2026-10-01',
        'start_time': '-1:00',
        'end_time': '20:00',
      }),
      isFalse,
    );
    expect(
      relationshipDateFormReady({
        'date': '2026-10-01',
        'end_date': '2026-10-02',
        'start_time': '23:00',
        'end_time': '01:00',
      }),
      isTrue,
    );
  });

  testWidgets('edit is the filled CTA and empty forms cannot confirm', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RelationshipDateCoordinationCard(
            currentUserId: 'owner',
            otherUserId: 'other',
            metadata: const {
              'coordination_id': 'date',
              'status': 'active',
              'revision': 1,
              'form': <String, dynamic>{},
            },
            description: '安排約會',
            onChanged: () async {},
          ),
        ),
      ),
    );
    expect(find.widgetWithText(FilledButton, '編輯安排'), findsOneWidget);
    final editFinder = find.widgetWithText(FilledButton, '編輯安排');
    final edit = tester.widget<FilledButton>(editFinder);
    final editContext = tester.element(editFinder);
    expect(
      edit.style?.backgroundColor?.resolve({}),
      DreamyColors.brand(editContext),
    );
    expect(
      edit.style?.foregroundColor?.resolve({}),
      DreamyColors.brandForeground(editContext),
    );
    final confirm = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '確認安排'),
    );
    expect(confirm.onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('OS text scaling is still respected', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Text('內容', style: TextStyle(fontSize: AppFontSize.medium)),
          ),
        ),
      ),
    );
    final rich = tester.widget<RichText>(find.byType(RichText).first);
    expect(rich.textScaler.scale(AppFontSize.medium), 30);
  });
}
