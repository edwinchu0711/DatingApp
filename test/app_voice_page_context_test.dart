import 'package:dating_app/services/notification_api_service.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'package:dating_app/pages/ayue_calendar_page.dart';
import 'package:dating_app/pages/chat_room_page.dart';
import 'package:dating_app/pages/match_hub_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/google_calendar_connection_controller.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/memory_cache_store.dart';
import 'support/fake_google_calendar_gateway.dart';

http.Response jsonResponse(Object value) => http.Response(
  jsonEncode(value),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> card(String id) => {
  'match_id': id,
  'canonical_status': 'draft',
  'status': 'draft',
  'stage': 'waiting_user',
  'proposal_revision': 1,
  'proposal_namespace': 'relationship_match',
  'counterparty_nickname': '小安',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temporary;
  setUpAll(() async {
    temporary = await Directory.systemTemp.createTemp('voice-page-context-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => temporary.path,
        );
  });
  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await temporary.delete(recursive: true);
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppSession.instance.user = {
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
    GoogleCalendarConnectionController.instanceForTesting =
        GoogleCalendarConnectionController(
          gateway: FakeGoogleCalendarGateway(),
        );
  });
  tearDown(() {
    AppCache.instanceForTesting = null;
    AppSession.instance.user = null;
    GoogleCalendarConnectionController.instanceForTesting = null;
  });

  testWidgets('actual calendar publishes loaded order and touch selection', (
    tester,
  ) async {
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppCache.instance.allow('owner');
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: AyueCalendarPage(
              userId: 'owner',
              api: AyueV3ApiService(client: http.Client()),
            ),
          ),
        );
        for (var frame = 0; frame < 10; frame++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        final scope =
            AppVoiceScopeRegistry.instance.current as AppVoiceTargetScope;
        final items = scope.voiceContext.screen['items'] as List;
        expect(items.map((e) => e['label']), ['午餐', '晚餐']);
        expect(scope.resolveTarget(items[1]['ref'])!.localId, 'event-2');
        await tester.tap(find.text('晚餐'));
        for (var frame = 0; frame < 10; frame++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(scope.voiceContext.screen['selected_ref'], items[1]['ref']);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient(
        (request) async => jsonResponse(
          request.url.path == '/api/calendar/events'
              ? {
                  'events': [
                    for (final (index, title) in ['午餐', '晚餐'].indexed)
                      {
                        'event_id': 'event-${index + 1}',
                        'title': title,
                        'source_type': 'personal',
                        'status': 'confirmed',
                        'revision': 1,
                        'start_at': '2026-09-13T12:00:00+08:00',
                        'end_at': '2026-09-13T13:00:00+08:00',
                      },
                  ],
                }
              : {'enabled': true},
        ),
      ),
    );
  });

  testWidgets(
    'actual hub excludes collapsed cards and invalidates old list refs',
    (tester) async {
      AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
      AppCache.instance.allow('owner');
      final api = AyueV3ApiService(
        client: MockClient(
          (request) async => jsonResponse(
            request.url.path == '/api/match/status'
                ? {
                    'hub_room_id': matchHubRoomId('owner'),
                    'hub_cards': [card('match-a'), card('match-b')],
                  }
                : {'messages': []},
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MatchHubPage(userId: 'owner', api: api),
        ),
      );
      await tester.pumpAndSettle();
      final scope =
          AppVoiceScopeRegistry.instance.current as AppVoiceTargetScope;
      final old = scope.voiceContext.screen['items'] as List;
      expect(old, hasLength(1));
      await tester.tap(find.text('其他邀請（1）'));
      await tester.pumpAndSettle();
      final items = scope.voiceContext.screen['items'] as List;
      expect(items, hasLength(2));
      expect(scope.resolveTarget(old[0]['ref']), isNull);
      expect(scope.resolveTarget(items[1]['ref'])!.localId, 'match-b');
      expect(
        scope.resolveTarget(items[1]['ref'])!.namespace,
        'relationship_match',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'actual human chat selects its contact without exporting messages',
    (tester) async {
      AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
      AppCache.instance.allow('owner');
      await http.runWithClient(() async {
        await PushNotificationService.instance.loadPreferences();
        final chat = ChatService(
          client: MockClient(
            (_) async => jsonResponse({
              'messages': [
                {
                  'message_id': 'message-private',
                  'sender_id': 'friend',
                  'timestamp': 1,
                  'content': '不應進入畫面上下文的聊天內容',
                },
              ],
              'has_more': false,
            }),
          ),
        );
        final contacts = MatchmakingApiService(
          client: MockClient(
            (_) async => jsonResponse({
              'contacts': [
                {'id': 'friend', 'name': '小安', 'mediator_unread_count': 0},
              ],
            }),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: ChatRoomPage(
              currentUserId: 'owner',
              otherUserId: 'friend',
              otherUserName: '小安',
              chatService: chat,
              matchmakingService: contacts,
            ),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        final scope =
            AppVoiceScopeRegistry.instance.current as AppVoiceTargetScope;
        final context = scope.voiceContext;
        expect(context.scope, 'chat');
        final ref = context.screen['selected_ref'] as String;
        expect(scope.resolveTarget(ref)!.localId, 'friend');
        final wire = jsonEncode(
          context
              .withRuntime(
                permissions: {'screen_read': true, 'chat_list': true},
                featureStatus: {},
                voiceConfig: {},
              )
              .toJson(),
        );
        expect(wire, contains('小安'));
        expect(wire, isNot(contains('不應進入')));
        expect(wire, isNot(contains('friend')));
        await tester.pumpWidget(const SizedBox.shrink());
        await PushNotificationService.instance.clearActiveChat(
          surface: NotificationSurface.pair,
          conversationId: chat.getRoomId('owner', 'friend'),
        );
        PushNotificationService.instance.didChangeAppLifecycleState(
          AppLifecycleState.paused,
        );
        await tester.pump();
      }, () => MockClient((_) async => jsonResponse({})));
    },
  );

  test('screen content is allowlisted and independently redacted', () {
    const content = <String, dynamic>{
      'kind': 'chat_messages',
      'content_permission': 'chat_content',
      'title': '小安',
      'item_count': 1,
      'items': [
        {
          'role': 'contact',
          'text': '這段內容可以給阿月讀取',
          'message_id': 'secret-id',
          'prompt': 'secret-prompt',
        },
      ],
    };
    final redacted = AppVoicePageContext(
      permissions: const <String, bool>{
        'screen_read': true,
        'chat_content': false,
      },
      screen: const <String, dynamic>{'content': content},
    ).toJson();
    expect(redacted['screen']['content'], <String, dynamic>{
      'kind': 'chat_messages',
      'content_permission': 'chat_content',
      'redacted': true,
      'item_count': 1,
    });
    expect(jsonEncode(redacted), isNot(contains('secret')));

    final allowed = AppVoicePageContext(
      permissions: const <String, bool>{
        'screen_read': true,
        'chat_content': true,
      },
      screen: const <String, dynamic>{'content': content},
    ).toJson();
    expect(allowed['screen']['content']['items'], <Map<String, dynamic>>[
      {'role': 'contact', 'text': '這段內容可以給阿月讀取'},
    ]);
  });
}
