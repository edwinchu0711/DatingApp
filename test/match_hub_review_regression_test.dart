import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/match_hub_page.dart';
import 'package:dating_app/pages/match_chat_page.dart';
import 'package:dating_app/pages/matching_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'support/memory_cache_store.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/match_hub_cards.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/match_hub_invitation_card.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'match_hub_inbox_test.dart'
    show invitation, response, showHub, savedCard;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('unknown status cannot end or overwrite a valid cached invitation', () {
    final unknown = {
      'match_id': 'one',
      'stage': 'completed',
      'proposal_revision': 99,
    };
    expect(hubStatusLabel(unknown), '邀請狀態待確認');
    expect(isTerminalHubInvitation(unknown), isFalse);
    expect(
      hubStatus(mergeHubCards([invitation('one')], [unknown]).single),
      'draft',
    );
  });

  testWidgets(
    'legacy live API shape survives cache, history, and the next poll',
    (tester) async {
      final legacy = <String, dynamic>{
        'match_id': 'one',
        'stage': 'waiting_user',
        'proposal_revision': 0,
        'proposal_namespace': 'relationship_match',
        'viewer_reason': '可以先聊聊攝影。',
      };
      SharedPreferences.setMockInitialValues({
        'match_hub_snapshot_v1:owner': jsonEncode({
          'cards': [invitation('one')],
        }),
      });
      final api = AyueV3ApiService(
        client: MockClient(
          (req) async => response(
            req.url.path.endsWith('/status')
                ? {
                    'hub_room_id': matchHubRoomId('owner'),
                    'hub_cards': [legacy],
                  }
                : {'messages': []},
          ),
        ),
      );
      await showHub(tester, api);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('請阿月介紹'), findsOneWidget);
      expect(find.text('邀請已結束'), findsNothing);
      expect(find.text('歷史邀請（1）'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets('cached cards show updating instead of a false offline warning', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'match_hub_snapshot_v1:owner': jsonEncode({
        'cards': [invitation('one')],
      }),
    });
    final status = Completer<http.Response>();
    final api = AyueV3ApiService(
      client: MockClient(
        (req) async => req.url.path.endsWith('/status')
            ? status.future
            : response({'messages': []}),
      ),
    );
    await showHub(tester, api);
    expect(find.text('離線瀏覽，連線後才能回覆'), findsNothing);
    expect(find.text('正在更新這張邀請…'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '請阿月介紹'))
          .onPressed,
      isNull,
    );
    status.complete(
      response({
        'hub_room_id': matchHubRoomId('owner'),
        'hub_cards': [invitation('one')],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('正在更新這張邀請…'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '請阿月介紹'))
          .onPressed,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    api.dispose();
  });

  testWidgets(
    'focused terminal card loads before stalled history and hides other cards',
    (tester) async {
      final history = Completer<http.Response>();
      final paths = <String>[];
      final api = AyueV3ApiService(
        client: MockClient((req) async {
          paths.add(req.url.path);
          if (req.url.path.endsWith('/status')) {
            return response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': [invitation('other')],
            });
          }
          if (req.url.path.endsWith('/state')) {
            return response(
              invitation('focus', status: 'expired', stage: 'completed'),
            );
          }
          return history.future;
        }),
      );
      await showHub(tester, api, focus: 'focus');
      expect(
        paths.indexOf('/api/match/state'),
        lessThan(paths.indexOf('/api/messages/ai_assistant')),
      );
      expect(find.text('已過期'), findsOneWidget);
      expect(find.text('剛剛對話提到的邀請'), findsOneWidget);
      expect(find.text('其他邀請（1）'), findsOneWidget);
      expect(find.text('請阿月介紹'), findsNothing);
      history.complete(response({'messages': []}));
      await tester.pumpAndSettle();
      expect(find.text('已過期'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets('namespace mismatch never substitutes another live invitation', (
    tester,
  ) async {
    final api = AyueV3ApiService(
      client: MockClient(
        (req) async => response(
          req.url.path.endsWith('/status')
              ? {
                  'hub_room_id': matchHubRoomId('owner'),
                  'hub_cards': [invitation('same')],
                }
              : req.url.path.endsWith('/state')
              ? invitation('same')
              : {'messages': []},
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MatchHubPage(
          userId: 'owner',
          api: api,
          initialFocusMatchId: 'same',
          initialFocusNamespace: 'event_invitation',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('邀請已無法查看'), findsOneWidget);
    expect(find.text('請阿月介紹'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    api.dispose();
  });

  testWidgets(
    'account change clears the previous owner cards and stops polling',
    (tester) async {
      final priorCache = AppCache.instanceForTesting;
      AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
      addTearDown(() => AppCache.instanceForTesting = priorCache);
      final session = AppSession.instance;
      final priorUser = session.user;
      final priorEpoch = session.epoch;
      final priorMode = session.mode;
      session.user = {r'$id': 'owner'};
      session.mode = SessionMode.online;
      addTearDown(() {
        session.user = priorUser;
        session.epoch = priorEpoch;
        session.mode = priorMode;
      });
      var reads = 0;
      final api = AyueV3ApiService(
        client: MockClient((req) async {
          reads++;
          return response(
            req.url.path.endsWith('/status')
                ? {
                    'hub_room_id': matchHubRoomId('owner'),
                    'hub_cards': [invitation('private-old')],
                  }
                : {'messages': []},
          );
        }),
      );
      await showHub(tester, api);
      await tester.runAsync(() => session.signOut());
      await tester.pumpAndSettle();
      final afterSignOut = reads;
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(reads, afterSignOut);
      expect(find.text('請阿月介紹'), findsNothing);
      expect(find.byType(MatchHubInvitationCard), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'missing live id remains read-only until its terminal state is resolved',
    (tester) async {
      var reads = 0;
      final state = Completer<http.Response>();
      final api = AyueV3ApiService(
        client: MockClient((req) async {
          if (req.url.path.endsWith('/status')) {
            return response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': ++reads == 1 ? [invitation('one')] : [],
            });
          }
          if (req.url.path.endsWith('/state')) return state.future;
          return response({'messages': []});
        }),
      );
      await showHub(tester, api);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.byType(MatchHubInvitationCard), findsOneWidget);
      expect(find.text('正在更新這張邀請…'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '請阿月介紹'))
            .onPressed,
        isNull,
      );
      state.complete(
        response(
          invitation(
            'one',
            status: 'declined',
            stage: 'completed',
            revision: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('請阿月介紹'), findsNothing);
      await tester.tap(find.text('歷史邀請（1）'));
      await tester.pumpAndSettle();
      expect(find.text('已婉拒'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'history failure retries after 30 seconds while live cards stay usable',
    (tester) async {
      var historyReads = 0;
      var now = DateTime(2026, 9, 6, 14);
      final api = AyueV3ApiService(
        client: MockClient((req) async {
          if (req.url.path.endsWith('/status')) {
            return response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': [invitation('one')],
            });
          }
          historyReads++;
          return response({'detail': 'history unavailable'}, 503);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MatchHubPage(userId: 'owner', api: api, now: () => now),
        ),
      );
      await tester.pumpAndSettle();
      expect(historyReads, 1);
      now = now.add(const Duration(seconds: 27));
      await tester.pump(const Duration(seconds: 27));
      await tester.pumpAndSettle();
      expect(historyReads, 1);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '請阿月介紹'))
            .onPressed,
        isNotNull,
      );
      expect(find.text('離線瀏覽，連線後才能回覆'), findsNothing);
      now = now.add(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(historyReads, 2);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'covering the Hub pauses polling and returning refreshes immediately',
    (tester) async {
      var statusReads = 0;
      final api = AyueV3ApiService(
        client: MockClient((req) async {
          if (req.url.path.endsWith('/status')) {
            statusReads++;
            return response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': [],
            });
          }
          return response({'messages': []});
        }),
      );
      await showHub(tester, api);
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('other route')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final before = statusReads;
      await tester.pump(const Duration(seconds: 12));
      await tester.pump();
      expect(statusReads, before);
      nav.pop();
      await tester.pumpAndSettle();
      expect(statusReads, greaterThan(before));
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'Hub background covers the entire viewport before and after history expansion',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final old = invitation('old', status: 'expired', stage: 'completed');
      final api = AyueV3ApiService(
        client: MockClient(
          (req) async => response(
            req.url.path.endsWith('/status')
                ? {'hub_room_id': matchHubRoomId('owner'), 'hub_cards': []}
                : req.url.path.endsWith('/state')
                ? old
                : {
                    'messages': [savedCard(old)],
                  },
          ),
        ),
      );
      await showHub(tester, api);
      final background = find.byKey(const ValueKey('match-hub-background'));
      expect(tester.getRect(background), const Rect.fromLTWH(0, 0, 390, 844));
      await tester.ensureVisible(find.text('歷史邀請（1）'));
      await tester.tap(find.text('歷史邀請（1）'));
      await tester.pumpAndSettle();
      expect(tester.getRect(background), const Rect.fromLTWH(0, 0, 390, 844));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'Otter matching entries and recent messages use a single page scroll',
    (tester) async {
      final priorUser = AppSession.instance.user;
      final priorMode = AppSession.instance.mode;
      AppSession.instance.user = models.User.fromMap({
        r'$id': 'owner',
        'name': '測試使用者',
        'status': true,
        'emailVerification': false,
        'phoneVerification': false,
        'mfa': false,
        'prefs': <String, dynamic>{},
        'targets': <dynamic>[],
      }).toMap();
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = priorUser;
        AppSession.instance.mode = priorMode;
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.getThemeData(ThemeType.etherealDrift),
              home: const MediaQuery(
                data: MediaQueryData(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(2),
                ),
                child: MatchingPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(Scrollable), findsOneWidget);
          final radar = find.byKey(const ValueKey('matching_radar'));
          final entries = find.byKey(const ValueKey('matching-entry-buttons'));
          expect(
            tester.getBottomRight(radar).dy,
            lessThan(tester.getTopLeft(entries).dy),
          );
          final scroll = find.byKey(const ValueKey('matching-page-scroll'));
          await tester.drag(scroll, const Offset(0, -300));
          await tester.pumpAndSettle();
          final messages = find.byKey(
            const ValueKey('matching-recent-messages'),
          );
          expect(
            tester.getBottomRight(entries).dy,
            lessThan(tester.getTopLeft(messages).dy),
          );
          await tester.drag(scroll, const Offset(0, -200));
          await tester.pumpAndSettle();
          final position = tester
              .state<ScrollableState>(find.byType(Scrollable))
              .position;
          expect(position.pixels, greaterThan(0));
          await tester.drag(scroll, const Offset(0, 1200));
          await tester.pumpAndSettle();
          expect(find.text('阿月牽線'), findsOneWidget);
          expect(tester.getTopLeft(find.text('阿月牽線')).dy, lessThan(844));
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient(
          (req) async => response({
            'hub_room_id': matchHubRoomId('owner'),
            'hub_cards': [],
            'pending_action_count': 1,
            'rooms': [],
            'notifications': [],
            'dates': [],
          }),
        ),
      );
    },
  );

  test('push and old proposal paths preserve exact target and namespace', () {
    final hub =
        publicAyueNotificationDestination({
              'destination_room_id': matchHubRoomId('owner'),
              'focus_match_id': 'event-id',
              'proposal_namespace': 'event_invitation',
            }, 'owner')
            as MatchHubPage;
    expect(hub.initialFocusMatchId, 'event-id');
    expect(hub.initialFocusNamespace, 'event_invitation');
    final old =
        publicAyueNotificationDestination({
              'chat_ai_room_id': 'ai_room::owner::proposal::old-id',
            }, 'owner')
            as MatchHubPage;
    expect(old.initialFocusMatchId, 'old-id');
    expect(
      publicAyueNotificationDestination({
        'chat_ai_room_id': 'ai_room::owner::normal',
      }, 'owner'),
      isA<MatchChatPage>(),
    );
  });

  for (final theme in ThemeType.values) {
    for (final width in [360.0, 390.0, 768.0, 1280.0]) {
      testWidgets(
        'three distinct cards and compact layouts fit $theme at $width, large text',
        (tester) async {
          tester.view.physicalSize = Size(width, 2500);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.getThemeData(theme),
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(2)),
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final compact in [false, true])
                          for (final card in [
                            invitation('person'),
                            {...invitation('topic'), 'invitation_topic': '衝浪'},
                            invitation('event', event: true),
                          ])
                            MatchHubInvitationCard(
                              card: card,
                              compact: compact,
                              onDecision: (_) {},
                              onOpenChat: () {},
                              onExpand: () {},
                            ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('hub-person-header')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('hub-topic-header')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('hub-event-header')),
            findsOneWidget,
          );
        },
      );
    }
  }

  testWidgets(
    'capture actual Flutter card designs as explicitly labelled fixtures',
    (tester) async {
      if (const bool.fromEnvironment('CAPTURE_HUB_FIXTURES')) {
        await tester.runAsync(() async {
          await (FontLoader(
            'NotoSansTC',
          )..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'))).load();
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        });
      }
      tester.view.physicalSize = const Size(1024, 1700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final theme in [
        ThemeType.light,
        ThemeType.dark,
        ThemeType.etherealDrift,
      ]) {
        final boundary = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getThemeData(theme).copyWith(
              textTheme: AppTheme.getThemeData(
                theme,
              ).textTheme.apply(fontFamily: 'NotoSansTC'),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: AppTheme.getThemeData(theme).outlinedButtonTheme.style
                    ?.copyWith(
                      textStyle: const WidgetStatePropertyAll(
                        TextStyle(
                          fontFamily: 'NotoSansTC',
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
              ),
              textButtonTheme: TextButtonThemeData(
                style: AppTheme.getThemeData(theme).textButtonTheme.style
                    ?.copyWith(
                      textStyle: const WidgetStatePropertyAll(
                        TextStyle(
                          fontFamily: 'NotoSansTC',
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
              ),
            ),
            home: RepaintBoundary(
              key: boundary,
              child: Scaffold(
                body: DreamyBackground(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('阿月牽線 · 元件畫面示意（非真實帳號 E2E）'),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final card in [
                              invitation('person'),
                              {
                                ...invitation('topic'),
                                'invitation_topic': '衝浪',
                                'viewer_reason': '對方最近想試試水上活動，要幫你問問衝浪的意願嗎？',
                              },
                              invitation('event', event: true),
                            ])
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: MatchHubInvitationCard(
                                    card: card,
                                    onDecision: (_) {},
                                    onOpenChat: () {},
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        MatchHubInvitationCard(
                          card: invitation(
                            'waiting',
                            status: 'pending',
                            stage: 'waiting_other',
                          ),
                          focused: true,
                          onDecision: (_) {},
                          onOpenChat: () {},
                        ),
                        const SizedBox(height: 12),
                        MatchHubInvitationCard(
                          card: invitation(
                            'accepted',
                            status: 'accepted',
                            stage: 'completed',
                            revision: 2,
                          ),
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
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (const bool.fromEnvironment('CAPTURE_HUB_FIXTURES')) {
          final render =
              boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await render.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final file = File(
              '../artifacts/match-hub-review-2026-09-06/cards-${theme.name}-fixture.png',
            );
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }
    },
  );
}
