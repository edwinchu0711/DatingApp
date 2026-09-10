import 'dart:convert';

import 'package:dating_app/models/chat_media.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/widgets/chat_gif_content.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:dating_app/widgets/relationship_date_coordination_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const mediaMetadata = <String, dynamic>{
    'media': {
      'provider': 'giphy',
      'url': 'https://media.giphy.com/media/original/giphy.gif',
      'preview_url': 'https://media0.giphy.com/media/preview/giphy.gif',
      'width': 480,
      'height': 320,
      'alt_text': '慶祝動畫',
    },
  };

  test('typed GIF metadata uses its safe Giphy preview URL', () {
    final media = ChatMedia.fromMessage(
      messageType: 'gif',
      metadata: mediaMetadata,
    );

    expect(
      media?.uri.toString(),
      'https://media0.giphy.com/media/preview/giphy.gif',
    );
    expect(media?.width, 480);
    expect(media?.height, 320);
    expect(media?.altText, '慶祝動畫');
  });

  test('GIF metadata rejects non-HTTPS and non-Giphy URLs', () {
    expect(
      ChatMedia.fromMessage(
        messageType: 'gif',
        metadata: const {
          'media': {
            'provider': 'giphy',
            'url': 'http://media.giphy.com/unsafe.gif',
          },
        },
      ),
      isNull,
    );
    expect(
      ChatMedia.fromMessage(
        messageType: 'gif',
        metadata: const {
          'media': {
            'provider': 'giphy',
            'url': 'https://example.com/not-giphy.gif',
          },
        },
      ),
      isNull,
    );
  });

  test('both chat API models retain typed GIF media', () {
    final direct = ChatMessage.fromApiJson(
      const {
        'message_id': 'message-1',
        'room_id': 'other_owner',
        'sender_id': 'other',
        'content': '配對成功',
        'timestamp': 2,
        'message_type': 'gif',
        'metadata': mediaMetadata,
      },
      currentUserId: 'owner',
      contactId: 'other',
    );
    final private = ApiChatMessage.fromJson(const {
      'sender_id': 'ai_assistant',
      'content': '替你們慶祝一下',
      'message_type': 'gif',
      'metadata': mediaMetadata,
    });

    expect(direct.id, 'message-1');
    expect(direct.messageType, 'gif');
    expect(direct.media, isNotNull);
    expect(private.messageType, 'gif');
    expect(private.media, isNotNull);
  });

  testWidgets('shared date metadata renders the calendar-style editor', (
    tester,
  ) async {
    final message = ChatMessage.fromApiJson(
      const {
        'message_id': 'date-card-1',
        'room_id': 'other_owner',
        'sender_id': 'ai_assistant',
        'content': '阿月幫你們保留了一張共享約會表單。',
        'timestamp': 2,
        'message_type': 'mediator_card',
        'metadata': {
          'event_type': 'date_coordination_form',
          'coordination_id': 'date-1',
          'status': 'active',
          'revision': 3,
          'form': {
            'date': '2026-08-20',
            'start_time': '19:00',
            'end_time': '20:00',
            'activity': '看電影',
            'location': '信義威秀',
          },
          'confirmations': <String, bool>{},
        },
      },
      currentUserId: 'owner',
      contactId: 'other',
    );

    expect(message.metadata['coordination_id'], 'date-1');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RelationshipDateCoordinationCard(
            currentUserId: 'owner',
            otherUserId: 'other',
            metadata: message.metadata,
            description: message.content,
            onChanged: () async {},
          ),
        ),
      ),
    );

    expect(find.text('共同約會'), findsOneWidget);
    expect(find.text('看電影'), findsOneWidget);
    expect(find.text('地點：信義威秀'), findsOneWidget);
    await tester.tap(find.text('編輯安排'));
    await tester.pumpAndSettle();
    expect(find.text('編輯共同約會'), findsOneWidget);
    expect(find.text('想做什麼'), findsOneWidget);
    expect(find.text('日期 *'), findsOneWidget);
    expect(find.text('開始時間 *'), findsOneWidget);
    expect(find.text('結束時間 *'), findsOneWidget);
    expect(find.byType(OtterDropdownField<int>), findsNWidgets(2));
  });

  testWidgets('shared date editor searches only the location field', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final autocompleteBodies = <Map<String, dynamic>>[];
    final detailsBodies = <Map<String, dynamic>>[];

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RelationshipDateCoordinationCard(
                currentUserId: 'owner',
                otherUserId: 'other',
                metadata: const {
                  'event_type': 'date_coordination_form',
                  'coordination_id': 'date-places',
                  'status': 'active',
                  'revision': 3,
                  'form': {
                    'date': '2026-09-12',
                    'start_time': '19:00',
                    'end_time': '20:00',
                    'activity': '',
                    'location': '',
                    'budget': '每人 500',
                    'notes': '',
                  },
                  'confirmations': <String, bool>{},
                },
                description: '一起安排約會。',
                onChanged: () async {},
              ),
            ),
          ),
        );

        expect(find.textContaining('預算'), findsNothing);
        await tester.tap(find.text('編輯安排'));
        await tester.pumpAndSettle();
        expect(find.textContaining('預算'), findsNothing);
        expect(
          find.byKey(const ValueKey('date-place-search-activity')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('date-place-search-location')),
          findsOneWidget,
        );

        Finder input(String label) => find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == label,
        );

        final locationField = tester.widget<TextField>(input('地點'));
        expect(locationField.minLines, 2);
        expect(locationField.maxLines, 2);

        await tester.enterText(input('想做什麼'), '看電影');
        await tester.pump(const Duration(milliseconds: 460));
        await tester.pump();
        expect(autocompleteBodies, isEmpty);
        expect(find.text('Google Places API (New) 地點建議'), findsNothing);

        await tester.enterText(input('地點'), '信義威');
        await tester.pump(const Duration(milliseconds: 460));
        await tester.pump();
        await tester.tap(find.text('信義威秀'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(input('地點')).controller?.text,
          '信義威秀\n台北市信義區',
        );
        expect(tester.widget<TextField>(input('想做什麼')).controller?.text, '看電影');

        await tester.tap(find.text('儲存'));
        await tester.pumpAndSettle();
        final update = requests.lastWhere(
          (request) => request.url.path == '/api/relationship/date/update',
        );
        final updateBody = jsonDecode(update.body) as Map<String, dynamic>;
        final form = Map<String, dynamic>.from(updateBody['form'] as Map);
        expect(form['budget'], '');
        expect(form['activity'], '看電影');
        expect(form['location'], '信義威秀\n台北市信義區');

        expect(autocompleteBodies, hasLength(1));
        expect(detailsBodies, hasLength(1));
        expect(
          autocompleteBodies[0]['session_token'],
          detailsBodies[0]['session_token'],
        );
      },
      () => MockClient((request) async {
        requests.add(request);
        Map<String, dynamic> body = const {};
        if (request.body.isNotEmpty) {
          body = Map<String, dynamic>.from(jsonDecode(request.body) as Map);
        }
        Object responseBody;
        if (request.url.path == '/api/places/autocomplete') {
          autocompleteBodies.add(body);
          final station = body['input'] == '台北車';
          responseBody = {
            'suggestions': [
              {
                'provider': 'google',
                'place_id': station ? 'station-id' : 'cinema-id',
                'name': station ? '台北車站' : '信義威秀',
                'address': station ? '台北市中正區' : '台北市信義區',
                'description': station ? '台北車站，台北市中正區' : '信義威秀，台北市信義區',
              },
            ],
          };
        } else if (request.url.path == '/api/places/details') {
          detailsBodies.add(body);
          final station = body['place_id'] == 'station-id';
          responseBody = {
            'place': {
              'provider': 'google',
              'place_id': body['place_id'],
              'name': station ? '台北車站' : '信義威秀',
              'address': station ? '台北市中正區' : '台北市信義區',
            },
          };
        } else {
          responseBody = {'coordination': {}};
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(responseBody)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });

  testWidgets('place rate limit stays visible without clearing manual input', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RelationshipDateCoordinationCard(
                currentUserId: 'owner',
                otherUserId: 'other',
                metadata: const {
                  'coordination_id': 'date-rate-limit',
                  'status': 'active',
                  'revision': 1,
                  'form': {
                    'date': '2026-09-12',
                    'start_time': '19:00',
                    'end_time': '20:00',
                  },
                  'confirmations': <String, bool>{},
                },
                description: '一起安排約會。',
                onChanged: () async {},
              ),
            ),
          ),
        );
        await tester.tap(find.text('編輯安排'));
        await tester.pumpAndSettle();
        final location = find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == '地點',
        );
        await tester.enterText(location, '台北車');
        await tester.pump(const Duration(milliseconds: 460));
        await tester.pump();

        expect(find.textContaining('達到請求上限'), findsOneWidget);
        expect(tester.widget<TextField>(location).controller?.text, '台北車');
        expect(find.text('重試'), findsOneWidget);
      },
      () => MockClient(
        (_) async => http.Response(
          jsonEncode({'detail': 'google_places_rate_limited'}),
          503,
        ),
      ),
    );
  });

  testWidgets('completed shared date opens the Ayue calendar', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RelationshipDateCoordinationCard(
            currentUserId: 'owner',
            otherUserId: 'other',
            metadata: const {
              'coordination_id': 'date-1',
              'status': 'completed',
              'revision': 4,
              'form': {'activity': '散步'},
            },
            description: '約會已成立。',
            onChanged: () async {},
            onOpenCalendar: () => opened = true,
          ),
        ),
      ),
    );

    expect(find.text('查看行事曆'), findsOneWidget);
    await tester.tap(find.text('查看行事曆'));
    expect(opened, isTrue);
  });

  testWidgets('expired shared date is inert and has no invite actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RelationshipDateCoordinationCard(
            currentUserId: 'owner',
            otherUserId: 'other',
            metadata: const <String, dynamic>{
              'coordination_id': 'expired-date',
              'status': 'expired',
              'invitee_id': 'owner',
              'revision': 1,
              'form': <String, dynamic>{},
            },
            description: '舊的等待文案',
            onChanged: () async {},
          ),
        ),
      ),
    );

    expect(find.text('約會邀請'), findsOneWidget);
    expect(find.text('已失效'), findsOneWidget);
    expect(find.text('這張約會邀請已失效，無法再接受或拒絕。'), findsOneWidget);
    expect(find.text('這次先不要'), findsNothing);
    expect(find.text('接受，開始協調'), findsNothing);
  });

  test('canonical date state replaces stale pending card metadata', () async {
    final service = ChatService(
      client: MockClient((_) async {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'messages': <Map<String, dynamic>>[
                <String, dynamic>{
                  'message_id': 'date-card',
                  'room_id': 'other_owner',
                  'sender_id': 'ai_assistant',
                  'content': '仍在等待回覆',
                  'message_type': 'mediator_card',
                  'timestamp': 1,
                  'metadata': <String, dynamic>{
                    'event_type': 'date_coordination_invite',
                    'coordination_id': 'date-1',
                    'status': 'pending_partner',
                    'invitee_id': 'owner',
                    'revision': 1,
                  },
                },
              ],
              'date_coordination': <String, dynamic>{
                'coordination_id': 'date-1',
                'status': 'active',
                'initiator_id': 'other',
                'invitee_id': 'owner',
                'revision': 2,
                'form': <String, dynamic>{'activity': '散步'},
                'confirmations': <String, bool>{},
              },
            }),
          ),
          200,
        );
      }),
    );

    final messages = await service.getMessages(
      currentUserId: 'owner',
      contactId: 'other',
    );

    expect(messages.single.metadata['status'], 'active');
    expect(messages.single.metadata['revision'], 2);
    expect(messages.single.metadata['event_type'], 'date_coordination_form');
    expect(messages.single.content, contains('共享約會表單'));
  });

  test('orphaned live date card expires while canonical invite stays live', () {
    final projected = projectRelationshipDateHistory(
      <Map<String, dynamic>>[
        <String, dynamic>{
          'message_id': 'old-card',
          'message_type': 'mediator_card',
          'timestamp': 1,
          'metadata': <String, dynamic>{
            'event_type': 'date_coordination_invite',
            'coordination_id': 'old-date',
            'status': 'pending_partner',
          },
        },
        <String, dynamic>{
          'message_id': 'current-card',
          'message_type': 'mediator_card',
          'timestamp': 2,
          'metadata': <String, dynamic>{
            'event_type': 'date_coordination_invite',
            'coordination_id': 'current-date',
            'status': 'pending_partner',
          },
        },
      ],
      canonicalEnvelopePresent: true,
      canonicalCoordination: const <String, dynamic>{
        'coordination_id': 'current-date',
        'status': 'pending_partner',
        'revision': 1,
      },
    );

    final oldMetadata = projected[0]['metadata'] as Map<String, dynamic>;
    final currentMetadata = projected[1]['metadata'] as Map<String, dynamic>;
    expect(oldMetadata['status'], 'expired');
    expect(oldMetadata['event_type'], 'date_coordination_expired');
    expect(currentMetadata['status'], 'pending_partner');
  });

  test(
    'history is normalized newest first independent of server ordering',
    () async {
      final service = ChatService(
        client: MockClient((request) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'messages': [
                  {
                    'message_id': 'older',
                    'sender_id': 'owner',
                    'content': '先前訊息',
                    'timestamp': 1,
                  },
                  {
                    'message_id': 'newer',
                    'sender_id': 'other',
                    'content': '最新訊息',
                    'timestamp': 3,
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );

      final messages = await service.getMessages(
        currentUserId: 'owner',
        contactId: 'other',
      );

      expect(messages.map((message) => message.id), ['newer', 'older']);
    },
  );

  test(
    'reconciliation preserves local failures and replaces confirmed sends',
    () {
      final localTime = DateTime(2026, 8, 14, 10);
      final pending = ChatMessage(
        id: 'local_pending',
        senderId: 'owner',
        receiverId: 'other',
        roomId: 'other_owner',
        content: '你好',
        timestamp: localTime,
        isPending: true,
      );
      final failed = ChatMessage(
        id: 'local_failed',
        senderId: 'owner',
        receiverId: 'other',
        roomId: 'other_owner',
        content: '未送出',
        timestamp: localTime.add(const Duration(seconds: 1)),
        isFailed: true,
      );
      final confirmed = ChatMessage(
        id: 'server_confirmed',
        senderId: 'owner',
        receiverId: 'other',
        roomId: 'other_owner',
        content: '你好',
        timestamp: localTime.add(const Duration(seconds: 2)),
      );

      final messages = reconcileChatMessages([failed, pending], [confirmed]);

      expect(messages.map((message) => message.id), [
        'server_confirmed',
        'local_failed',
      ]);
    },
  );

  test(
    'reconciliation drops blocked local bubble in favor of system notice',
    () {
      final blocked = ChatMessage(
        id: 'local_blocked',
        senderId: 'owner',
        receiverId: 'other',
        roomId: 'other_owner',
        content: '不應留下',
        timestamp: DateTime(2026, 9, 1, 10),
        isFailed: true,
        riskLevel: 'blocked',
        riskDelivery: 'blocked',
      );
      final notice = ChatMessage(
        id: 'system-notice',
        senderId: 'ai_assistant',
        receiverId: 'owner',
        roomId: 'other_owner',
        content: 'system',
        timestamp: DateTime(2026, 9, 1, 10, 0, 1),
        messageType: 'system',
        metadata: const <String, dynamic>{'event_type': 'blocked_notice'},
      );

      final messages = reconcileChatMessages(
        <ChatMessage>[blocked],
        <ChatMessage>[notice],
      );

      expect(messages.map((message) => message.id), <String>['system-notice']);
    },
  );

  testWidgets('GIF content keeps caption and creates a network image', (
    tester,
  ) async {
    final media = ChatMedia.fromMessage(
      messageType: 'gif',
      metadata: mediaMetadata,
    )!;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatGifContent(
            media: media,
            caption: '替你們慶祝一下',
            textColor: Colors.black,
          ),
        ),
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('替你們慶祝一下'), findsOneWidget);
  });
}
