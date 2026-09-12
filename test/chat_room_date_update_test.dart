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

  testWidgets(
    'date updates move to latest and scroll there without repeated jumps',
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
      http.runWithClient(
        () => PushNotificationService.instance,
        () => MockClient((request) async {
          expectSync(request.url.path, startsWith('/api/push/'));
          return jsonResponse({});
        }),
      );
      var revision = 1;
      var dateTimestamp = 1;
      var extraMessage = false;
      final chat = ChatService(
        client: MockClient((request) async {
          if (!request.url.path.startsWith('/api/messages/')) {
            return jsonResponse({});
          }
          return jsonResponse({
            'messages': [
              {
                'message_id': 'shared-date',
                'sender_id': 'ai_assistant',
                'timestamp': dateTimestamp,
                'message_type': 'mediator_card',
                'content': '共同約會表單',
                'metadata': {
                  'event_type': 'date_coordination_form',
                  'coordination_id': 'date',
                  'status': 'active',
                  'revision': revision,
                  'form': <String, dynamic>{},
                  'confirmations': <String, dynamic>{},
                },
              },
              for (var i = 2; i <= 30; i++)
                {
                  'message_id': 'text-$i',
                  'sender_id': 'other',
                  'timestamp': i,
                  'content': '聊天訊息 $i',
                },
              if (extraMessage)
                {
                  'message_id': 'new-text',
                  'sender_id': 'other',
                  'timestamp': 35,
                  'content': '一般新訊息',
                },
            ],
            'has_more': false,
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

      final list = find.byType(ListView).first;
      final scrollable = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      await tester.drag(list, const Offset(0, 600));
      await tester.pump(const Duration(milliseconds: 400));
      expect(position.pixels, greaterThan(200));

      // Ordinary chat activity must preserve the user's reading position.
      extraMessage = true;
      await tester.pump(const Duration(seconds: 3));
      for (var frame = 0; frame < 15; frame++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(position.pixels, greaterThan(200));

      // The same durable card is edited and gets a new server timestamp.
      revision = 2;
      dateTimestamp = 40;
      await tester.pump(const Duration(seconds: 3));
      for (var frame = 0; frame < 15; frame++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(position.pixels, closeTo(0, 1));
      expect(find.text('共同約會'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('date-coordination-date')),
        findsOneWidget,
      );

      // A timestamp-only change is still activity, even with identical metadata.
      await tester.drag(list, const Offset(0, 600));
      await tester.pump(const Duration(milliseconds: 400));
      dateTimestamp = 41;
      await tester.pump(const Duration(seconds: 3));
      for (var frame = 0; frame < 15; frame++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(position.pixels, closeTo(0, 1));

      // Polling the unchanged card must not pull the reader down again.
      await tester.drag(list, const Offset(0, 600));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 400));
      expect(position.pixels, greaterThan(200));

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
