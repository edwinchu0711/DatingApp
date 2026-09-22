import 'dart:convert';

import 'package:dating_app/pages/match_hub_page.dart';
import 'package:dating_app/services/app_voice/app_voice_surface.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/match_hub_inbox_test.dart' show invitation, response;
import 'voice_experience_test.dart' as voice;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  voice.main();

  for (final theme in [ThemeType.light, ThemeType.dark]) {
    testWidgets(
      'Android anonymous inbox and compact decision controls: $theme',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        var card = {
          ...invitation('android-invite'),
          'viewer_reason': '小安也喜歡街拍，可以從城市角落聊起。',
        };
        var writes = 0;
        final api = AyueV3ApiService(
          client: MockClient((request) async {
            if (request.method == 'POST') {
              writes++;
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['match_id'], 'android-invite');
              expect(body['action'], 'accept');
              card = {
                ...card,
                'status': 'pending',
                'canonical_status': 'pending',
                'stage': 'waiting_other',
                'proposal_revision': 1,
              };
              return response({
                'status': 'success',
                'new_status': 'pending',
                'revision': 1,
              });
            }
            return response(
              request.url.path.endsWith('/status')
                  ? {
                      'hub_room_id': 'ai_room::owner::match_hub',
                      'hub_cards': [card],
                    }
                  : request.url.path.endsWith('/state')
                  ? card
                  : {'messages': []},
            );
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getThemeData(theme),
            home: MatchHubPage(userId: 'owner', api: api),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(RefreshIndicator), findsNothing);
        expect(find.textContaining('小安'), findsNothing);
        final surface = tester.widget<AppVoiceSurface>(
          find.byType(AppVoiceSurface),
        );
        expect(jsonEncode(surface.screenContent), isNot(contains('小安')));
        await tester.ensureVisible(find.text('請阿月介紹'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('請阿月介紹'));
        await tester.pumpAndSettle();
        expect(writes, 1);
        expect(find.text('已幫你詢問，等待對方回覆。'), findsOneWidget);
        expect(find.textContaining('小安'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        api.dispose();
      },
    );
  }
}
