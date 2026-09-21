import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/chat_room_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/app_voice/app_voice_action_executor.dart';
import 'package:dating_app/services/app_voice/app_voice_interaction.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/voice_operational_status.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/cache_bridge_fixture.dart';
import 'support/memory_cache_store.dart';

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: const <String, String>{
    'content-type': 'application/json; charset=utf-8',
  },
);

class _VoiceSendStatus extends VoiceStatusApi {
  @override
  Future<Map<String, dynamic>> chat(
    String contactId, {
    String attemptId = '',
  }) async => {
    'success': true,
    'data': {
      'cooldown': {
        'state': 'clear',
        'server_time': DateTime.now().toUtc().toIso8601String(),
        'until': null,
      },
    },
  };
}

class _VoiceSendAuth implements AuthService {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  prepareCacheBridgeFixture();

  testWidgets('voice types, clicks send, and leaves the composer empty', (
    tester,
  ) async {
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
    final interaction = AppVoiceInteractionController.instance;
    await AppVoicePreferences.instance.load();
    await AppVoicePreferences.instance.setInteractionMode(
      AppVoiceInteractionMode.animated,
    );
    interaction.updateEnvironment(const Size(390, 844), reduceMotion: false);
    addTearDown(() {
      interaction.cancelVisuals();
      interaction.clearEnvironment();
      AppCache.instanceForTesting = previousCache;
      AppSession.instance.epoch++;
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
      PushNotificationService.instance.didChangeAppLifecycleState(
        AppLifecycleState.paused,
      );
    });

    final sentBodies = <Map<String, dynamic>>[];
    final pageChat = ChatService(
      statusApi: _VoiceSendStatus(),
      client: MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path == '/api/direct_chat') {
          sentBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return _json(<String, dynamic>{
            'risk_assessment': <String, dynamic>{
              'level': 'safe',
              'delivery': 'delivered',
            },
          });
        }
        if (request.url.path.startsWith('/api/messages/')) {
          return _json(<String, dynamic>{
            'messages': <dynamic>[],
            'has_more': false,
            'date_coordination': null,
          });
        }
        return _json(<String, dynamic>{});
      }),
    );
    final contacts = MatchmakingApiService(
      client: MockClient(
        (_) async => _json(<String, dynamic>{
          'contacts': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'friend',
              'name': '小美',
              'role': 'user',
              'is_locked': false,
              'mediator_unread_count': 0,
            },
          ],
        }),
      ),
    );
    final forbiddenDirectChat = ChatService(
      client: MockClient((request) async {
        throw StateError('executor must use the visible send button');
      }),
    );
    addTearDown(() {
      pageChat.dispose();
      contacts.dispose();
      forbiddenDirectChat.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: ChatRoomPage(
          currentUserId: 'owner',
          otherUserId: 'friend',
          otherUserName: '小美',
          chatService: pageChat,
          matchmakingService: contacts,
          now: tester.binding.clock.now,
        ),
      ),
    );
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    final pageContext = AppVoiceScopeRegistry.instance.context;
    final targetRef = (pageContext.screen['items'] as List).first['ref']
        .toString();
    final preferences = AppVoicePreferences();
    await preferences.load();
    for (final permission in <String>[
      'screen_read',
      'chat_list',
      'chat_send',
    ]) {
      await preferences.setPermission(permission, true);
    }
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _VoiceSendAuth(),
      chat: forbiddenDirectChat,
      preferences: preferences,
      interaction: interaction,
    );
    final pending = executor.execute(
      AppVoiceAction(
        actionId: 'voice-visible-send',
        intent: 'chat.request_send',
        scope: pageContext.scope,
        baseRevision: pageContext.revision,
        confirmed: true,
        arguments: <String, dynamic>{
          'target_ref': targetRef,
          'contact_name': '小美',
          'message': '明天一起吃飯嗎？',
        },
      ),
    );
    var completed = false;
    pending.whenComplete(() => completed = true);
    for (var frame = 0; frame < 120 && !completed; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(completed, isTrue);
    final result = await pending;

    expect(result.success, isTrue, reason: result.message);
    expect(sentBodies, hasLength(1));
    expect(sentBodies.single['message'], '明天一起吃飯嗎？');
    expect(find.text('明天一起吃飯嗎？'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      isEmpty,
    );
    expect(interaction.pulse, greaterThanOrEqualTo(2));

    await tester.pumpWidget(const SizedBox.shrink());
    PushNotificationService.instance.didChangeAppLifecycleState(
      AppLifecycleState.paused,
    );
    await tester.pump(const Duration(seconds: 4));
  });
}
