import 'dart:convert';

import 'package:dating_app/services/chat_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'pair send includes idempotency key and preserves restricted delivery',
    () async {
      late http.Request captured;
      final service = ChatService(
        client: MockClient((request) async {
          captured = request;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reply': '',
                'risk_assessment': {
                  'level': 'restricted',
                  'ui_priority': 'risk',
                  'delivery': 'delivered',
                },
              }),
            ),
            200,
          );
        }),
      );

      final message = await service.sendMessage(
        senderId: 'owner',
        receiverId: 'other',
        content: '嗨',
        clientMessageId: 'local-attempt-1',
      );
      final sent = jsonDecode(captured.body) as Map<String, dynamic>;

      expect(sent['client_message_id'], 'local-attempt-1');
      expect(message.isFailed, isFalse);
      expect(message.riskLevel, 'restricted');
      expect(message.riskDelivery, 'delivered');
    },
  );

  test(
    'blocked or unavailable pair message remains local failed state',
    () async {
      final service = ChatService(
        client: MockClient((request) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'reply': '',
                'is_blocked': true,
                'risk_assessment': {
                  'level': 'blocked',
                  'ui_priority': 'risk',
                  'delivery': 'blocked',
                },
              }),
            ),
            200,
          );
        }),
      );

      final message = await service.sendMessage(
        senderId: 'owner',
        receiverId: 'other',
        content: '不會送出',
        clientMessageId: 'local-attempt-2',
      );

      expect(message.isFailed, isTrue);
      expect(message.riskLevel, 'blocked');
      expect(message.riskDelivery, 'blocked');
    },
  );

  test('history reads bounded risk metadata without raw evidence', () async {
    final service = ChatService(
      client: MockClient((request) async {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'messages': [
                {
                  'room_id': 'other_owner',
                  'sender_id': 'owner',
                  'content': '已送出',
                  'timestamp': 1,
                  'metadata': {
                    'risk': {
                      'level': 'warning',
                      'ui_priority': 'risk',
                      'delivery': 'delivered',
                    },
                  },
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

    expect(messages.single.riskLevel, 'warning');
    expect(messages.single.riskDelivery, 'delivered');
  });

  test('realtime event parses into a chat message for the room', () {
    final message = ChatMessage.fromRealtimeEvent(
      {
        '\$id': 'doc-1',
        'room_id': 'other_owner',
        'sender_id': 'other',
        'content': '即時訊息',
        'message_type': 'text',
        'timestamp': 1700000000,
        'risk_level': 'safe',
        'delivery_status': 'delivered',
        'metadata': '{"risk":{"level":"safe","delivery":"delivered"}}',
      },
      currentUserId: 'owner',
      contactId: 'other',
    );

    expect(message.id, 'doc-1');
    expect(message.senderId, 'other');
    expect(message.receiverId, 'owner');
    expect(message.content, '即時訊息');
    expect(message.riskLevel, 'safe');
    expect(message.timestamp.millisecondsSinceEpoch, 1700000000000);
  });

  test('realtime event with own message maps receiver to the contact', () {
    final message = ChatMessage.fromRealtimeEvent(
      {
        '\$id': 'doc-2',
        'room_id': 'other_owner',
        'sender_id': 'owner',
        'content': '我自己發的',
        'timestamp': 1700000001,
      },
      currentUserId: 'owner',
      contactId: 'other',
    );

    expect(message.senderId, 'owner');
    expect(message.receiverId, 'other');
  });

  test('realtime event with malformed metadata falls back to empty', () {
    final message = ChatMessage.fromRealtimeEvent(
      {
        '\$id': 'doc-3',
        'room_id': 'other_owner',
        'sender_id': 'other',
        'content': '壞掉的 metadata',
        'timestamp': 1700000002,
        'metadata': 'not-json{{{',
      },
      currentUserId: 'owner',
      contactId: 'other',
    );

    expect(message.metadata, isEmpty);
    expect(message.riskLevel, 'safe');
  });

  test('pair image send includes file_id and returns image message', () async {
    late http.Request captured;
    final service = ChatService(
      client: MockClient((request) async {
        captured = request;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'image_sent': true,
              'risk_assessment': {
                'level': 'safe',
                'ui_priority': 'coach',
                'delivery': 'delivered',
              },
            }),
          ),
          200,
        );
      }),
    );

    final message = await service.sendMessage(
      senderId: 'owner',
      receiverId: 'other',
      content: '',
      clientMessageId: 'local-img-1',
      fileId: 'file-abc',
    );
    final sent = jsonDecode(captured.body) as Map<String, dynamic>;

    expect(sent['file_id'], 'file-abc');
    expect(message.messageType, 'image');
    expect(message.isFailed, isFalse);
    expect(message.media?.appwriteFileId, 'file-abc');
  });

  test('image history message parses appwrite media from metadata', () {
    final message = ChatMessage.fromApiJson(
      {
        'message_id': 'm1',
        'room_id': 'other_owner',
        'sender_id': 'other',
        'content': '',
        'message_type': 'image',
        'timestamp': 1,
        'metadata': {'file_id': 'file-xyz'},
      },
      currentUserId: 'owner',
      contactId: 'other',
    );

    expect(message.messageType, 'image');
    expect(message.media, isNotNull);
    expect(message.media!.appwriteFileId, 'file-xyz');
    expect(
      message.media!.uri.toString(),
      contains('/storage/buckets/69c77a4800264a720b8a/files/file-xyz/view'),
    );
  });
}
