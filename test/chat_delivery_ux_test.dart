import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dating_app/pages/chat_room_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/chat_draft_repository.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:dating_app/services/voice_operational_status.dart';
import 'package:dating_app/widgets/chat_composer_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/cache_bridge_fixture.dart';
import 'support/memory_cache_store.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class _Status extends VoiceStatusApi {
  String delivery = 'unknown';
  final List<String> attempts = [];
  @override
  Future<Map<String, dynamic>> chat(
    String contactId, {
    String attemptId = '',
  }) async {
    attempts.add(attemptId);
    return {
      'data': {
        'delivery': {'state': delivery},
      },
    };
  }
}

Future<void> _frames(WidgetTester tester, [int count = 12]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

Future<void> _mount(
  WidgetTester tester, {
  Future<http.Response> Function(http.Request)? send,
  http.Response Function()? history,
  VoiceStatusApi? status,
}) async {
  if (AppCache.instanceForTesting == null) {
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppCache.instance.allow('owner');
  }
  http.runWithClient(
    () => PushNotificationService.instance,
    () => MockClient((_) async => _json({})),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: ChatRoomPage(
        currentUserId: 'owner',
        otherUserId: 'other',
        otherUserName: 'Other',
        statusApi: status,
        chatService: ChatService(
          client: MockClient((request) async {
            if (request.url.path == '/api/direct_chat') return send!(request);
            if (request.url.path.startsWith('/api/messages/')) {
              return history?.call() ??
                  _json({'messages': [], 'has_more': false});
            }
            return _json({'remaining_cooldown': 0});
          }),
        ),
        matchmakingService: MatchmakingApiService(
          client: MockClient((_) async => _json({'contacts': []})),
        ),
      ),
    ),
  );
  await _frames(tester);
}

ChatComposerInput _composer(WidgetTester tester) =>
    tester.widget(find.byType(ChatComposerInput));

Future<void> _send(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.tap(find.byIcon(Icons.send_rounded));
  await _frames(tester);
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
  PushNotificationService.instance.didChangeAppLifecycleState(
    AppLifecycleState.paused,
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  prepareCacheBridgeFixture();
  late Directory cookieDirectory;
  setUpAll(() {
    cookieDirectory = Directory.systemTemp.createTempSync('datingapp-chat-ux-');
  });
  tearDownAll(() => cookieDirectory.deleteSync(recursive: true));
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => cookieDirectory.path,
        );
    SharedPreferences.setMockInitialValues({});
    AppSession.instance.epoch++;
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
  });
  tearDown(() {
    PushNotificationService.instance.didChangeAppLifecycleState(
      AppLifecycleState.paused,
    );
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  testWidgets('typed drafts restore when a room is reopened', (tester) async {
    await _mount(tester);
    await tester.enterText(find.byType(TextField), '還沒寫完的想法');
    await _close(tester);
    await _mount(tester);
    expect(_composer(tester).controller.text, '還沒寫完的想法');
    await _close(tester);
  });

  testWidgets('a definite failure retains text and a retry reuses its id', (
    tester,
  ) async {
    final ids = <String>[];
    await _mount(
      tester,
      send: (request) async {
        ids.add(
          (jsonDecode(request.body) as Map)['client_message_id'] as String,
        );
        return ids.length == 1
            ? _json({
                'detail': {'code': 'risk_unavailable', 'message': '稍後再試'},
              }, 503)
            : _json({});
      },
    );
    await _send(tester, '今晚一起散步？');
    expect(ids, hasLength(1));
    expect(_composer(tester).controller.text, '今晚一起散步？');
    expect(find.text('複製'), findsOneWidget);
    expect(find.text('編輯'), findsOneWidget);
    await tester.tap(find.text('重新傳送'));
    await _frames(tester);
    expect(ids, hasLength(2));
    expect(ids[1], ids[0]);
    expect(_composer(tester).controller.text, isEmpty);
    expect(find.text('重新傳送'), findsNothing);
    final saved = await ChatDraftRepository().load('owner', 'other');
    expect(saved.text, isEmpty);
    expect(saved.attempts, isEmpty);
    await _close(tester);
  });

  testWidgets(
    'uncertain delivery is checked without a second send, including after reopening',
    (tester) async {
      var sends = 0;
      final status = _Status();
      Future<http.Response> fail(http.Request request) async {
        sends++;
        throw http.ClientException('connection interrupted');
      }

      await _mount(tester, send: fail, status: status);
      await _send(tester, '這句有送到嗎');
      expect(find.text('重新傳送'), findsNothing);
      expect(find.text('確認傳送狀態'), findsOneWidget);
      await _close(tester);
      await _mount(tester, send: fail, status: status);
      expect(_composer(tester).controller.text, '這句有送到嗎');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await _frames(tester);
      expect(sends, 1);
      expect(status.attempts, hasLength(1));
      status.delivery = 'delivered';
      await tester.tap(find.text('確認傳送狀態'));
      await _frames(tester);
      expect(sends, 1);
      expect(_composer(tester).controller.text, isEmpty);
      expect(find.text('確認傳送狀態'), findsNothing);
      expect(status.attempts[1], status.attempts[0]);
      await _close(tester);
    },
  );

  testWidgets(
    'safety-blocked content is preserved but cannot be retried unchanged',
    (tester) async {
      var sends = 0;
      await _mount(
        tester,
        send: (_) async {
          sends++;
          return _json({
            'is_blocked': true,
            'risk_assessment': {'level': 'blocked', 'delivery': 'blocked'},
          });
        },
      );
      await _send(tester, '需要調整的內容');
      expect(_composer(tester).controller.text, '需要調整的內容');
      expect(find.text('重新傳送'), findsNothing);
      expect(find.text('內容未通過安全檢查，請編輯後再送'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.send_rounded));
      await _frames(tester);
      expect(sends, 1);
      await _close(tester);
    },
  );

  testWidgets(
    'sending keeps a newer composer draft when the first message succeeds',
    (tester) async {
      final gate = Completer<http.Response>();
      await _mount(tester, send: (_) => gate.future);
      await _send(tester, '第一句');
      expect(find.text('傳送中…'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '下一句還沒寫完');
      gate.complete(_json({}));
      await _frames(tester);
      expect(_composer(tester).controller.text, '下一句還沒寫完');
      await _close(tester);
      await _mount(tester);
      expect(_composer(tester).controller.text, '下一句還沒寫完');
      await _close(tester);
    },
  );

  for (final structuredError in [false, true]) {
    testWidgets(
      'blocked ${structuredError ? 'HTTP error' : 'legacy receipt without risk metadata'} never offers retry',
      (tester) async {
        var sends = 0;
        await _mount(
          tester,
          send: (_) async {
            sends++;
            return structuredError
                ? _json({
                    'detail': {'code': 'risk_blocked', 'message': '未通過安全檢查'},
                  }, 403)
                : _json({'is_blocked': true});
          },
        );
        await _send(tester, '保留但不能原文重送');
        expect(find.text('內容未通過安全檢查，請編輯後再送'), findsOneWidget);
        expect(find.text('重新傳送'), findsNothing);
        await tester.tap(find.byIcon(Icons.send_rounded));
        await _frames(tester);
        expect(sends, 1);
        await _close(tester);
      },
    );
  }

  testWidgets('history failure has a retry instead of a false empty state', (
    tester,
  ) async {
    var failed = true;
    await _mount(
      tester,
      history: () => failed
          ? _json({'detail': 'unavailable'}, 503)
          : _json({'messages': [], 'has_more': false}),
    );
    expect(find.text('目前無法讀取對話，請再試一次。'), findsOneWidget);
    expect(find.text('你們剛剛對上頻率'), findsNothing);
    failed = false;
    await tester.tap(find.text('重試'));
    await _frames(tester);
    expect(find.byKey(const ValueKey('chat-history-error')), findsNothing);
    expect(find.text('你們剛剛對上頻率'), findsOneWidget);
    await _close(tester);
  });

  testWidgets(
    'a failed history refresh keeps existing messages with a stale notice',
    (tester) async {
      var failed = false;
      await _mount(
        tester,
        history: () => failed
            ? _json({'detail': 'unavailable'}, 503)
            : _json({
                'messages': [
                  {
                    'message_id': 'old',
                    'sender_id': 'other',
                    'content': '原本的對話',
                    'timestamp': 1,
                  },
                ],
                'has_more': false,
              }),
      );
      expect(find.text('原本的對話'), findsOneWidget);
      failed = true;
      await tester.pump(const Duration(seconds: 5));
      await _frames(tester);
      expect(find.text('原本的對話'), findsOneWidget);
      expect(find.text('更新失敗，暫時顯示上次的對話。'), findsOneWidget);
      await _close(tester);
    },
  );
}
