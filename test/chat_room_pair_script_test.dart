import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/chat_room_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/pair_script/pair_script_history.dart';
import 'package:dating_app/services/pair_script/pair_script_preferences.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:dating_app/widgets/intervention_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_cache_store.dart';

const String _roomKey = 'owner|dandan_senior';

http.Response _jsonResponse(Map<String, dynamic> body, [int status = 200]) {
  return http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

Map<String, dynamic> _testUser(String id) {
  return models.User.fromMap(<String, dynamic>{
    r'$id': id,
    'name': '測試使用者',
    'status': true,
    'emailVerification': false,
    'phoneVerification': false,
    'mfa': false,
    'prefs': <String, dynamic>{},
    'targets': <dynamic>[],
  }).toMap();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PairScriptPreferences.instance = PairScriptPreferences();
    PairScriptHistory.instance = PairScriptHistory();
  });

  Future<void> pumpChat(
    WidgetTester tester, {
    required ChatService chat,
    required MatchmakingApiService contacts,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ChatRoomPage(
          currentUserId: 'owner',
          otherUserId: 'dandan_senior',
          otherUserName: '單單學長',
          chatService: chat,
          matchmakingService: contacts,
        ),
      ),
    );
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  ChatService buildChatService(List<String> calls) {
    final service = ChatService(
      client: MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.url.path == '/api/pair/risk_state') {
          return _jsonResponse(<String, dynamic>{});
        }
        if (request.url.path.startsWith('/api/messages/')) {
          return _jsonResponse(<String, dynamic>{
            'messages': <dynamic>[],
            'has_more': false,
            'next_before': null,
            'next_before_id': null,
            'date_coordination': null,
          });
        }
        return _jsonResponse(<String, dynamic>{});
      }),
    );
    return service;
  }

  MatchmakingApiService buildContactService() {
    return MatchmakingApiService(
      client: MockClient((request) async {
        expect(request.url.path, '/api/contacts');
        return _jsonResponse(<String, dynamic>{
          'contacts': <dynamic>[
            {'id': 'dandan_senior', 'mediator_unread_count': 0},
          ],
        });
      }),
    );
  }

  void installTestSession() {
    final previousCache = AppCache.instanceForTesting;
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppSession.instance.user = _testUser('owner');
    AppSession.instance.mode = SessionMode.offline;
    addTearDown(() {
      PushNotificationService.instance.didChangeAppLifecycleState(
        AppLifecycleState.paused,
      );
      AppCache.instanceForTesting = previousCache;
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
  }

  testWidgets('sending advances the local script without calling the server', (
    tester,
  ) async {
    installTestSession();
    AppSession.instance.mode = SessionMode.online;
    http.runWithClient(
      () => PushNotificationService.instance,
      () => MockClient((request) async {
        return _jsonResponse(<String, dynamic>{});
      }),
    );
    final preferences = PairScriptPreferences.instance;
    await preferences.setSteps(_roomKey, const <PairScriptStep>[
      PairScriptStep(replyText: '第一句回覆'),
      PairScriptStep(replyText: '第二句回覆'),
    ]);
    await preferences.setEnabled(_roomKey, true);
    final calls = <String>[];
    final chat = buildChatService(calls);
    final contacts = buildContactService();

    await pumpChat(tester, chat: chat, contacts: contacts);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).enabled,
      isNot(false),
    );

    await tester.enterText(find.byType(TextField).first, '嗨');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();

    final outgoingReveal = find.ancestor(
      of: find.text('嗨'),
      matching: find.byType(TweenAnimationBuilder<double>),
    );
    expect(outgoingReveal, findsOneWidget);
    expect(
      tester.widget<TweenAnimationBuilder<double>>(outgoingReveal).duration,
      const Duration(milliseconds: 320),
      reason: 'script-mode outgoing messages should use the reveal animation',
    );

    await tester.pump(const Duration(seconds: 1));

    final dynamic chatState = tester.state(find.byType(ChatRoomPage));
    await chatState.refreshCachedRoom();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.text('嗨'),
      findsOneWidget,
      reason: 'a refresh during the 3s reply delay must keep the sent message',
    );

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('嗨'), findsOneWidget);
    expect(find.text('第一句回覆'), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('嗨'), findsOneWidget);
    expect(find.text('第一句回覆'), findsOneWidget);
    expect(preferences.stateFor(_roomKey).progress, 1);
    expect(PairScriptHistory.instance.recordsFor(_roomKey), hasLength(1));
    expect(
      calls.where((call) => call == 'POST /api/direct_chat'),
      isEmpty,
      reason: 'scripted replies must not reach the real direct-chat endpoint',
    );

    PushNotificationService.instance.didChangeAppLifecycleState(
      AppLifecycleState.paused,
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('warning level renders the sender reflection banner', (
    tester,
  ) async {
    installTestSession();
    http.runWithClient(
      () => PushNotificationService.instance,
      () => MockClient((request) async {
        return _jsonResponse(<String, dynamic>{});
      }),
    );
    final preferences = PairScriptPreferences.instance;
    await preferences.setSteps(_roomKey, const <PairScriptStep>[
      PairScriptStep(
        replyText: '提醒回覆',
        warningLevel: PairScriptWarningLevel.warning,
        warningText: '請慢一點，讓彼此都舒服。',
      ),
    ]);
    await preferences.setEnabled(_roomKey, true);
    final calls = <String>[];
    final chat = buildChatService(calls);
    final contacts = buildContactService();

    await pumpChat(tester, chat: chat, contacts: contacts);
    await tester.enterText(find.byType(TextField).first, '嗨');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));

    expect(find.byType(SenderReflectionBanner), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(SenderReflectionBanner), findsOneWidget);
    expect(find.text('請慢一點，讓彼此都舒服。'), findsOneWidget);
    expect(preferences.stateFor(_roomKey).isFinished, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'blocked level shows the real modal and starts a local cooldown',
    (tester) async {
      installTestSession();
      http.runWithClient(
        () => PushNotificationService.instance,
        () => MockClient((request) async {
          return _jsonResponse(<String, dynamic>{});
        }),
      );
      final preferences = PairScriptPreferences.instance;
      await preferences.setSteps(_roomKey, const <PairScriptStep>[
        PairScriptStep(
          replyText: '封鎖回覆',
          warningLevel: PairScriptWarningLevel.blocked,
          blockText: '這則訊息先停在這裡。',
        ),
      ]);
      await preferences.setEnabled(_roomKey, true);
      final calls = <String>[];
      final chat = buildChatService(calls);
      final contacts = buildContactService();

      await pumpChat(tester, chat: chat, contacts: contacts);
      await tester.enterText(find.byType(TextField).first, '嗨');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(find.text(kPairScriptBlockedTitle), findsNothing);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(kPairScriptBlockedTitle), findsOneWidget);
      expect(find.text('這則訊息先停在這裡。'), findsOneWidget);
      expect(find.textContaining('冷卻中'), findsWidgets);
      expect(preferences.stateFor(_roomKey).isBlocked, isTrue);

      await tester.tap(find.text('確認'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(kPairScriptBlockedTitle), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'blocked step can omit the reply and waits three seconds for the modal',
    (tester) async {
      installTestSession();
      http.runWithClient(
        () => PushNotificationService.instance,
        () => MockClient((request) async {
          return _jsonResponse(<String, dynamic>{});
        }),
      );
      final preferences = PairScriptPreferences.instance;
      await preferences.setSteps(_roomKey, const <PairScriptStep>[
        PairScriptStep(
          replyText: '',
          warningLevel: PairScriptWarningLevel.blocked,
        ),
      ]);
      await preferences.setEnabled(_roomKey, true);
      final calls = <String>[];
      final chat = buildChatService(calls);
      final contacts = buildContactService();

      await pumpChat(tester, chat: chat, contacts: contacts);
      await tester.enterText(find.byType(TextField).first, '嗨');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));

      expect(find.text(kPairScriptBlockedTitle), findsNothing);
      expect(find.text('嗨'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      expect(find.text(kPairScriptBlockedTitle), findsOneWidget);
      final records = PairScriptHistory.instance.recordsFor(_roomKey);
      expect(records, hasLength(1));
      expect(records.single.replyText, isEmpty);
      expect(preferences.stateFor(_roomKey).isFinished, isTrue);

      await tester.tap(find.text('確認'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('tapping the room menu does not start the script hold', (
    tester,
  ) async {
    installTestSession();
    http.runWithClient(
      () => PushNotificationService.instance,
      () => MockClient((request) async {
        return _jsonResponse(<String, dynamic>{});
      }),
    );
    final calls = <String>[];
    final chat = buildChatService(calls);
    final contacts = buildContactService();

    await pumpChat(tester, chat: chat, contacts: contacts);
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));

    expect(find.text('配對腳本'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('holding the room menu for three seconds opens the script page', (
    tester,
  ) async {
    installTestSession();
    http.runWithClient(
      () => PushNotificationService.instance,
      () => MockClient((request) async {
        return _jsonResponse(<String, dynamic>{});
      }),
    );
    final calls = <String>[];
    final chat = buildChatService(calls);
    final contacts = buildContactService();

    await pumpChat(tester, chat: chat, contacts: contacts);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.more_vert_rounded)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 3));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('配對腳本'), findsOneWidget);
    expect(find.textContaining('與 單單學長 的配對腳本'), findsOneWidget);

    PushNotificationService.instance.didChangeAppLifecycleState(
      AppLifecycleState.paused,
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
