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

import 'support/cache_bridge_fixture.dart';
import 'support/memory_cache_store.dart';

http.Response jsonResponse(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  prepareCacheBridgeFixture();

  testWidgets('history shows one date label for each calendar day', (
    tester,
  ) async {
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
    http.runWithClient(
      () => PushNotificationService.instance,
      () => MockClient((request) async {
        expectSync(request.url.path, startsWith('/api/push/'));
        return jsonResponse({});
      }),
    );
    final chat = ChatService(
      client: MockClient((request) async {
        if (!request.url.path.startsWith('/api/messages/')) {
          return jsonResponse({});
        }
        return jsonResponse({
          'messages': [
            {
              'message_id': 'day-two',
              'sender_id': 'other',
              'timestamp': 86400,
              'content': '第二天的訊息',
            },
            {
              'message_id': 'day-one-later',
              'sender_id': 'owner',
              'timestamp': 3600,
              'content': '同一天的第二則訊息',
            },
            {
              'message_id': 'day-one-earlier',
              'sender_id': 'other',
              'timestamp': 1,
              'content': '同一天的第一則訊息',
            },
          ],
          'has_more': false,
          'date_coordination': null,
        });
      }),
    );
    final contacts = MatchmakingApiService(
      client: MockClient((request) async {
        expectSync(request.url.path, '/api/contacts');
        expectSync(request.url.queryParameters['unread_for'], 'other');
        return jsonResponse({
          'contacts': [
            {'id': 'other', 'mediator_unread_count': 0},
          ],
        });
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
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

    expect(find.text('同一天的第一則訊息'), findsOneWidget);
    expect(find.text('同一天的第二則訊息'), findsOneWidget);
    expect(find.text('第二天的訊息'), findsOneWidget);
    expect(find.text('1970年1月1日'), findsOneWidget);
    expect(find.text('1970年1月2日'), findsOneWidget);

    final dayOneDivider = tester.getCenter(find.text('1970年1月1日')).dy;
    final firstDayOneMessage = tester.getCenter(find.text('同一天的第一則訊息')).dy;
    final secondDayOneMessage = tester.getCenter(find.text('同一天的第二則訊息')).dy;
    final dayTwoDivider = tester.getCenter(find.text('1970年1月2日')).dy;
    final dayTwoMessage = tester.getCenter(find.text('第二天的訊息')).dy;
    expect(dayOneDivider, lessThan(firstDayOneMessage));
    expect(firstDayOneMessage, lessThan(secondDayOneMessage));
    expect(secondDayOneMessage, lessThan(dayTwoDivider));
    expect(dayTwoDivider, lessThan(dayTwoMessage));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
    PushNotificationService.instance.dispose();
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
    expect(tester.takeException(), isNull);
  });
}
