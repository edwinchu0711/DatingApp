import 'dart:async';
import 'dart:convert';

import 'package:dating_app/pages/match_hub_page.dart';
import 'package:dating_app/pages/match_chat_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/app_voice/app_voice_visible_choice_registry.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/match_hub_cards.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/match_hub_invitation_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> invitation(
  String id, {
  bool event = false,
  String status = 'draft',
  String stage = 'waiting_user',
  int revision = 0,
}) => {
  'match_id': id,
  'canonical_status': status,
  'status': status,
  'stage': stage,
  'proposal_revision': revision,
  'proposal_namespace': event ? 'event_invitation' : 'relationship_match',
  'counterparty_nickname': '小安',
  'viewer_reason': '你最近想找人一起拍照。對方也提到正在學習街拍，可以從這個話題認識。',
  if (event)
    'event': {
      'title': '週末插畫展',
      'venue': '文化中心',
      'starts_at': 1789372800,
      'source_url': 'https://example.com/exhibition',
    },
};

Map<String, dynamic> savedCard(Map<String, dynamic> card) => {
  'message_type': 'mediator_card',
  'timestamp': 100,
  'metadata': {
    'matches': [card],
  },
};

http.Response response(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<void> showHub(
  WidgetTester tester,
  AyueV3ApiService api, {
  String? focus,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.getThemeData(ThemeType.light),
      home: MatchHubPage(userId: 'owner', api: api, initialFocusMatchId: focus),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Hub shows the live search checkpoint as process progress', (
    tester,
  ) async {
    final api = AyueV3ApiService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/status')) {
          return response({
            'hub_room_id': matchHubRoomId('owner'),
            'search': {
              'status': 'running',
              'step': 'matchmaker_response',
              'progress_percent': 75,
            },
            'hub_cards': [],
          });
        }
        return response({'messages': []});
      }),
    );

    await showHub(tester, api);

    expect(find.text('配對搜尋流程進度 75%'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0.75,
    );
    expect(find.textContaining('並非配對成功機率'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    api.dispose();
  });

  testWidgets('legacy Hub chat route opens inbox without activating chat', (
    tester,
  ) async {
    final session = AppSession.instance;
    final priorUser = session.user;
    final priorMode = session.mode;
    session.user = {'\$id': 'owner'};
    session.mode = SessionMode.online;
    final requests = <String>[];
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getThemeData(ThemeType.light),
            home: MatchChatPage(aiRoomId: matchHubRoomId('owner')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(MatchHubPage), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('聊天室選單'), findsNothing);
        expect(requests, contains('/api/match/status'));
        expect(
          requests.every(
            (path) =>
                path == '/api/match/status' ||
                path == '/api/messages/ai_assistant',
          ),
          true,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        requests.add(request.url.path);
        return response(
          request.url.path.endsWith('/status')
              ? {'hub_room_id': matchHubRoomId('owner'), 'hub_cards': []}
              : {'messages': []},
        );
      }),
    );
    session.user = priorUser;
    session.mode = priorMode;
  });

  testWidgets(
    'current invitation is shown before a slow history request finishes',
    (tester) async {
      final history = Completer<http.Response>();
      final api = AyueV3ApiService(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/status')) {
            return response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': [invitation('fresh')],
            });
          }
          return history.future;
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getThemeData(ThemeType.light),
          home: MatchHubPage(userId: 'owner', api: api),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('認識新朋友'), findsOneWidget);
      expect(find.text('請阿月介紹'), findsOneWidget);
      history.complete(response({'messages': []}));
      await tester.pumpAndSettle();
      expect(find.text('認識新朋友'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'multiple current invitations collapse secondary cards until selected',
    (tester) async {
      final api = AyueV3ApiService(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/status')) {
            return response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': [
                invitation('person'),
                invitation('event', event: true),
              ],
            });
          }
          return response({'messages': []});
        }),
      );
      await showHub(tester, api);
      expect(find.text('請阿月介紹'), findsOneWidget);
      expect(find.text('其他邀請（1）'), findsOneWidget);
      expect(find.text('查看這張邀請'), findsNothing);
      await tester.ensureVisible(find.text('其他邀請（1）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('其他邀請（1）'));
      await tester.pumpAndSettle();
      expect(find.text('查看這張邀請'), findsOneWidget);
      expect(find.text('有興趣，幫我問問'), findsNothing);
      await tester.ensureVisible(find.text('查看這張邀請'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看這張邀請'));
      await tester.pumpAndSettle();
      expect(find.text('有興趣，幫我問問'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets('the visible MatchHub decision can be activated by voice once', (
    tester,
  ) async {
    var card = invitation('voice-card');
    final requests = <Map<String, dynamic>>[];
    final api = AyueV3ApiService(
      client: MockClient((request) async {
        if (request.method == 'POST') {
          requests.add(jsonDecode(request.body) as Map<String, dynamic>);
          card = invitation(
            'voice-card',
            status: 'accepted',
            stage: 'completed',
            revision: 1,
          );
          return response({
            'status': 'success',
            'new_status': 'accepted',
            'revision': 1,
          });
        }
        if (request.url.path.endsWith('/status')) {
          return response({
            'hub_room_id': matchHubRoomId('owner'),
            'hub_cards': hubStatus(card) == 'accepted' ? [] : [card],
          });
        }
        return response({'messages': []});
      }),
    );

    await showHub(tester, api);
    await tester.pump();
    expect(AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice, isTrue);

    final result = await AppVoiceVisibleChoiceRegistry.instance.activate(
      'confirm',
    );
    await tester.pumpAndSettle();

    expect(result.activated, isTrue);
    expect(requests, hasLength(1));
    expect(requests.single['action'], 'accept');
    expect(AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    api.dispose();
  });

  test(
    'ordinary messages never become invitations and terminal status wins over completed stage',
    () {
      expect(
        hubHistoryCards([
          {'message_type': 'text', 'content': '之前和阿月聊的內容'},
        ]),
        isEmpty,
      );
      for (final status in [
        'declined',
        'expired',
        'cancelled',
        'unavailable',
      ]) {
        final card = invitation('old', status: status, stage: 'completed');
        expect(isCurrentHubInvitation(card), false);
        expect(canReplyToHubInvitation(card), false);
        expect(hubStatusLabel(card), isNot(contains('願意認識')));
      }
    },
  );

  test(
    'stale polling cannot revive a terminal decision; later canonical revision wins',
    () {
      final terminal = invitation(
        'same',
        status: 'declined',
        stage: 'completed',
        revision: 2,
      );
      expect(
        hubStatus(mergeHubCards([invitation('same')], [terminal]).single),
        'declined',
      );
      final updated = invitation(
        'same',
        status: 'accepted',
        stage: 'completed',
        revision: 3,
      );
      expect(
        hubStatus(mergeHubCards([updated], [terminal]).single),
        'accepted',
      );
    },
  );

  testWidgets(
    'inbox hides chat messages, composer and old invitation details until history opens',
    (tester) async {
      final old = invitation(
        'old',
        status: 'declined',
        stage: 'completed',
        revision: 2,
      );
      final api = AyueV3ApiService(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/status')) {
            return response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': [],
            });
          }
          if (request.url.path.endsWith('/state')) {
            return response({...old, 'status': 'declined'});
          }
          return response({
            'messages': [
              {'message_type': 'text', 'content': '之前和阿月聊的秘密內容'},
              savedCard(old),
            ],
          });
        }),
      );
      await showHub(tester, api);
      expect(find.text('阿月牽線'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('與阿月討論'), findsNothing);
      expect(find.text('詢問這張'), findsNothing);
      expect(find.textContaining('秘密內容'), findsNothing);
      expect(find.text('已婉拒'), findsNothing);
      expect(find.text('重新找人'), findsNothing);
      await tester.ensureVisible(find.text('歷史邀請（1）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('歷史邀請（1）'));
      await tester.pumpAndSettle();
      expect(find.text('已婉拒'), findsOneWidget);
      expect(find.text('開始聊天'), findsNothing);
      expect(find.text('重新找人'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'one-shot failed reply retains card and retry, and sends revision zero to the right namespace',
    (tester) async {
      final relationship = invitation('person');
      final event = invitation(
        'event',
        event: true,
        status: 'pending',
        stage: 'waiting_other',
      );
      final calls = <Map<String, dynamic>>[];
      final pending = Completer<http.Response>();
      final api = AyueV3ApiService(
        client: MockClient((request) async {
          if (request.method == 'POST') {
            calls.add(jsonDecode(request.body) as Map<String, dynamic>);
            return pending.future;
          }
          if (request.url.path.endsWith('/status')) {
            return response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': [event, relationship],
            });
          }
          return response({'messages': []});
        }),
      );
      await showHub(tester, api);
      expect(find.text('待你回覆'), findsWidgets);
      expect(find.text('等待對方'), findsOneWidget);
      await tester.ensureVisible(find.text('請阿月介紹'));
      await tester.tap(find.text('請阿月介紹'));
      await tester.pump();
      expect(calls, hasLength(1));
      expect(calls.single['match_id'], 'person');
      expect(calls.single['expected_revision'], 0);
      expect(calls.single['proposal_namespace'], 'relationship_match');
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '請阿月介紹'),
      );
      expect(button.onPressed, isNull);
      pending.complete(response({'detail': '暫時無法回覆，請重試'}, 503));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '請阿月介紹'))
            .onPressed,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'accepted result moves to history and offers chat without navigating automatically',
    (tester) async {
      var card = invitation(
        'person',
        status: 'pending',
        stage: 'incoming_decision',
      );
      final api = AyueV3ApiService(
        client: MockClient((request) async {
          if (request.method == 'POST') {
            card = invitation(
              'person',
              status: 'accepted',
              stage: 'completed',
              revision: 1,
            );
            return response({
              'status': 'success',
              'new_status': 'accepted',
              'revision': 1,
            });
          }
          if (request.url.path.endsWith('/status')) {
            return response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': hubStatus(card) == 'accepted' ? [] : [card],
            });
          }
          if (request.url.path.endsWith('/state')) return response(card);
          return response({
            'messages': [savedCard(card)],
          });
        }),
      );
      await showHub(tester, api);
      await tester.ensureVisible(find.text('願意認識'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('願意認識'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('開始聊天'));
      expect(find.byType(MatchHubPage), findsOneWidget);
      expect(find.text('你們都願意認識'), findsOneWidget);
      expect(find.text('歷史邀請（1）'), findsOneWidget);
      expect(find.text('願意認識'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'offline account cache remains readable but decisions are disabled',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'match_hub_snapshot_v1:owner': jsonEncode({
          'cards': [invitation('cached')],
        }),
        'match_hub_snapshot_v1:another': jsonEncode({
          'cards': [invitation('other')],
        }),
      });
      final api = AyueV3ApiService(
        client: MockClient(
          (request) async => throw http.ClientException('offline'),
        ),
      );
      await showHub(tester, api);
      expect(find.text('離線瀏覽，連線後才能回覆'), findsOneWidget);
      expect(find.byType(MatchHubInvitationCard), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '請阿月介紹'))
            .onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'terminal deep link opens history and fetches canonical card even without saved message',
    (tester) async {
      final api = AyueV3ApiService(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/status')) {
            return response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': [],
            });
          }
          if (request.url.path.endsWith('/state')) {
            return response(
              invitation('expired', status: 'expired', stage: 'completed'),
            );
          }
          return response({'messages': []});
        }),
      );
      await showHub(tester, api, focus: 'expired');
      expect(find.text('已過期'), findsOneWidget);
      expect(find.text('請阿月介紹'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  for (final theme in ThemeType.values) {
    for (final width in [360.0, 390.0, 768.0, 1280.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'two invitation types fit $theme width=$width scale=$scale',
          (tester) async {
            tester.view.reset();
            tester.view.physicalSize = Size(width, 2200);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.getThemeData(theme),
                home: Scaffold(
                  body: MediaQuery(
                    data: MediaQueryData(
                      size: Size(width, 2200),
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: SingleChildScrollView(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 680),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                for (final event in [false, true])
                                  MatchHubInvitationCard(
                                    card: invitation('$event', event: event),
                                    onDecision: (_) {},
                                    onOpenChat: () {},
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.byType(TextField), findsNothing);
            expect(find.text('認識新朋友'), findsOneWidget);
            expect(find.text('找個活動伴'), findsOneWidget);
            final buttons = find.byType(FilledButton);
            for (final element in buttons.evaluate()) {
              expect(
                tester.getSize(find.byWidget(element.widget)).height,
                greaterThanOrEqualTo(48),
              );
            }
          },
        );
      }
    }
  }
}
