import 'dart:async';
import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/services/app_voice/app_voice_action_executor.dart';
import 'package:dating_app/services/app_voice/app_voice_conversation_updates.dart';
import 'package:dating_app/services/app_voice/app_voice_interaction.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_navigation_observer.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/voice_operational_status.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:dating_app/services/google_calendar_api_service.dart';
import 'package:dating_app/services/google_calendar_connection_controller.dart';
import 'package:dating_app/pages/main_page.dart';
import 'package:dating_app/pages/match_chat_page.dart';
import 'package:dating_app/pages/match_hub_page.dart';
import 'package:dating_app/pages/chat_room_page.dart';
import 'package:dating_app/pages/create_post_page.dart';
import 'package:dating_app/pages/mediator_private_chat_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_google_calendar_gateway.dart';
import 'support/memory_cache_store.dart';
import 'support/preference_source_fixture.dart';

class _ClearVoiceStatus extends VoiceStatusApi {
  @override
  Future<Map<String, dynamic>> chat(
    String contactId, {
    String attemptId = '',
  }) async => {
    'success': true,
    'data': {
      'cooldown': {
        'state': 'clear',
        'remaining_seconds': 0,
        'server_time': DateTime.now().toUtc().toIso8601String(),
        'until': null,
      },
    },
  };
}

class _ExecutorAuth implements AuthService {
  final models.User owner = models.User.fromMap(<String, dynamic>{
    r'$id': 'voice-owner',
    'name': '測試使用者',
    'status': true,
    'emailVerification': false,
    'phoneVerification': false,
    'mfa': false,
    'prefs': <String, dynamic>{},
    'targets': <dynamic>[],
  });

  @override
  Future<models.User?> getCurrentUser() async => owner;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth call: ${invocation.memberName}');
}

class _FailingAuth implements AuthService {
  @override
  Future<models.User?> getCurrentUser() async =>
      throw StateError('temporary_auth_unavailable');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth call: ${invocation.memberName}');
}

class _ProfileAwareAuth extends _ExecutorAuth {
  @override
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) async {
    if (userId != 'friend-a') throw StateError('profile unavailable');
    return models.Document.fromMap(<String, dynamic>{
      r'$id': userId,
      'name': 'Sideup Sunny',
    });
  }
}

class _SelfAuth extends _ExecutorAuth {
  @override
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) async => models.Document.fromMap(<String, dynamic>{
    r'$id': userId,
    'name': 'Sunny',
    'age': 25,
    'region': '台北市',
    'userinfo': '喜歡散步和安靜的咖啡店',
  });
}

class _BlockingProfileScope implements AppVoicePageScope {
  final Completer<AppVoiceActionResult> completion =
      Completer<AppVoiceActionResult>();

  @override
  AppVoicePageContext get voiceContext =>
      const AppVoicePageContext(scope: 'profile');

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) =>
      completion.future;
}

class _VoiceSessionRoomScope implements AppVoiceSessionRoomScope {
  _VoiceSessionRoomScope(this.voiceSessionRoomId);

  @override
  final String voiceSessionRoomId;

  @override
  bool get isDedicatedVoiceSessionRoom => true;

  int calls = 0;

  @override
  AppVoicePageContext get voiceContext =>
      const AppVoicePageContext(scope: 'ayue_public_named');

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    calls++;
    return const AppVoiceActionResult.success('沿用本次語音專用聊天室。');
  }
}

class _MainTabHarness extends StatefulWidget {
  const _MainTabHarness();

  @override
  State<_MainTabHarness> createState() => _MainTabHarnessState();
}

class _MainTabHarnessState extends State<_MainTabHarness> {
  @override
  void initState() {
    super.initState();
    MainPageController.instance.addListener(_selected);
  }

  void _selected() {
    final index = MainPageController.instance.takeRequestedIndex();
    if (index != null) MainPageController.instance.completeSelection(index);
  }

  @override
  void dispose() {
    MainPageController.instance.removeListener(_selected);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('main'));
}

class _RecordingInteraction extends AppVoiceInteractionController {
  _RecordingInteraction({required super.preferences});

  final List<String> taps = <String>[];

  @override
  bool get animationsEnabled => true;

  @override
  Future<bool> waitForAnchor(
    String id, {
    Duration timeout = const Duration(milliseconds: 900),
  }) async => true;

  @override
  Future<void> animateTap({
    Iterable<String> anchorIds = const <String>[],
    Offset? fallback,
  }) async {
    if (anchorIds.isNotEmpty) taps.add(anchorIds.first);
  }
}

AppVoiceAction _action(String intent, [Map<String, dynamic>? arguments]) =>
    AppVoiceAction(
      actionId: 'action-$intent',
      intent: intent,
      arguments: arguments ?? const <String, dynamic>{},
      confirmed: true,
    );

http.Response _finalAyueReply(
  String reply, {
  Map<String, dynamic>? choicePrompt,
  Map<String, dynamic>? choiceResolution,
  bool calendarStateChanged = false,
}) => http.Response(
  '${jsonEncode(<String, dynamic>{
    'type': 'final',
    'response': <String, dynamic>{'reply': reply, 'choice_prompt': ?choicePrompt, 'choice_resolution': ?choiceResolution, 'calendar_state_changed': calendarStateChanged},
  })}\n',
  200,
  headers: const <String, String>{
    'content-type': 'application/x-ndjson; charset=utf-8',
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // Successful room mutations now publish into the shared room cache.
    // Keep this widget suite off real disk I/O and give each fixture its own
    // login generation, including tests that intentionally use offline mode.
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppSession.instance.epoch++;
    GoogleCalendarConnectionController.instanceForTesting =
        GoogleCalendarConnectionController(
          gateway: FakeGoogleCalendarGateway(),
        );
  });
  tearDown(() {
    AppCache.instanceForTesting = null;
    GoogleCalendarConnectionController.instanceForTesting = null;
  });

  test(
    'leaving a voice page releases its pending action immediately',
    () async {
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('profile', true);
      final scope = _BlockingProfileScope();
      AppVoiceScopeRegistry.instance.register(scope);
      addTearDown(() {
        AppVoiceScopeRegistry.instance.unregister(scope);
        if (!scope.completion.isCompleted) {
          scope.completion.complete(
            const AppVoiceActionResult.failure('test finished'),
          );
        }
      });
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        preferences: preferences,
      );

      final pending = executor.execute(_action('profile.open'));
      await Future<void>.delayed(Duration.zero);
      AppVoiceScopeRegistry.instance.unregister(scope);
      final result = await pending.timeout(const Duration(milliseconds: 200));

      expect(result.success, isFalse);
      expect(result.message, contains('畫面已關閉'));
    },
  );

  testWidgets(
    'matching Ayue voice route can open again after returning to main',
    (tester) async {
      // Create the write queue inside this widget's fake-async zone so frame
      // pumping can finish the API hook's awaited cache publication.
      AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = _ExecutorAuth().owner.toMap();
      AppSession.instance.mode = SessionMode.offline;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      final navigatorKey = GlobalKey<NavigatorState>();
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('navigation', true);
      final interaction = _RecordingInteraction(preferences: preferences);
      addTearDown(interaction.dispose);
      var roomCreateCalls = 0;
      final ayueV3 = AyueV3ApiService(
        client: MockClient((request) async {
          if (request.method == 'POST' && request.url.path == '/api/ai_rooms') {
            roomCreateCalls++;
            return http.Response(
              '{"room":{"room_id":"voice-matching-room"}}',
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response('{}', 200);
        }),
      );
      addTearDown(ayueV3.dispose);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          navigatorObservers: <NavigatorObserver>[
            AppVoiceNavigationObserver.instance,
          ],
          home: const _MainTabHarness(),
        ),
      );
      final executor = AppVoiceActionExecutor(
        navigatorKey,
        auth: _ExecutorAuth(),
        ayueV3: ayueV3,
        preferences: preferences,
        interaction: interaction,
      );

      final first = executor.execute(
        _action('app.navigate', <String, dynamic>{
          'destination': 'matching_ayue',
        }),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect((await first).success, isTrue);
      expect(find.byType(MatchChatPage), findsOneWidget);
      expect(
        tester.widget<MatchChatPage>(find.byType(MatchChatPage)).aiRoomId,
        'voice-matching-room',
      );
      expect(
        tester
            .widget<MatchChatPage>(find.byType(MatchChatPage))
            .requireExactRoom,
        isTrue,
      );
      expect(interaction.taps.take(2), <String>[
        'voice.nav.matching',
        'voice.matching.find_ayue',
      ]);

      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('main'), findsOneWidget);

      final second = executor.execute(
        const AppVoiceAction(
          actionId: 'matching-ayue-second-open',
          intent: 'app.navigate',
          arguments: <String, dynamic>{'destination': 'matching_ayue'},
          confirmed: true,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect((await second).success, isTrue);
      expect(find.byType(MatchChatPage), findsOneWidget);
      expect(roomCreateCalls, 1);
      expect(
        tester.widget<MatchChatPage>(find.byType(MatchChatPage)).aiRoomId,
        'voice-matching-room',
      );

      final openChatList = executor.execute(
        const AppVoiceAction(
          actionId: 'leave-ayue-for-chat-list',
          intent: 'app.navigate',
          arguments: <String, dynamic>{'destination': 'chat'},
          confirmed: true,
        ),
      );
      await tester.pumpAndSettle();
      expect((await openChatList).success, isTrue);
      expect(find.byType(MatchChatPage), findsNothing);
      expect(find.text('main'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('returning to a main tab animates the visible back target', (
    tester,
  ) async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = _ExecutorAuth().owner.toMap();
    AppSession.instance.mode = SessionMode.offline;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
    final navigatorKey = GlobalKey<NavigatorState>();
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setPermission('navigation', true);
    final interaction = _RecordingInteraction(preferences: preferences);
    addTearDown(interaction.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: <NavigatorObserver>[
          AppVoiceNavigationObserver.instance,
        ],
        home: const _MainTabHarness(),
      ),
    );
    navigatorKey.currentState!.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('details')),
      ),
    );
    await tester.pumpAndSettle();
    final executor = AppVoiceActionExecutor(
      navigatorKey,
      auth: _ExecutorAuth(),
      preferences: preferences,
      interaction: interaction,
    );

    final pending = executor.execute(
      _action('app.navigate', <String, dynamic>{'destination': 'chat'}),
    );
    await tester.pumpAndSettle();
    final result = await pending;

    expect(result.success, isTrue, reason: result.message);
    expect(interaction.taps, contains('voice.navigation.back'));
    expect(
      interaction.taps.indexOf('voice.navigation.back'),
      lessThan(interaction.taps.indexOf('voice.nav.chat')),
    );
    expect(find.text('main'), findsOneWidget);
  });

  testWidgets('private Ayue open navigates without sending a question', (
    tester,
  ) async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = _ExecutorAuth().owner.toMap();
    AppSession.instance.mode = SessionMode.offline;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: <NavigatorObserver>[
          AppVoiceNavigationObserver.instance,
        ],
        home: const _MainTabHarness(),
      ),
    );
    final matchmaking = MatchmakingApiService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'contacts': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'friend-a',
                'name': '對方',
                'role': 'user',
                'context': '',
                'is_locked': false,
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        ),
      ),
    );
    addTearDown(matchmaking.dispose);
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setPermission('private_ayue', true);
    await preferences.setPermission('chat_list', true);
    final executor = AppVoiceActionExecutor(
      navigatorKey,
      auth: _ProfileAwareAuth(),
      matchmaking: matchmaking,
      preferences: preferences,
    );

    final pending = executor.execute(
      _action('ayue.private_open', <String, dynamic>{
        'contact_name': 'Sideup Sunny',
      }),
    );
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    final result = await pending;

    expect(result.success, isTrue, reason: result.message);
    expect(find.byType(MediatorPrivateChatPage), findsOneWidget);
    final page = tester.widget<MediatorPrivateChatPage>(
      find.byType(MediatorPrivateChatPage),
    );
    expect(page.otherUserId, 'friend-a');
    expect(page.initialVoiceMessage, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    PushNotificationService.instance.didChangeAppLifecycleState(
      AppLifecycleState.paused,
    );
    await tester.pump();
  });

  test('voice safety actions use the verified block APIs', () async {
    final matchmaking = MatchmakingApiService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'contacts': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'friend-a',
                'name': '對方',
                'role': 'user',
                'context': '',
                'is_locked': false,
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        ),
      ),
    );
    final requests = <http.Request>[];
    final chat = ChatService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return http.Response(
            '{"blocked_user_ids":["friend-a"]}',
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        return http.Response(
          '{"already":false}',
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      }),
    );
    addTearDown(() {
      matchmaking.dispose();
      chat.dispose();
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setPermission('chat_list', true);
    await preferences.setPermission('safety_actions', true);
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _ProfileAwareAuth(),
      matchmaking: matchmaking,
      chat: chat,
      preferences: preferences,
    );

    final block = await executor.execute(
      _action('safety.block_user', <String, dynamic>{
        'contact_name': 'Sideup Sunny',
      }),
    );
    final list = await executor.execute(_action('safety.blocked_users_query'));
    final unblock = await executor.execute(
      _action('safety.unblock_user', <String, dynamic>{
        'contact_name': 'Sideup Sunny',
      }),
    );

    expect(block.success, isTrue, reason: block.message);
    expect(list.success, isTrue, reason: list.message);
    expect(list.message, contains('Sideup Sunny'));
    expect(unblock.success, isTrue, reason: unblock.message);
    final blockBody =
        jsonDecode(
              requests
                  .firstWhere(
                    (request) => request.url.path.endsWith('risk_block'),
                  )
                  .body,
            )
            as Map<String, dynamic>;
    final unblockBody =
        jsonDecode(
              requests
                  .firstWhere(
                    (request) => request.url.path.endsWith('risk_unblock'),
                  )
                  .body,
            )
            as Map<String, dynamic>;
    expect(blockBody, containsPair('blocked_id', 'friend-a'));
    expect(unblockBody, containsPair('blocked_id', 'friend-a'));
  });

  test(
    'matching Ayue reuses one room until the voice session is cleared',
    () async {
      var streamCalls = 0;
      var roomCreateCalls = 0;
      final client = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/ai_rooms') {
          roomCreateCalls++;
          return http.Response(
            '{"room":{"room_id":"voice-matching-room-$roomCreateCalls"}}',
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        expect(request.url.path, '/api/direct_chat/stream');
        final body = jsonDecode(request.body);
        streamCalls++;
        expect(
          body['ai_room_id'],
          streamCalls <= 2 ? 'voice-matching-room-1' : 'voice-matching-room-2',
        );
        return _finalAyueReply(streamCalls == 1 ? '配對還在進行中。' : '還沒有新的配對結果。');
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );
      final updateFuture = AppVoiceConversationUpdates.instance.stream.first;

      final result = await executor.execute(
        _action('match.ayue_query', <String, dynamic>{
          'question': '我適合什麼樣的對象？',
        }),
      );
      final followUp = await executor.execute(
        const AppVoiceAction(
          actionId: 'matching-follow-up',
          intent: 'match.ayue_query',
          arguments: <String, dynamic>{'question': '還有什麼建議？'},
          confirmed: true,
        ),
      );
      executor.clearVoiceSessionState();
      final nextSession = await executor.execute(
        const AppVoiceAction(
          actionId: 'matching-next-session',
          intent: 'match.ayue_query',
          arguments: <String, dynamic>{'question': '我想重新聊聊配對條件'},
          confirmed: true,
        ),
      );

      expect(result.success, isTrue, reason: result.message);
      expect(followUp.success, isTrue, reason: followUp.message);
      expect(nextSession.success, isTrue, reason: nextSession.message);
      expect(result.message, contains('還在進行中'));
      expect(followUp.message, contains('沒有新的配對結果'));
      expect(roomCreateCalls, 2);
      expect(streamCalls, 3);
      final update = await updateFuture;
      expect(update.surface, AppVoiceConversationSurface.publicAyue);
      expect(update.userId, 'voice-owner');
    },
  );

  test(
    'an old visible voice room cannot capture the next voice session',
    () async {
      var roomCreateCalls = 0;
      var streamCalls = 0;
      final client = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/ai_rooms') {
          roomCreateCalls++;
          return http.Response(
            '{"room":{"room_id":"voice-session-room-$roomCreateCalls"}}',
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        expect(request.url.path, '/api/direct_chat/stream');
        streamCalls++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['ai_room_id'], 'voice-session-room-$roomCreateCalls');
        return _finalAyueReply('第 $roomCreateCalls 次語音工作階段。');
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );

      final first = await executor.execute(
        _action('personality.explore', <String, dynamic>{'message': '開始探索'}),
      );
      final oldPage = _VoiceSessionRoomScope('voice-session-room-1');
      AppVoiceScopeRegistry.instance.register(oldPage);
      addTearDown(() => AppVoiceScopeRegistry.instance.unregister(oldPage));
      final sameSession = await executor.execute(
        const AppVoiceAction(
          actionId: 'same-session-personality',
          intent: 'personality.explore',
          arguments: <String, dynamic>{'message': '我會先觀察'},
          confirmed: true,
        ),
      );

      executor.clearVoiceSessionState();
      final nextSession = await executor.execute(
        const AppVoiceAction(
          actionId: 'next-session-personality',
          intent: 'personality.explore',
          arguments: <String, dynamic>{'message': '重新開始探索'},
          confirmed: true,
        ),
      );

      expect(first.success, isTrue, reason: first.message);
      expect(sameSession.success, isTrue, reason: sameSession.message);
      expect(nextSession.success, isTrue, reason: nextSession.message);
      expect(oldPage.calls, 1);
      expect(roomCreateCalls, 2);
      expect(streamCalls, 2);
    },
  );

  test('new match request is sent inside a dedicated voice room', () async {
    final paths = <String>[];
    Map<String, dynamic>? streamBody;
    final ayue = AyueV3ApiService(
      client: MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/api/ai_rooms') {
          return http.Response(
            '{"room":{"room_id":"voice-new-match-room"}}',
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        expect(request.url.path, '/api/direct_chat/stream');
        streamBody = jsonDecode(request.body) as Map<String, dynamic>;
        return _finalAyueReply('好，我會在這個新聊天室幫你找新的配對。');
      }),
    );
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setPermission('match_ayue', true);
    await preferences.setPermission('match_actions', true);
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _ExecutorAuth(),
      ayueV3: ayue,
      preferences: preferences,
    );

    final result = await executor.execute(
      _action('match.ayue_query', <String, dynamic>{'question': '我要配對新的人'}),
    );

    expect(result.success, isTrue, reason: result.message);
    expect(result.message, contains('新聊天室'));
    expect(paths, <String>['/api/ai_rooms', '/api/direct_chat/stream']);
    expect(paths, isNot(contains('/api/match/request')));
    expect(streamBody?['ai_room_id'], 'voice-new-match-room');
    expect(streamBody?['message'], '我要配對新的人');
  });

  test(
    'matching progress reads canonical status without asking Ayue',
    () async {
      var statusReads = 0;
      final client = MockClient((request) async {
        expect(request.url.path, '/api/match/status');
        statusReads++;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'search': <String, dynamic>{
              'status': 'running',
              'step': 'ranking_candidates',
              'progress': 64,
              'cancellable': true,
            },
            'pending_action_count': 1,
            'waiting_other_count': 0,
            'hub_cards': <dynamic>[],
            'status_snapshot': <String, dynamic>{},
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });
      final matchmaking = MatchmakingApiService(
        baseUrl: 'https://service.misproject.us.ci',
        client: MockClient((request) async {
          expect(request.url.path, '/api/contacts');
          return http.Response(
            jsonEncode(<String, dynamic>{
              'contacts': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'friend-1',
                  'name': '小美',
                  'role': 'user',
                  'context': '',
                  'is_locked': false,
                  'latest_message': '',
                },
              ],
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }),
      );
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('public_ayue', false);
      await preferences.setPermission('match_ayue', false);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        matchmaking: matchmaking,
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );

      final result = await executor.execute(
        _action('match.query', <String, dynamic>{'view': 'status'}),
      );

      expect(result.success, isTrue, reason: result.message);
      expect(result.message, contains('64%'));
      expect(result.message, contains('正在比較合適程度'));
      expect(result.message, contains('1 則等你確認'));
      expect(result.message, isNot(contains('小美')));
      expect(statusReads, 1);
    },
  );

  test(
    'combined place and companion query respects places permission',
    () async {
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('places', false);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        preferences: preferences,
      );
      final result = await executor.execute(
        _action('match.ayue_query', <String, dynamic>{
          'question': '台南有什麼好玩，並且推薦我應該和誰一起去？',
        }),
      );

      expect(result.success, isFalse);
      expect(result.errorCode, 'permission_denied');
    },
  );

  testWidgets('concurrent post commands reuse the first draft page', (
    tester,
  ) async {
    final session = AppSession.instance;
    final previousUser = session.user;
    final previousMode = session.mode;
    final previousReady = session.profileReady;
    session.user = _SelfAuth().owner.toMap();
    session.mode = SessionMode.online;
    session.profileReady = true;
    addTearDown(() {
      session.user = previousUser;
      session.mode = previousMode;
      session.profileReady = previousReady;
    });
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigatorKey, home: const _MainTabHarness()),
    );
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setPermission('post_draft', true);
    final executor = AppVoiceActionExecutor(
      navigatorKey,
      auth: _SelfAuth(),
      preferences: preferences,
    );

    final first = executor.execute(
      const AppVoiceAction(
        actionId: 'post-caption-first',
        intent: 'post.open_draft',
        arguments: <String, dynamic>{'caption': '第一段文字'},
        confirmed: true,
      ),
    );
    final second = executor.execute(
      const AppVoiceAction(
        actionId: 'post-caption-second',
        intent: 'post.open_draft',
        arguments: <String, dynamic>{'caption': '第二段文字'},
        confirmed: true,
      ),
    );
    await tester.pumpAndSettle();
    final results = await Future.wait([first, second]);

    expect(results.every((result) => result.success), isTrue);
    expect(find.byType(CreatePostPage), findsOneWidget);
    expect(find.text('第二段文字'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'voice lists real accepted contacts and resolves a spoken recipient',
    () async {
      final matchmaking = MatchmakingApiService(
        baseUrl: 'https://service.misproject.us.ci',
        client: MockClient((request) async {
          expect(request.url.path, '/api/contacts');
          return http.Response(
            jsonEncode(<String, dynamic>{
              'contacts': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'ai_assistant',
                  'name': '阿月',
                  'role': 'system',
                  'context': '',
                  'is_locked': false,
                },
                <String, dynamic>{
                  'id': 'friend-a',
                  'name': '對方',
                  'role': 'user',
                  'context': '',
                  'is_locked': false,
                  'unread_count': 2,
                },
                <String, dynamic>{
                  'id': 'friend-b',
                  'name': '小美',
                  'role': 'user',
                  'context': '',
                  'is_locked': false,
                },
                <String, dynamic>{
                  'id': 'locked',
                  'name': '不能聊天的人',
                  'role': 'user',
                  'context': '',
                  'is_locked': true,
                },
              ],
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }),
      );
      Map<String, dynamic>? sentBody;
      final chat = ChatService(
        statusApi: _ClearVoiceStatus(),
        client: MockClient((request) async {
          expect(request.url.path, '/api/direct_chat');
          sentBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'risk_assessment': <String, dynamic>{
                'level': 'safe',
                'delivery': 'delivered',
              },
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }),
      );
      addTearDown(() {
        matchmaking.dispose();
        chat.dispose();
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('chat_list', true);
      await preferences.setPermission('chat_send', true);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ProfileAwareAuth(),
        matchmaking: matchmaking,
        chat: chat,
        preferences: preferences,
      );

      final contacts = await executor.execute(_action('contacts.query'));
      final sent = await executor.execute(
        _action('chat.request_send', <String, dynamic>{
          'contact_name': 'Sideup Sunny',
          'message': '明天有空嗎？',
        }),
      );

      expect(contacts.success, isTrue, reason: contacts.message);
      expect(contacts.message, contains('Sideup Sunny、小美'));
      expect(contacts.message, contains('Sideup Sunny有2則未讀'));
      expect(contacts.message, isNot(contains('阿月')));
      expect(contacts.message, isNot(contains('不能聊天的人')));
      expect(sent.success, isTrue, reason: sent.message);
      expect(sent.message, contains('訊息已傳送給Sideup Sunny'));
      expect(sent.message, contains('聊天室暫時無法開啟'));
      expect(sentBody, containsPair('contact_id', 'friend-a'));
      expect(sentBody, containsPair('message', '明天有空嗎？'));
    },
  );

  test(
    'voice reads self profile and can read or add Ayue memory directly',
    () async {
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      final auth = _SelfAuth();
      AppSession.instance.user = auth.owner.toMap();
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      final matchmaking = MatchmakingApiService(
        client: MockClient((request) async {
          expect(request.url.path, '/api/init');
          return http.Response(
            jsonEncode(<String, dynamic>{
              'my_context': '最近想多認識喜歡戶外活動的人',
              'my_bf_summary': '溫和而且重視傾聽',
              'my_deep_summary': '',
              'optimization_items': <dynamic>[],
              'profile_memories': <dynamic>[],
              'is_complete': true,
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }),
      );
      Map<String, dynamic>? addedBody;
      final ayue = AyueV3ApiService(
        agentJwtProvider: () async => 'fixture-owner-jwt',
        client: MockClient((request) async {
          if (request.url.path == '/api/profile/preferences/bootstrap/source') {
            return http.Response(
              jsonEncode(
                preferenceSourceFixture([
                  <String, dynamic>{
                    'key': 'basketball',
                    'label': '打籃球',
                    'stance': 'like',
                    'category': 'preference',
                  },
                ]),
              ),
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          expect(request.url.path, '/api/profile/memories/add');
          addedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'status': 'success',
              'memory': <String, dynamic>{
                'key': 'quiet_cafe',
                'label': '安靜的咖啡店',
                'semantic_text': addedBody!['label'],
                'canonicalization_version': 'v2',
                'fidelity_status': 'complete',
                'stance': 'like',
                'category': 'preference',
              },
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }),
      );
      addTearDown(() {
        matchmaking.dispose();
        ayue.dispose();
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('memory_read', true);
      await preferences.setPermission('memory_write', true);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: auth,
        matchmaking: matchmaking,
        ayueV3: ayue,
        preferences: preferences,
      );

      final identity = await executor.execute(
        _action('self.query', <String, dynamic>{'detail': 'name'}),
      );
      final summary = await executor.execute(
        const AppVoiceAction(
          actionId: 'self-summary',
          intent: 'self.query',
          arguments: <String, dynamic>{'detail': 'summary'},
          confirmed: true,
        ),
      );
      final memories = await executor.execute(
        _action('memory.query', <String, dynamic>{'query': ''}),
      );
      final added = await executor.execute(
        _action('memory.add', <String, dynamic>{
          'label': '安靜的咖啡店',
          'stance': 'like',
        }),
      );

      expect(identity.message, '你是Sunny。');
      expect(summary.message, contains('溫和而且重視傾聽'));
      expect(summary.message, contains('最近想多認識'));
      expect(memories.message, '阿月記得你喜歡打籃球。');
      final general = await executor.execute(
        _action('memory.query', {'query': '你記得我什麼？'}),
      );
      expect(general.message, contains('打籃球'));
      final unmatched = await executor.execute(
        _action('memory.query', {'query': '游泳'}),
      );
      expect(unmatched.message, contains('已讀取 1 則記憶'));
      expect(unmatched.message, contains('打籃球'));
      expect(added.success, isTrue, reason: added.message);
      expect(added.message, '我記住了：你喜歡安靜的咖啡店。');
      expect(addedBody, containsPair('user_id', auth.owner.$id));
      expect(addedBody, containsPair('stance', 'like'));
      for (final count in [499, 500, 501]) {
        final value = '😀' * count;
        final result = await executor.execute(
          AppVoiceAction(
            actionId: 'unicode-memory-$count',
            intent: 'memory.add',
            arguments: {'label': value, 'stance': 'like'},
            confirmed: true,
          ),
        );
        expect(result.success, count <= 500, reason: result.message);
        if (count <= 500) expect(addedBody!['label'], value);
      }
    },
  );

  testWidgets('confirmed voice message opens the resolved recipient chat', (
    tester,
  ) async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = _ExecutorAuth().owner.toMap();
    AppSession.instance.mode = SessionMode.offline;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: <NavigatorObserver>[
          AppVoiceNavigationObserver.instance,
        ],
        home: const _MainTabHarness(),
      ),
    );
    final matchmaking = MatchmakingApiService(
      client: MockClient(
        (request) async => http.Response(
          jsonEncode(<String, dynamic>{
            'contacts': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'friend-a',
                'name': '對方',
                'role': 'user',
                'context': '',
                'is_locked': false,
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        ),
      ),
    );
    final chat = ChatService(
      statusApi: _ClearVoiceStatus(),
      client: MockClient(
        (request) async => http.Response(
          jsonEncode(<String, dynamic>{
            'risk_assessment': <String, dynamic>{
              'level': 'safe',
              'delivery': 'delivered',
            },
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        ),
      ),
    );
    addTearDown(() {
      matchmaking.dispose();
      chat.dispose();
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setPermission('chat_send', true);
    final executor = AppVoiceActionExecutor(
      navigatorKey,
      auth: _ProfileAwareAuth(),
      matchmaking: matchmaking,
      chat: chat,
      preferences: preferences,
    );

    final pending = executor.execute(
      _action('chat.request_send', <String, dynamic>{
        'contact_name': 'Sideup Sunny',
        'message': '明天有空嗎？',
      }),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    final result = await pending;

    expect(result.success, isTrue, reason: result.message);
    expect(result.message, contains('聊天室已開啟'));
    expect(find.byType(ChatRoomPage), findsOneWidget);
    expect(find.text('Sideup Sunny'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    PushNotificationService.instance.didChangeAppLifecycleState(
      AppLifecycleState.paused,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  test(
    'spoken matching confirmation consumes the existing choice card',
    () async {
      final sent = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/ai_rooms') {
          return http.Response(
            '{"room":{"room_id":"voice-matching-room"}}',
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sent.add(body);
        if (sent.length == 1) {
          return _finalAyueReply(
            '要開始找喜歡籃球的人嗎？',
            choicePrompt: <String, dynamic>{
              'id': 'matching-choice-1',
              'state': 'pending',
              'expires_at': 0,
              'confirm_label': '確認開始',
              'cancel_label': '取消',
            },
          );
        }
        return _finalAyueReply(
          '已開始幫你尋找。',
          choiceResolution: <String, dynamic>{
            'id': 'matching-choice-1',
            'state': 'confirmed',
            'selected': 'confirm',
            'expires_at': 0,
          },
        );
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('match_actions', true);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );

      final preview = await executor.execute(
        _action('match.ayue_query', <String, dynamic>{'question': '幫我找喜歡籃球的人'}),
      );
      final confirmed = await executor.execute(
        const AppVoiceAction(
          actionId: 'matching-confirm',
          intent: 'match.ayue_query',
          arguments: <String, dynamic>{'question': '確認'},
          confirmed: true,
        ),
      );

      expect(preview.success, isTrue, reason: preview.message);
      expect(confirmed.success, isTrue, reason: confirmed.message);
      expect(sent.last['message'], '');
      expect(sent.last['choice_id'], 'matching-choice-1');
      expect(sent.last['choice_action'], 'confirm');
    },
  );

  testWidgets(
    'match hub reads cards and accepts only after oral confirmation',
    (tester) async {
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      final auth = _ExecutorAuth();
      AppSession.instance.user = auth.owner.toMap();
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          navigatorObservers: <NavigatorObserver>[
            AppVoiceNavigationObserver.instance,
          ],
          home: const _MainTabHarness(),
        ),
      );
      final requests = <http.Request>[];
      final card = <String, dynamic>{
        'match_id': 'match-1',
        'canonical_status': 'draft',
        'stage': 'incoming_decision',
        'proposal_revision': 3,
        'proposal_namespace': 'relationship_match',
        'counterparty_nickname': '小美',
        'viewer_reason': '你們都喜歡打籃球，也習慣週末運動。',
      };
      final client = MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/api/match/status') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'search': <String, dynamic>{'status': 'idle'},
              'hub_room_id': 'ai_room::voice-owner::match_hub',
              'feature_flags': <String, dynamic>{'match_hub_v1': true},
              'pending_action_count': 1,
              'waiting_other_count': 0,
              'hub_cards': <Map<String, dynamic>>[
                card,
                {
                  ...card,
                  'match_id': 'old-declined',
                  'canonical_status': 'declined',
                  'stage': 'completed',
                  'counterparty_nickname': '小明',
                },
                {
                  ...card,
                  'match_id': 'old-accepted',
                  'canonical_status': 'accepted',
                  'stage': 'completed',
                  'counterparty_nickname': '小安',
                },
                {
                  ...card,
                  'match_id': 'old-expired',
                  'canonical_status': 'expired',
                  'stage': 'completed',
                  'counterparty_nickname': '小華',
                },
              ],
              'status_snapshot': <String, dynamic>{},
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        if (request.url.path == '/api/messages/ai_assistant') {
          expect(
            request.url.queryParameters['ai_room_id'],
            'ai_room::voice-owner::match_hub',
          );
          return http.Response(
            jsonEncode(<String, dynamic>{'messages': <dynamic>[]}),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        expect(request.url.path, '/api/match/decision');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['match_id'], 'match-1');
        expect(body['action'], 'accept');
        expect(body['expected_status'], 'draft');
        expect(body['expected_revision'], 3);
        return http.Response(
          jsonEncode(<String, dynamic>{
            'status': 'success',
            'new_status': 'pending',
            'proposal_revision': 4,
            'proposal_namespace': 'relationship_match',
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('match_actions', true);
      final executor = AppVoiceActionExecutor(
        navigatorKey,
        auth: auth,
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );

      final readFuture = executor.execute(
        _action('match.query', <String, dynamic>{'view': 'hub'}),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      final read = await readFuture;
      final preview = await executor.execute(
        _action('ayue.public_query', <String, dynamic>{
          'domain': 'matching',
          'question': '接受第一個牽線邀請',
        }),
      );
      final confirmed = await executor.execute(
        _action('ayue.public_query', <String, dynamic>{
          'domain': 'matching',
          'question': '確認',
        }),
      );

      expect(read.success, isTrue, reason: read.message);
      expect(read.message, isNot(contains('小美')));
      expect(read.message, isNot(contains('小明')));
      expect(read.message, isNot(contains('小華')));
      expect(read.message, contains('小安'));
      expect(read.message, contains('喜歡打籃球'));
      expect(read.message, contains('目前待你回覆 1 則'));
      expect(read.message, contains('歷史已拒絕 1 則'));
      expect(read.message, contains('歷史已接受 1 則'));
      expect(read.message, contains('歷史已過期 1 則'));
      expect(find.byType(MatchHubPage), findsOneWidget);
      expect(preview.success, isTrue, reason: preview.message);
      expect(preview.message, contains('請說「確認」'));
      expect(confirmed.success, isTrue, reason: confirmed.message);
      expect(confirmed.message, contains('等待對方'));
      expect(
        requests.where((request) => request.url.path == '/api/match/decision'),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('match status opens Hub and narrates the current search', (
    tester,
  ) async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    final auth = _ExecutorAuth();
    AppSession.instance.user = auth.owner.toMap();
    AppSession.instance.mode = SessionMode.online;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: <NavigatorObserver>[
          AppVoiceNavigationObserver.instance,
        ],
        home: const _MainTabHarness(),
      ),
    );
    final client = MockClient((request) async {
      if (request.url.path == '/api/match/status') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'search': <String, dynamic>{
              'status': 'running',
              'step': 'matchmaker_response',
              'progress_percent': 75,
            },
            'hub_room_id': 'ai_room::voice-owner::match_hub',
            'feature_flags': <String, dynamic>{'match_hub_v1': true},
            'pending_action_count': 0,
            'waiting_other_count': 0,
            'hub_cards': <Map<String, dynamic>>[],
            'status_snapshot': <String, dynamic>{},
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      }
      return http.Response('{"messages":[]}', 200);
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    final executor = AppVoiceActionExecutor(
      navigatorKey,
      auth: auth,
      ayueV3: AyueV3ApiService(client: client),
      preferences: preferences,
    );

    final readFuture = executor.execute(
      _action('match.query', <String, dynamic>{'view': 'status'}),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    final read = await readFuture;

    expect(read.success, isTrue, reason: read.message);
    expect(find.byType(MatchHubPage), findsOneWidget);
    expect(read.message, contains('搜尋流程進度 75%'));
    expect(read.message, contains('並非配對成功機率'));
    expect(read.message, contains('上方是待你回覆'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'match hub never claims it opened when navigation is unavailable',
    () async {
      final card = <String, dynamic>{
        'match_id': 'match-1',
        'canonical_status': 'draft',
        'stage': 'incoming_decision',
        'counterparty_nickname': '小美',
      };
      final client = MockClient((request) async {
        if (request.url.path == '/api/match/status') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'search': <String, dynamic>{'status': 'idle'},
              'hub_room_id': '',
              'pending_action_count': 1,
              'hub_cards': <Map<String, dynamic>>[card],
              'status_snapshot': <String, dynamic>{},
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        throw StateError('unexpected request');
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );
      final result = await executor.execute(
        _action('match.query', <String, dynamic>{'view': 'hub'}),
      );
      expect(result.success, isFalse);
      expect(result.message, contains('無法開啟阿月牽線頁'));
      expect(result.message, isNot(contains('已開啟')));
    },
  );

  test('personality exploration uses the voice-session room', () async {
    var roomCreateCalls = 0;
    final sentBodies = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.method == 'POST' && request.url.path == '/api/ai_rooms') {
        roomCreateCalls++;
        return http.Response(
          '{"room":{"room_id":"voice-personality-room-$roomCreateCalls"}}',
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      }
      expect(request.url.path, '/api/direct_chat/stream');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      sentBodies.add(body);
      return _finalAyueReply('在人多的場合，你通常先觀察還是先開口？');
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _ExecutorAuth(),
      ayueV3: AyueV3ApiService(client: client),
      preferences: preferences,
    );

    final result = await executor.execute(
      _action('personality.explore', <String, dynamic>{'message': '開始個性探索'}),
    );
    final followUp = await executor.execute(
      const AppVoiceAction(
        actionId: 'personality-follow-up',
        intent: 'personality.explore',
        arguments: <String, dynamic>{'message': '我通常會先觀察'},
        confirmed: true,
      ),
    );

    expect(result.success, isTrue, reason: result.message);
    expect(followUp.success, isTrue, reason: followUp.message);
    expect(result.message, contains('先觀察還是先開口'));
    expect(roomCreateCalls, 1);
    expect(sentBodies.map((body) => body['message']), <String>[
      '開始個性探索',
      '我通常會先觀察',
    ]);
    expect(
      sentBodies.map((body) => body['ai_room_id']),
      everyElement('voice-personality-room-1'),
    );
  });

  test('named date request enters the existing private Ayue room', () async {
    Map<String, dynamic>? privateRequest;
    final matchmaking = MatchmakingApiService(
      baseUrl: 'https://service.misproject.us.ci',
      client: MockClient((request) async {
        expect(request.url.path, '/api/contacts');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'contacts': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'friend-1',
                'name': '小美',
                'role': 'user',
                'context': '',
                'is_locked': false,
                'latest_message': '',
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      }),
    );
    final ayue = AyueV3ApiService(
      client: MockClient((request) async {
        expect(request.url.path, '/api/mediator/private/stream');
        privateRequest = jsonDecode(request.body) as Map<String, dynamic>;
        return _finalAyueReply('好，我先幫你問小美想不想安排約會。');
      }),
    );
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setPermission('private_ayue', true);
    await preferences.setPermission('chat_content', true);
    await preferences.setPermission('match_actions', true);
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _ExecutorAuth(),
      matchmaking: matchmaking,
      ayueV3: ayue,
      preferences: preferences,
    );
    final updateFuture = AppVoiceConversationUpdates.instance.stream.firstWhere(
      (update) => update.surface == AppVoiceConversationSurface.privateAyue,
    );

    final result = await executor.execute(
      _action('ayue.private_query', <String, dynamic>{
        'contact_name': '小美',
        'question': '我想要和小美安排約會',
      }),
    );
    final update = await updateFuture;

    expect(result.success, isTrue, reason: result.message);
    expect(update.userId, 'voice-owner');
    expect(update.otherUserId, 'friend-1');
    expect(privateRequest?['other_id'], 'friend-1');
    expect(privateRequest?['message'], '我想要和小美安排約會');
  });

  test(
    'calendar query reads events directly without Public Ayue navigation',
    () async {
      final previousUser = AppSession.instance.user;
      AppSession.instance.user = <String, dynamic>{r'$id': 'voice-owner'};
      addTearDown(() => AppSession.instance.user = previousUser);
      final client = MockClient((request) async {
        if (request.url.path == '/api/calendar/settings') {
          return http.Response('{"mediator_calendar_access":true}', 200);
        }
        expect(request.url.path, '/api/calendar/events');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'events': <Map<String, dynamic>>[
              <String, dynamic>{
                'event_id': 'event-1',
                'source_type': 'personal',
                'status': 'confirmed',
                'title': '籃球練習',
                'start_at': '2026-09-12T10:00:00+08:00',
                'end_at': '2026-09-12T12:00:00+08:00',
                'timezone': 'Asia/Taipei',
                'location': '高雄市立體育館',
                'notes': '',
                'revision': 1,
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _FailingAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
        now: () => DateTime(2026, 9, 11, 9),
      );

      final result = await executor.execute(
        _action('calendar.query', <String, dynamic>{'range': 'weekend'}),
      );

      expect(result.success, isTrue, reason: result.message);
      expect(result.message, contains('籃球練習'));
      expect(result.message, contains('高雄市立體育館'));
    },
  );

  test(
    'calendar query includes connected Google events as read-only data',
    () async {
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = <String, dynamic>{r'$id': 'voice-owner'};
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      final googleEvent = AyueCalendarEvent.fromJson(<String, dynamic>{
        'event_id': 'google-event',
        'source_type': 'google',
        'status': 'confirmed',
        'title': 'Google 晚餐',
        'start_at': '2026-09-12T18:00:00+08:00',
        'end_at': '2026-09-12T19:00:00+08:00',
        'timezone': 'Asia/Taipei',
        'location': '台北 101',
        'notes': '',
        'revision': 0,
      });
      GoogleCalendarConnectionController.instanceForTesting =
          GoogleCalendarConnectionController(
            gateway: FakeGoogleCalendarGateway(
              status: const GoogleCalendarConnectionStatus(
                state: GoogleCalendarConnectionState.connected,
                connected: true,
              ),
              events: <AyueCalendarEvent>[googleEvent],
            ),
          );
      final client = MockClient((request) async {
        if (request.url.path == '/api/calendar/settings') {
          return http.Response('{"mediator_calendar_access":true}', 200);
        }
        return http.Response('{"events":[]}', 200);
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _FailingAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
        now: () => DateTime(2026, 9, 11, 9),
      );

      final result = await executor.execute(
        _action('calendar.query', <String, dynamic>{'range': 'weekend'}),
      );

      expect(result.success, isTrue, reason: result.message);
      expect(result.message, contains('Google 晚餐'));
      expect(result.message, contains('台北 101'));
    },
  );

  test('Google-only calendar query does not read the App calendar', () async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = <String, dynamic>{r'$id': 'voice-owner'};
    AppSession.instance.mode = SessionMode.online;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
    final gateway = FakeGoogleCalendarGateway(
      status: const GoogleCalendarConnectionStatus(
        state: GoogleCalendarConnectionState.connected,
        connected: true,
      ),
      events: <AyueCalendarEvent>[
        AyueCalendarEvent.fromJson(<String, dynamic>{
          'event_id': 'google-only',
          'source_type': 'google',
          'status': 'confirmed',
          'title': '月底 Google 計畫',
          'start_at': '2026-09-30T18:00:00+08:00',
          'end_at': '2026-09-30T19:00:00+08:00',
          'timezone': 'Asia/Taipei',
          'location': '',
          'notes': '',
          'revision': 0,
        }),
      ],
    );
    GoogleCalendarConnectionController.instanceForTesting =
        GoogleCalendarConnectionController(gateway: gateway);
    var appCalendarReads = 0;
    final client = MockClient((request) async {
      appCalendarReads++;
      return http.Response('unexpected App calendar request', 500);
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _FailingAuth(),
      ayueV3: AyueV3ApiService(client: client),
      preferences: preferences,
      now: () => DateTime(2026, 9, 15, 9),
    );

    final result = await executor.execute(
      _action('calendar.query', <String, dynamic>{
        'source': 'google',
        'start_date': '2026-09-15',
        'end_date': '2026-10-14',
      }),
    );

    expect(result.success, isTrue, reason: result.message);
    expect(result.message, contains('月底 Google 計畫'));
    expect(result.message, contains('Google 日曆'));
    expect(appCalendarReads, 0);
    expect(gateway.eventCalls, 1);
  });

  test('personal calendar query never reads Google Calendar', () async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = <String, dynamic>{r'$id': 'voice-owner'};
    AppSession.instance.mode = SessionMode.online;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
    final gateway = FakeGoogleCalendarGateway(
      status: const GoogleCalendarConnectionStatus(
        state: GoogleCalendarConnectionState.connected,
        connected: true,
      ),
    );
    GoogleCalendarConnectionController.instanceForTesting =
        GoogleCalendarConnectionController(gateway: gateway);
    final client = MockClient((request) async {
      if (request.url.path == '/api/calendar/settings') {
        return http.Response('{"mediator_calendar_access":true}', 200);
      }
      return http.Response(
        jsonEncode(<String, dynamic>{
          'events': <Map<String, dynamic>>[
            <String, dynamic>{
              'event_id': 'personal-only',
              'source_type': 'personal',
              'status': 'confirmed',
              'title': 'App 個人計畫',
              'start_at': '2026-09-16T10:00:00+08:00',
              'end_at': '2026-09-16T11:00:00+08:00',
              'timezone': 'Asia/Taipei',
              'location': '',
              'notes': '',
              'revision': 1,
            },
            <String, dynamic>{
              'event_id': 'shared-date',
              'source_type': 'date',
              'status': 'confirmed',
              'title': '不應混入的共同約會',
              'start_at': '2026-09-17T10:00:00+08:00',
              'end_at': '2026-09-17T11:00:00+08:00',
              'timezone': 'Asia/Taipei',
              'location': '',
              'notes': '',
              'revision': 1,
            },
          ],
        }),
        200,
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _FailingAuth(),
      ayueV3: AyueV3ApiService(client: client),
      preferences: preferences,
      now: () => DateTime(2026, 9, 15, 9),
    );

    final result = await executor.execute(
      _action('calendar.query', <String, dynamic>{
        'source': 'personal',
        'range': 'week',
      }),
    );

    expect(result.success, isTrue, reason: result.message);
    expect(result.message, contains('App 個人計畫'));
    expect(result.message, isNot(contains('不應混入的共同約會')));
    expect(gateway.statusCalls, 0);
    expect(gateway.eventCalls, 0);
  });

  test(
    'long calendar range keeps month-end Google events in its summary',
    () async {
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = <String, dynamic>{r'$id': 'voice-owner'};
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      final events = List<AyueCalendarEvent>.generate(20, (index) {
        final date = DateTime(2026, 9, 16).add(Duration(days: index));
        final dateText =
            '${date.year.toString().padLeft(4, '0')}-'
            '${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}';
        return AyueCalendarEvent.fromJson(<String, dynamic>{
          'event_id': 'google-$index',
          'source_type': 'google',
          'status': 'confirmed',
          'title': dateText == '2026-09-30' ? '月底重要計畫' : '一般行程 $index',
          'start_at': '${dateText}T10:00:00+08:00',
          'end_at': '${dateText}T11:00:00+08:00',
          'timezone': 'Asia/Taipei',
          'location': '',
          'notes': '',
          'revision': 0,
        });
      });
      final gateway = FakeGoogleCalendarGateway(
        status: const GoogleCalendarConnectionStatus(
          state: GoogleCalendarConnectionState.connected,
          connected: true,
        ),
        events: events,
      );
      GoogleCalendarConnectionController.instanceForTesting =
          GoogleCalendarConnectionController(gateway: gateway);
      final preferences = AppVoicePreferences();
      await preferences.load();
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _FailingAuth(),
        ayueV3: AyueV3ApiService(
          client: MockClient((_) async => http.Response('unexpected', 500)),
        ),
        preferences: preferences,
        now: () => DateTime(2026, 9, 15, 9),
      );

      final result = await executor.execute(
        _action('calendar.query', <String, dynamic>{
          'source': 'google',
          'start_date': '2026-09-15',
          'end_date': '2026-10-14',
        }),
      );

      expect(result.success, isTrue, reason: result.message);
      expect(result.data['count'], 20);
      expect((result.data['events'] as List<dynamic>), hasLength(20));
      expect(result.message, contains('月底重要計畫'));
      expect(
        (result.data['events'] as List<dynamic>).any(
          (event) => (event as Map<String, dynamic>)['title'] == '月底重要計畫',
        ),
        isTrue,
      );
    },
  );

  test('calendar query respects the shared Ayue calendar permission', () async {
    final previousUser = AppSession.instance.user;
    AppSession.instance.user = <String, dynamic>{r'$id': 'voice-owner'};
    addTearDown(() => AppSession.instance.user = previousUser);
    var eventReads = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/api/calendar/settings') {
        return http.Response('{"mediator_calendar_access":false}', 200);
      }
      eventReads++;
      return http.Response('{"events":[]}', 200);
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _FailingAuth(),
      ayueV3: AyueV3ApiService(client: client),
      preferences: preferences,
    );

    final result = await executor.execute(
      _action('calendar.query', <String, dynamic>{'range': 'today'}),
    );

    expect(result.success, isFalse);
    expect(result.errorCode, 'permission_denied');
    expect(result.message, contains('行事曆設定'));
    expect(eventReads, 0);
  });

  test('calendar query supports an explicit past or future interval', () async {
    final previousUser = AppSession.instance.user;
    AppSession.instance.user = <String, dynamic>{r'$id': 'voice-owner'};
    addTearDown(() => AppSession.instance.user = previousUser);
    Uri? requestedUri;
    final client = MockClient((request) async {
      if (request.url.path == '/api/calendar/settings') {
        return http.Response('{"mediator_calendar_access":true}', 200);
      }
      requestedUri = request.url;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'events': <Map<String, dynamic>>[
            <String, dynamic>{
              'event_id': 'event-past-start',
              'source_type': 'personal',
              'status': 'confirmed',
              'title': '旅程開始',
              'start_at': '2021-01-03T09:00:00+08:00',
              'end_at': '2021-01-03T10:00:00+08:00',
              'timezone': 'Asia/Taipei',
              'location': '',
              'notes': '',
              'revision': 1,
            },
            <String, dynamic>{
              'event_id': 'event-past-end',
              'source_type': 'personal',
              'status': 'confirmed',
              'title': '旅程結束',
              'start_at': '2021-04-27T20:00:00+08:00',
              'end_at': '2021-04-27T21:00:00+08:00',
              'timezone': 'Asia/Taipei',
              'location': '',
              'notes': '',
              'revision': 1,
            },
            <String, dynamic>{
              'event_id': 'event-outside',
              'source_type': 'personal',
              'status': 'confirmed',
              'title': '不應出現',
              'start_at': '2021-04-28T09:00:00+08:00',
              'end_at': '2021-04-28T10:00:00+08:00',
              'timezone': 'Asia/Taipei',
              'location': '',
              'notes': '',
              'revision': 1,
            },
          ],
        }),
        200,
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _FailingAuth(),
      ayueV3: AyueV3ApiService(client: client),
      preferences: preferences,
      now: () => DateTime(2026, 9, 11, 9),
    );

    final result = await executor.execute(
      _action('calendar.query', <String, dynamic>{
        'start_date': '2021-01-03',
        'end_date': '2021-04-27',
      }),
    );

    expect(result.success, isTrue, reason: result.message);
    expect(requestedUri?.path, '/api/calendar/events');
    expect(requestedUri?.queryParameters['from'], '2021-01-03');
    expect(requestedUri?.queryParameters['to'], '2021-04-27');
    expect(result.message, contains('2021-01-03 至 2021-04-27'));
    expect(result.message, contains('旅程開始'));
    expect(result.message, contains('旅程結束'));
    expect(result.message, isNot(contains('不應出現')));
  });

  test('personal calendar mutation refuses a shared date event', () async {
    final previousUser = AppSession.instance.user;
    AppSession.instance.user = <String, dynamic>{r'$id': 'voice-owner'};
    addTearDown(() => AppSession.instance.user = previousUser);
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(
        jsonEncode(<String, dynamic>{
          'events': <Map<String, dynamic>>[
            <String, dynamic>{
              'event_id': 'shared-date-1',
              'source_type': 'date',
              'status': 'confirmed',
              'title': '和小美晚餐',
              'start_at': '2026-09-20T18:00:00+08:00',
              'end_at': '2026-09-20T20:00:00+08:00',
              'timezone': 'Asia/Taipei',
              'location': '餐廳',
              'notes': '',
              'revision': 3,
            },
          ],
        }),
        200,
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setPermission('calendar_write', true);
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _FailingAuth(),
      ayueV3: AyueV3ApiService(client: client),
      preferences: preferences,
      now: () => DateTime(2026, 9, 15, 9),
    );

    final result = await executor.execute(
      _action('calendar.update', <String, dynamic>{
        'target': '和小美晚餐',
        'start_time': '19:00',
      }),
    );

    expect(result.success, isFalse);
    expect(result.errorCode, 'unsupported');
    expect(result.message, contains('共同約會'));
    expect(requests, hasLength(1));
    expect(requests.single.method, 'GET');
  });

  test(
    'calendar create update and cancel call direct canonical APIs',
    () async {
      final requests = <http.Request>[];
      Map<String, dynamic> event({int revision = 1}) => <String, dynamic>{
        'event_id': 'event-direct-1',
        'source_type': 'personal',
        'status': 'confirmed',
        'title': '籃球練習',
        'start_at': '2026-09-12T10:00:00+08:00',
        'end_at': '2026-09-12T11:00:00+08:00',
        'timezone': 'Asia/Taipei',
        'location': '體育館',
        'notes': '',
        'revision': revision,
      };
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'events': <dynamic>[event()],
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        final responseEvent = event(revision: requests.length);
        return http.Response(
          jsonEncode(<String, dynamic>{'event': responseEvent}),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('calendar_write', true);
      await preferences.setPermission('public_ayue', false);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
        now: () => DateTime(2026, 9, 11, 9),
      );

      final created = await executor.execute(
        _action('calendar.create', <String, dynamic>{
          'title': '籃球練習',
          'date': '2026-09-12',
          'start_time': '10:00',
          'end_time': '11:00',
          'location': '體育館',
        }),
      );
      final updated = await executor.execute(
        _action('calendar.update', <String, dynamic>{
          'target': '籃球練習',
          'start_time': '11:00',
        }),
      );
      final cancelled = await executor.execute(
        _action('calendar.cancel', <String, dynamic>{'target': '籃球練習'}),
      );

      expect(created.success, isTrue, reason: created.message);
      expect(updated.success, isTrue, reason: updated.message);
      expect(cancelled.success, isTrue, reason: cancelled.message);
      expect(
        requests.map((request) => '${request.method} ${request.url.path}'),
        <String>[
          'POST /api/calendar/events',
          'GET /api/calendar/events',
          'PATCH /api/calendar/events/event-direct-1',
          'GET /api/calendar/events',
          'POST /api/calendar/events/event-direct-1/cancel',
        ],
      );
      final updateBody = jsonDecode(requests[2].body) as Map<String, dynamic>;
      expect(updateBody['expected_revision'], 1);
      expect(updateBody['start_time'], '11:00');
      expect(updateBody['end_time'], '12:00');
    },
  );

  test(
    'calendar cancellation uses an explicit date to disambiguate titles',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'events': [
                {
                  'event_id': 'dinner-20',
                  'source_type': 'personal',
                  'status': 'confirmed',
                  'title': '晚餐',
                  'start_at': '2026-09-20T18:00:00+08:00',
                  'end_at': '2026-09-20T19:00:00+08:00',
                  'timezone': 'Asia/Taipei',
                  'location': '',
                  'notes': '',
                  'revision': 1,
                },
                {
                  'event_id': 'dinner-30',
                  'source_type': 'personal',
                  'status': 'confirmed',
                  'title': '晚餐',
                  'start_at': '2026-09-30T18:00:00+08:00',
                  'end_at': '2026-09-30T19:00:00+08:00',
                  'timezone': 'Asia/Taipei',
                  'location': '',
                  'notes': '',
                  'revision': 2,
                },
              ],
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        return http.Response(
          jsonEncode(<String, dynamic>{
            'event': {
              'event_id': 'dinner-30',
              'source_type': 'personal',
              'status': 'cancelled',
              'title': '晚餐',
              'start_at': '2026-09-30T18:00:00+08:00',
              'end_at': '2026-09-30T19:00:00+08:00',
              'timezone': 'Asia/Taipei',
              'location': '',
              'notes': '',
              'revision': 3,
            },
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('calendar_write', true);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
        now: () => DateTime(2026, 9, 15, 9),
      );

      final result = await executor.execute(
        _action('calendar.cancel', <String, dynamic>{
          'target': '晚餐',
          'date': '2026-09-30',
        }),
      );

      expect(result.success, isTrue, reason: result.message);
      expect(requests.last.url.path, '/api/calendar/events/dinner-30/cancel');
    },
  );

  test('Google calendar write targets fail with a read-only reason', () async {
    var apiCalls = 0;
    final client = MockClient((request) async {
      apiCalls++;
      throw StateError('Google calendar writes must not call the personal API');
    });
    final preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setPermission('calendar_write', true);
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _ExecutorAuth(),
      ayueV3: AyueV3ApiService(client: client),
      preferences: preferences,
    );

    final update = await executor.execute(
      _action('calendar.update', {
        'target': 'Google 日曆的團隊會議',
        'start_time': '15:00',
      }),
    );
    final cancel = await executor.execute(
      _action('calendar.cancel', {'target': 'Google Calendar 的團隊會議'}),
    );

    expect(update.success, isFalse);
    expect(cancel.success, isFalse);
    expect(update.errorCode, 'unsupported');
    expect(cancel.errorCode, 'unsupported');
    expect(update.message, contains('只能查詢'));
    expect(cancel.message, contains('請到 Google 日曆'));
    expect(apiCalls, 0);
  });

  test(
    'missing writable event explains the Google calendar boundary',
    () async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode(<String, dynamic>{'events': <dynamic>[]}),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        ),
      );
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('calendar_write', true);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );

      final result = await executor.execute(
        _action('calendar.update', {'target': '團隊會議', 'start_time': '15:00'}),
      );

      expect(result.success, isFalse);
      expect(result.errorCode, 'not_found');
      expect(result.message, contains('App 個人行程'));
      expect(result.message, contains('Google 日曆目前只能查詢'));
    },
  );

  test(
    'spoken calendar confirmation returns to the existing agent room',
    () async {
      final sent = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        expect(request.url.path, '/api/direct_chat/stream');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sent.add(body);
        if (sent.length == 1) {
          return _finalAyueReply(
            '要新增籃球行程嗎？',
            choicePrompt: <String, dynamic>{
              'id': 'calendar-choice-1',
              'state': 'pending',
              'expires_at': 0,
              'confirm_label': '確認新增',
              'cancel_label': '取消',
            },
          );
        }
        return _finalAyueReply(
          '籃球行程已新增。',
          calendarStateChanged: true,
          choiceResolution: <String, dynamic>{
            'id': 'calendar-choice-1',
            'state': 'confirmed',
            'selected': 'confirm',
            'expires_at': 0,
          },
        );
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('calendar_write', true);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );

      final preview = await executor.execute(
        _action('ayue.public_query', <String, dynamic>{
          'domain': 'calendar',
          'question': '新增明天上午十點的籃球行程',
        }),
      );
      final result = await executor.execute(
        _action('ayue.public_query', <String, dynamic>{
          'domain': 'calendar',
          'question': '確認',
        }),
      );

      expect(preview.success, isTrue, reason: preview.message);
      expect(result.success, isTrue, reason: result.message);
      expect(result.message, contains('已新增'));
      expect(sent, hasLength(2));
      expect(sent.first['message'], contains('新增'));
      expect(sent.last['message'], '');
      expect(sent.last['choice_id'], 'calendar-choice-1');
      expect(sent.last['choice_action'], 'confirm');
    },
  );

  test(
    'calendar confirmation is not reported as success without canonical state change',
    () async {
      var callCount = 0;
      final client = MockClient((request) async {
        callCount++;
        if (callCount == 1) {
          return _finalAyueReply(
            '要新增籃球行程嗎？',
            choicePrompt: <String, dynamic>{
              'id': 'calendar-choice-failed',
              'state': 'pending',
              'expires_at': 0,
              'confirm_label': '確認新增',
              'cancel_label': '取消',
            },
          );
        }
        return _finalAyueReply(
          '行程已新增。',
          choiceResolution: <String, dynamic>{
            'id': 'calendar-choice-failed',
            'state': 'confirmed',
            'selected': 'confirm',
            'expires_at': 0,
          },
        );
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('calendar_write', true);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );

      await executor.execute(
        _action('ayue.public_query', <String, dynamic>{
          'domain': 'calendar',
          'question': '新增明天上午十點的籃球行程',
        }),
      );
      final result = await executor.execute(
        _action('ayue.public_query', <String, dynamic>{
          'domain': 'calendar',
          'question': '確認',
        }),
      );

      expect(result.success, isFalse);
      expect(result.message, contains('尚未真的變更'));
    },
  );

  test(
    'place query without any location explains the profile recovery path',
    () async {
      var streamCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/api/init') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'user_location': <String, dynamic>{
                'city': '',
                'district': '',
                'display_name': '',
              },
            }),
            200,
          );
        }
        streamCalls++;
        return _finalAyueReply('不應該呼叫。');
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );

      final result = await executor.execute(
        _action('ayue.public_query', <String, dynamic>{
          'domain': 'places',
          'question': '幫我找附近的咖啡廳',
        }),
      );

      expect(result.success, isFalse);
      expect(result.message, contains('編輯個人資料'));
      expect(result.message, contains('台中市西區'));
      expect(streamCalls, 0);
    },
  );

  test(
    'place query uses saved profile location when device location is off',
    () async {
      final paths = <String>[];
      Map<String, dynamic>? streamBody;
      final client = MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/api/init') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'user_location': <String, dynamic>{
                'city': '高雄市',
                'district': '鼓山區',
                'display_name': '高雄市鼓山區',
              },
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        if (request.url.path == '/api/ai_rooms') {
          return http.Response(
            '{"room":{"room_id":"voice-places-room"}}',
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        expect(request.url.path, '/api/direct_chat/stream');
        streamBody = jsonDecode(request.body) as Map<String, dynamic>;
        return _finalAyueReply('我會以你儲存的高雄市鼓山區查詢。');
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('public_ayue', true);
      await preferences.setPermission('places', true);
      await preferences.setPermission('location_precise', false);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: AyueV3ApiService(client: client),
        preferences: preferences,
      );

      final result = await executor.execute(
        _action('ayue.public_query', <String, dynamic>{
          'domain': 'places',
          'question': '附近有什麼好玩的？',
        }),
      );

      expect(result.success, isTrue, reason: result.message);
      expect(result.message, contains('高雄市鼓山區'));
      expect(
        paths,
        containsAllInOrder(<String>[
          '/api/init',
          '/api/ai_rooms',
          '/api/direct_chat/stream',
        ]),
      );
      expect(streamBody?['device_location'], isNull);
      expect(streamBody?['ai_room_id'], 'voice-places-room');
    },
  );

  test(
    'personal routine actions save run and delete an allowlisted template',
    () async {
      final previousUser = AppSession.instance.user,
          previousMode = AppSession.instance.mode;
      AppSession.instance.user = {r'$id': 'voice-owner'};
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('memory_read', true);
      final ayue = AyueV3ApiService(
        agentJwtProvider: () async => 'fixture-owner-jwt',
        client: MockClient((request) async {
          expect(request.url.path, '/api/profile/preferences/bootstrap/source');
          return http.Response(
            jsonEncode(
              preferenceSourceFixture([
                <String, dynamic>{
                  'key': 'coffee',
                  'label': '安靜咖啡店',
                  'stance': 'like',
                  'category': 'preference',
                },
              ]),
            ),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }),
      );
      addTearDown(ayue.dispose);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _ExecutorAuth(),
        ayueV3: ayue,
        preferences: preferences,
      );

      final saved = await executor.execute(
        _action('routine.save', <String, dynamic>{
          'name': '咖啡偏好',
          'template_id': 'search_memory',
          'arguments': <String, dynamic>{'query': '咖啡'},
        }),
      );
      final run = await executor.execute(
        _action('routine.run', <String, dynamic>{'name': '咖啡偏好'}),
      );
      final deleted = await executor.execute(
        _action('routine.delete', <String, dynamic>{'name': '咖啡偏好'}),
      );

      expect(saved.success, isTrue, reason: saved.message);
      expect(run.success, isTrue, reason: run.message);
      expect(run.message, contains('安靜咖啡店'));
      expect(deleted.success, isTrue, reason: deleted.message);
      expect(preferences.routineSummaries, isEmpty);
    },
  );
}
