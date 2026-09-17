import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/match_chat_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/cache_bridge_fixture.dart';
import 'support/memory_cache_store.dart';

class _DeliveryAuth implements AuthService {
  @override
  Future<models.User?> getCurrentUser() async =>
      models.User.fromMap(<String, dynamic>{
        r'$id': 'owner',
        'name': 'Owner',
        'status': true,
        'emailVerification': false,
        'phoneVerification': false,
        'mfa': false,
        'prefs': <String, dynamic>{},
        'targets': <dynamic>[],
      });

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth call: ${invocation.memberName}');
}

enum _DeliveryMode { structuredOnly, recoverFromHistory }

class _DeliveryClient extends http.BaseClient {
  _DeliveryClient(this.mode);

  final _DeliveryMode mode;
  bool streamStarted = false;
  int historyReads = 0;

  http.StreamedResponse _json(Object body) => http.StreamedResponse(
    Stream<List<int>>.value(utf8.encode(jsonEncode(body))),
    200,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method == 'POST' &&
        request.url.path == '/api/direct_chat/stream') {
      streamStarted = true;
      final events = mode == _DeliveryMode.structuredOnly
          ? <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'final',
                'response': <String, dynamic>{
                  'reply': '',
                  'messages': <String>[],
                  'place_cards': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'name': '旗津海岸公園',
                      'address_summary': '高雄市旗津區',
                    },
                  ],
                },
              },
            ]
          : <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'run_started',
                'agent_run_id': 'recovery-run',
              },
              <String, dynamic>{
                'type': 'tool_started',
                'agent_run_id': 'recovery-run',
                'text': '我正在查詢資料…',
              },
              <String, dynamic>{
                'type': 'error',
                'agent_run_id': 'recovery-run',
                'reply': '連線中斷',
              },
            ];
      final payload = events.map((event) => '${jsonEncode(event)}\n').join();
      return http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode(payload)),
        200,
        headers: const <String, String>{'content-type': 'application/x-ndjson'},
      );
    }
    if (request.url.path == '/api/messages/ai_assistant') {
      historyReads++;
      final recovered =
          mode == _DeliveryMode.recoverFromHistory && streamStarted;
      return _json(<String, dynamic>{
        'messages': <Map<String, dynamic>>[
          <String, dynamic>{
            'message_id': 'old-answer',
            'sender_id': 'ai_assistant',
            'content': '舊回覆',
            'timestamp': 1,
          },
          if (recovered) ...<Map<String, dynamic>>[
            <String, dynamic>{
              'message_id': 'saved-owner-question',
              'sender_id': 'owner',
              'content': '幫我查最新資料',
              'timestamp': 2,
            },
            <String, dynamic>{
              'message_id': 'saved-agent-answer',
              'sender_id': 'ai_assistant',
              'content': '這是後端已經完成的查詢結果。',
              'timestamp': 3,
            },
          ],
        ],
        'has_more': false,
        'ai_room': <String, dynamic>{'room_id': 'test-room', 'title': '測試對話'},
      });
    }
    if (request.url.path == '/api/ai_rooms') {
      return _json(<String, dynamic>{
        'rooms': <Map<String, dynamic>>[
          <String, dynamic>{'room_id': 'test-room', 'title': '測試對話'},
        ],
      });
    }
    if (request.url.path == '/api/match/status') {
      return _json(<String, dynamic>{
        'search': <String, dynamic>{'status': 'idle'},
        'has_new': false,
      });
    }
    return _json(<String, dynamic>{'contacts': <dynamic>[], 'has_new': false});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  prepareCacheBridgeFixture();

  Future<void> runCase(
    WidgetTester tester, {
    required _DeliveryMode mode,
    required String expectedReply,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final previousCache = AppCache.instanceForTesting;
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.epoch++;
    AppSession.instance.user = <String, dynamic>{
      r'$id': 'owner',
      'name': 'Owner',
      'status': true,
      'emailVerification': false,
      'phoneVerification': false,
      'mfa': false,
      'prefs': <String, dynamic>{},
      'targets': <dynamic>[],
    };
    AppSession.instance.mode = SessionMode.online;
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppCache.instance.allow('owner');
    final client = _DeliveryClient(mode);
    String? reply;
    String? error;
    AyueV3FinalResponse? response;
    addTearDown(() {
      AppCache.instanceForTesting = previousCache;
      AppSession.instance.epoch++;
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
      PushNotificationService.instance.didChangeAppLifecycleState(
        AppLifecycleState.paused,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.getThemeData(ThemeType.light),
        home: MatchChatPage(
          aiRoomId: 'test-room',
          requireExactRoom: true,
          authService: _DeliveryAuth(),
          ayueV3Service: AyueV3ApiService(
            client: client,
            agentJwtProvider: () async => 'test-owner-jwt',
          ),
          matchmakingService: MatchmakingApiService(client: client),
          initialVoiceMessage: '幫我查最新資料',
          onInitialVoiceReply: (value) => reply = value,
          onInitialVoiceError: (value) => error = value,
          onInitialVoiceResponse: (value) => response = value,
        ),
      ),
    );
    for (
      var frame = 0;
      frame < 160 && reply == null && error == null;
      frame++
    ) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(error, isNull);
    expect(reply, expectedReply);
    expect(response, isNotNull);
    expect(find.textContaining(expectedReply), findsWidgets);
    if (mode == _DeliveryMode.structuredOnly) {
      expect(find.text('旗津海岸公園'), findsOneWidget);
    } else {
      expect(client.historyReads, greaterThanOrEqualTo(2));
    }

    await tester.pumpWidget(const SizedBox.shrink());
    PushNotificationService.instance.didChangeAppLifecycleState(
      AppLifecycleState.paused,
    );
    await tester.pump(const Duration(seconds: 4));
  }

  testWidgets('structured query results always render a textual reply', (
    tester,
  ) async {
    await runCase(
      tester,
      mode: _DeliveryMode.structuredOnly,
      expectedReply: '我找到 1 個符合的地點，已經整理在下方。',
    );
  });

  testWidgets('a dropped stream recovers the saved agent answer from history', (
    tester,
  ) async {
    await runCase(
      tester,
      mode: _DeliveryMode.recoverFromHistory,
      expectedReply: '這是後端已經完成的查詢結果。',
    );
  });
}
