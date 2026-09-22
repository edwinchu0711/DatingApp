import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/match_chat_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/adaptive_chat_title.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/cache_bridge_fixture.dart';
import 'support/memory_cache_store.dart';

Map<String, dynamic> _owner() => {
  r'$id': 'owner',
  'name': 'Owner',
  'status': true,
  'emailVerification': false,
  'phoneVerification': false,
  'mfa': false,
  'prefs': <String, dynamic>{},
  'targets': <dynamic>[],
};

class _Auth implements AuthService {
  @override
  Future<models.User?> getCurrentUser() async => models.User.fromMap(_owner());
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _TitleClient extends http.BaseClient {
  String? title = '';
  bool needsTitle = true;
  bool hasUserMessage = true;
  int listReads = 0;
  int historyReads = 0;
  int sends = 0;
  int failingListReads = 0;
  Completer<void>? listGate;

  Map<String, dynamic> get room => {
    'room_id': 'title-test-room',
    'title': title,
    'needs_title': needsTitle,
    'room_kind': 'conversation',
    'is_legacy': false,
    'latest_message': hasUserMessage
        ? DateTime.now().millisecondsSinceEpoch / 1000
        : 0,
  };

  http.StreamedResponse json(Object value) => http.StreamedResponse(
    Stream.value(utf8.encode(jsonEncode(value))),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path == '/api/ai_rooms') {
      listReads++;
      if (failingListReads > 0) {
        failingListReads--;
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"detail":"temporary failure"}')),
          503,
        );
      }
      await listGate?.future;
      return json({
        'rooms': [room],
      });
    }
    if (request.url.path == '/api/messages/ai_assistant') {
      historyReads++;
      return json({
        'ai_room': room,
        'has_more': false,
        'messages': [
          if (hasUserMessage)
            {
              'message_id': 'user-message',
              'sender_id': 'owner',
              'content': '週末想去台南走走',
              'timestamp': 10,
            },
        ],
      });
    }
    if (request.url.path == '/api/direct_chat/stream') {
      sends++;
      hasUserMessage = true;
      needsTitle = true;
      final finalEvent = {
        'type': 'final',
        'response': {'reply': '一起想想週末的安排。'},
      };
      return http.StreamedResponse(
        Stream.value(utf8.encode('${jsonEncode(finalEvent)}\n')),
        200,
        headers: {'content-type': 'application/x-ndjson'},
      );
    }
    if (request.url.path == '/api/match/status') {
      return json({
        'search': {'status': 'idle'},
        'has_new': false,
      });
    }
    return json({'contacts': [], 'has_new': false});
  }
}

Future<void> _frames(WidgetTester tester, [int count = 15]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

String _header(WidgetTester tester) =>
    tester.widget<AdaptiveChatTitle>(find.byType(AdaptiveChatTitle)).title;

Future<void> _mount(WidgetTester tester, _TitleClient client) async {
  AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
  AppCache.instance.allow('owner');
  http.runWithClient(
    () => PushNotificationService.instance,
    () => MockClient(
      (_) async => http.Response(
        '{}',
        200,
        headers: {'content-type': 'application/json'},
      ),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.getThemeData(ThemeType.etherealDrift),
      home: MatchChatPage(
        aiRoomId: 'title-test-room',
        requireExactRoom: true,
        authService: _Auth(),
        allowVoiceDeviceLocation: false,
        ayueV3Service: AyueV3ApiService(
          client: client,
          agentJwtProvider: () async => 'test-jwt',
        ),
        matchmakingService: MatchmakingApiService(client: client),
      ),
    ),
  );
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
  setUpAll(
    () => cookieDirectory = Directory.systemTemp.createTempSync(
      'datingapp-title-test-',
    ),
  );
  tearDownAll(() => cookieDirectory.deleteSync(recursive: true));
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => cookieDirectory.path,
        );
    AppSession.instance.epoch++;
    AppSession.instance.user = _owner();
    AppSession.instance.mode = SessionMode.online;
  });
  tearDown(() {
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  testWidgets(
    'old blank pending titles resume polling on open and accept a late canonical title',
    (tester) async {
      final client = _TitleClient();
      await _mount(tester, client);
      expect(_header(tester), '週末想去台南走走');
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(seconds: 3));
        await _frames(tester, 2);
      }
      expect(client.listReads, greaterThan(15));
      client.title = '台南週末散步';
      client.needsTitle = false;
      await tester.pump(const Duration(seconds: 3));
      await _frames(tester);
      expect(_header(tester), '台南週末散步');
      final reads = client.listReads;
      await tester.pump(const Duration(seconds: 20));
      await _frames(tester);
      expect(client.listReads, reads);
      expect(client.historyReads, 1);
      expect(client.sends, 0);
      await _close(tester);
    },
  );

  testWidgets(
    'an already-open drawer replaces its pending cached row when metadata arrives',
    (tester) async {
      final client = _TitleClient();
      await _mount(tester, client);
      final gate = Completer<void>();
      client.listGate = gate;
      await tester.tap(find.byType(AdaptiveChatTitle));
      await _frames(tester);
      expect(find.text('正在整理對話標題…'), findsNothing);
      expect(find.textContaining('標題尚未完成'), findsNothing);
      expect(find.textContaining('暫用對話內容'), findsNothing);
      client.title = '真正完成的標題';
      client.needsTitle = false;
      gate.complete();
      await _frames(tester);
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('真正完成的標題'),
        ),
        findsOneWidget,
      );
      expect(find.text('正在整理對話標題…'), findsNothing);
      expect(client.sends, 0);
      await _close(tester);
    },
  );

  testWidgets(
    'Android background pauses metadata reads and resume refreshes the actual title',
    (tester) async {
      final client = _TitleClient();
      await _mount(tester, client);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      final reads = client.listReads;
      client.title = '背景完成的標題';
      client.needsTitle = false;
      await tester.pump(const Duration(seconds: 40));
      await _frames(tester);
      expect(client.listReads, reads);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await _frames(tester);
      expect(_header(tester), '背景完成的標題');
      expect(
        client.historyReads,
        1,
        reason: 'recent backfill reads are throttled',
      );
      expect(client.sends, 0);
      await _close(tester);
    },
  );

  testWidgets(
    'empty new rooms do not claim generation; the first message starts metadata recovery',
    (tester) async {
      final client = _TitleClient()
        ..hasUserMessage = false
        ..needsTitle = false
        ..title = null;
      await _mount(tester, client);
      final reads = client.listReads;
      await tester.pump(const Duration(seconds: 6));
      await _frames(tester);
      expect(client.listReads, reads);
      await tester.tap(find.byType(AdaptiveChatTitle));
      await _frames(tester);
      expect(find.text('開始聊天後會自動命名'), findsNothing);
      expect(find.text('正在整理對話標題…'), findsNothing);
      Navigator.of(tester.element(find.byType(ListTile))).pop();
      await _frames(tester);
      await tester.enterText(find.byType(TextField), '週末想去台南走走');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await _frames(tester, 80);
      expect(client.sends, 1);
      client.title = '第一段對話的標題';
      client.needsTitle = false;
      await tester.pump(const Duration(seconds: 3));
      await _frames(tester);
      expect(_header(tester), '第一段對話的標題');
      expect(client.sends, 1);
      await _close(tester);
    },
  );

  testWidgets(
    'failed title work has a bounded read window and resumes without resending chat',
    (tester) async {
      final client = _TitleClient();
      await _mount(tester, client);
      for (var i = 0; i < 32; i++) {
        await tester.pump(const Duration(seconds: 3));
        await _frames(tester, 2);
      }
      final reads = client.listReads;
      expect(reads, lessThanOrEqualTo(31));
      await tester.pump(const Duration(seconds: 30));
      await _frames(tester);
      expect(client.listReads, reads);
      expect(client.historyReads, 1);
      client.title = '稍後完成的真實標題';
      client.needsTitle = false;
      await tester.tap(find.byType(AdaptiveChatTitle));
      await _frames(tester);
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('稍後完成的真實標題'),
        ),
        findsOneWidget,
      );
      expect(client.sends, 0);
      await _close(tester);
    },
  );

  testWidgets(
    'a new room recovers when post-send metadata reads fail before needs_title arrives',
    (tester) async {
      final client = _TitleClient()
        ..hasUserMessage = false
        ..needsTitle = false
        ..title = null;
      await _mount(tester, client);
      // The post-send consumers now share one repository request. Both see
      // the same failure before needs_title reaches this device.
      client.failingListReads = 1;
      await tester.enterText(find.byType(TextField), '今天想聊聊週末安排');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await _frames(tester, 80);
      expect(client.sends, 1);
      expect(client.failingListReads, 0);
      final failedReads = client.listReads;
      final historyBeforeTitleRetry = client.historyReads;
      client.title = '網路恢復後的真實標題';
      client.needsTitle = false;
      await tester.pump(const Duration(seconds: 3));
      await _frames(tester);
      expect(client.listReads, greaterThan(failedReads));
      expect(_header(tester), '網路恢復後的真實標題');
      expect(client.sends, 1);
      expect(
        client.historyReads,
        historyBeforeTitleRetry,
        reason: 'title recovery repeats metadata only, not chat history',
      );
      await _close(tester);
    },
  );
}
