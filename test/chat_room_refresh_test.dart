import 'dart:async';
import 'dart:convert';

import 'package:dating_app/pages/chat_room_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_cache_store.dart';
import 'support/cache_bridge_fixture.dart';

http.Response jsonResponse(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  prepareCacheBridgeFixture();
  testWidgets(
    'room polls only while visible, coalesces slow unread, backs off and can page older history',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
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
      AppCache.instance.allow('owner');
      // The VM test binding replaces HttpClient, but browser tests do not.
      // Construct the notification singleton with a zoned mock client before
      // any widget callback can use it; all its later requests stay isolated.
      http.runWithClient(
        () => PushNotificationService.instance,
        () => MockClient((request) async {
          expectSync(request.url.path, startsWith('/api/push/'));
          return jsonResponse({});
        }),
      );
      final navigator = GlobalKey<NavigatorState>();
      var historyCalls = 0;
      var unreadCalls = 0;
      var olderCalls = 0;
      final unreadGate = Completer<http.Response>();
      final chat = ChatService(
        client: MockClient((request) async {
          if (!request.url.path.startsWith('/api/messages/')) {
            return jsonResponse({});
          }
          historyCalls++;
          final before = request.url.queryParameters['before_id'];
          if (before != null) olderCalls++;
          final older =
              before != null ||
              request.url.queryParameters['through_id'] == 'opaque:old';
          return jsonResponse({
            'messages': [
              if (older)
                {
                  'message_id': 'old',
                  'sender_id': 'other',
                  'timestamp': 1,
                  'content': '較早的對話',
                },
              {
                'message_id': 'recent',
                'sender_id': 'other',
                'timestamp': 2,
                'content': '最近的對話',
              },
            ],
            'has_more': !older,
            'next_before': older ? 1 : 2,
            'next_before_id': older ? 'opaque:old' : 'opaque:recent',
            'date_coordination': null,
          });
        }),
      );
      final contacts = MatchmakingApiService(
        client: MockClient((request) {
          expectSync(request.url.path, '/api/contacts');
          expectSync(request.url.queryParameters['unread_for'], 'other');
          unreadCalls++;
          if (unreadCalls == 1) return unreadGate.future;
          return Future.value(
            jsonResponse({
              'contacts': [
                {'id': 'other', 'mediator_unread_count': 0},
              ],
            }),
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: ChatRoomPage(
            currentUserId: 'owner',
            otherUserId: 'other',
            otherUserName: 'Other',
            chatService: chat,
            matchmakingService: contacts,
            now: tester.binding.clock.now,
          ),
        ),
      );
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(historyCalls, greaterThanOrEqualTo(1));
      expect(unreadCalls, 1);
      expect(find.text('最近的對話'), findsOneWidget);

      await tester.pump(const Duration(seconds: 15));
      expect(
        unreadCalls,
        1,
        reason: 'a slow contact read must not overlap periodic refreshes',
      );
      unreadGate.complete(
        jsonResponse({'detail': 'temporarily unavailable'}, 500),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(
        unreadCalls,
        1,
        reason: 'failed reads back off for at least ten seconds',
      );
      // The next periodic tick may fall up to five seconds after the deadline.
      await tester.pump(const Duration(seconds: 10));
      expect(unreadCalls, 2);

      await tester.tap(find.text('載入較早的訊息'));
      for (var frame = 0; frame < 4; frame++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(olderCalls, 1);
      expect(find.text('較早的對話'), findsOneWidget);
      expect(find.text('最近的對話'), findsOneWidget);

      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('覆蓋頁')),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final hiddenHistory = historyCalls, hiddenUnread = unreadCalls;
      await tester.pump(const Duration(seconds: 20));
      expect(historyCalls, hiddenHistory);
      expect(unreadCalls, hiddenUnread);

      navigator.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(historyCalls, greaterThan(hiddenHistory));
      expect(unreadCalls, greaterThan(hiddenUnread));
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      final pausedHistory = historyCalls, pausedUnread = unreadCalls;
      await tester.pump(const Duration(seconds: 20));
      expect(historyCalls, pausedHistory);
      expect(unreadCalls, pausedUnread);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(historyCalls, greaterThan(pausedHistory));
      expect(unreadCalls, greaterThan(pausedUnread));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
      PushNotificationService.instance.dispose();
      AppSession.instance.user = null;
      AppSession.instance.mode = SessionMode.signedOut;
      AppCache.instanceForTesting = null;
      expect(tester.takeException(), isNull);
    },
  );
}
