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
