import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dating_app/pages/match_hub_page.dart';
import 'package:dating_app/services/app_voice/app_voice_surface.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/match_hub_cards.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'match_hub_inbox_test.dart' show invitation, response;

void main() {
  test(
    'old card aliases are stripped from text and nested evidence without changing routing',
    () {
      final card = {
        ...invitation('proposal-id'),
        'counterparty_nickname': '小晴',
        'viewer_reason': '小晴和你都喜歡拍照。',
        'source_summary': '幫你認識小晴',
        'source_room_id': 'room-小晴',
        'match_basis': {
          'counterparty_evidence': ['小晴說她喜歡街拍'],
        },
        'matches': [
          {'matched_user_name': '舊名字', 'receiver_reason': '舊名字也想散步'},
        ],
      };
      final result = publicHubCard(card);
      expect(result['source_room_id'], 'room-小晴');
      final publicText = {...result}..remove('source_room_id');
      expect(jsonEncode(publicText), isNot(contains('小晴')));
      expect(jsonEncode(publicText), isNot(contains('舊名字')));
      expect(result['match_id'], 'proposal-id');
      expect(card['counterparty_nickname'], '小晴');
    },
  );

  for (final theme in [ThemeType.light, ThemeType.dark]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('anonymous inbox fits $theme with text scale $scale', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.runAsync(() async {
          for (final family in ['NotoSansTC', 'Roboto', 'Ahem']) {
            await (FontLoader(
              family,
            )..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'))).load();
          }
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        });
        final card = {
          ...invitation('one'),
          'viewer_reason': '小安也在學習街拍，你們可以從喜歡的城市角落聊起。',
          'source_summary': '小安的城市漫步邀請',
        };
        final api = AyueV3ApiService(
          client: MockClient(
            (request) async => response(
              request.url.path.endsWith('/status')
                  ? {
                      'hub_room_id': 'ai_room::owner::match_hub',
                      'hub_cards': [card],
                      'daily_quota': {
                        'active': {'remaining': 2},
                      },
                    }
                  : {'messages': []},
            ),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getThemeData(theme).copyWith(
              textTheme: AppTheme.getThemeData(
                theme,
              ).textTheme.apply(fontFamily: 'NotoSansTC'),
              appBarTheme: AppTheme.getThemeData(theme).appBarTheme.copyWith(
                titleTextStyle: AppTheme.getThemeData(theme)
                    .appBarTheme
                    .titleTextStyle
                    ?.copyWith(fontFamily: 'NotoSansTC'),
              ),
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: RepaintBoundary(
              key: const Key('design-review'),
              child: MatchHubPage(userId: 'owner', api: api),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(RefreshIndicator), findsNothing);
        expect(find.textContaining('小安'), findsNothing);
        expect(tester.takeException(), isNull);
        // The same sanitized card feeds the model's screen snapshot.
        final surface = tester.widget<AppVoiceSurface>(
          find.byType(AppVoiceSurface),
        );
        expect(surface.screenContent, isNotEmpty);
        expect(jsonEncode(surface.screenContent), isNot(contains('小安')));
        expect(
          surface.targets.map((target) => target.label).join(),
          isNot(contains('小安')),
        );
        if (scale == 1) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const Key('design-review')),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final file = File('build/review/match-hub-${theme.name}.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        await tester.ensureVisible(find.text('請阿月介紹'));
        await tester.pumpAndSettle();
        expect(find.text('請阿月介紹').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        api.dispose();
      });
    }
  }
}
