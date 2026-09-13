import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/match_hub_invitation_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'invitation reason skips empty values in the canonical fallback order',
    () {
      expect(
        matchHubInvitationReason({
          'viewer_reason': '  ',
          'reasons': ['', '  ', '依照你的近況，或許可以先聊聊。'],
          'opening': '舊版開場',
        }),
        '依照你的近況，或許可以先聊聊。',
      );
      expect(
        matchHubInvitationReason({
          'viewer_reason': '新的觀看者理由',
          'reasons': ['舊版理由'],
          'opening': '舊版開場',
        }),
        '新的觀看者理由',
      );
      expect(
        matchHubInvitationReason({'viewer_reason': '', 'opening': '舊版開場'}),
        '舊版開場',
      );
    },
  );

  testWidgets(
    'person invitation keeps the type title and renders fallback body',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getThemeData(ThemeType.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: MatchHubInvitationCard(
                card: const {
                  'match_id': 'fallback-card',
                  'canonical_status': 'draft',
                  'stage': 'waiting_user',
                  'counterparty_nickname': '小安',
                  'viewer_reason': ' ',
                  'reasons': ['', '可以從你最近提到的攝影開始認識。'],
                  'opening': '舊版開場',
                },
                onDecision: (_) {},
                onOpenChat: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('認識新朋友'), findsOneWidget);
      expect(find.text('可以從你最近提到的攝影開始認識。'), findsOneWidget);
      expect(find.text('舊版開場'), findsNothing);
    },
  );
}
