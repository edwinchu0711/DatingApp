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
                      'triggered_by_msg_id': 'real-msg-1',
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
    expect(messages.single.triggeredByMsgId, 'real-msg-1');
  });

  test('history polling bypasses intermediary caches', () async {
    late http.Request captured;
    final service = ChatService(
      client: MockClient((request) async {
        captured = request;
        return http.Response('{"messages":[]}', 200);
      }),
    );

    await service.getMessages(currentUserId: 'owner', contactId: 'other');

    expect(captured.headers['Cache-Control'], 'no-cache');
    expect(captured.url.queryParameters['user_id'], 'owner');
    expect(captured.url.queryParameters['_fresh'], matches(RegExp(r'^\d+$')));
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

  test('blocked send keeps triggered_by_msg_id for sender dialog', () async {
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
                'triggered_by_msg_id': 'real-blocked-9',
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
      clientMessageId: 'local-attempt-3',
    );

    expect(message.isFailed, isTrue);
    expect(message.riskLevel, 'blocked');
    expect(message.triggeredByMsgId, 'real-blocked-9');
  });

  test('submitFeedback posts role feedback with optional detail', () async {
    late http.Request captured;
    final service = ChatService(
      client: MockClient((request) async {
        captured = request;
        return http.Response('{"status":"ok"}', 200);
      }),
    );

    await service.submitFeedback(
      triggeredByMsgId: 'real-msg-1',
      role: 'receiver',
      feedback: 'uncomfortable',
      detail: '他連續傳了很多訊息，讓我有點壓力。',
    );
    final sent = jsonDecode(captured.body) as Map<String, dynamic>;

    expect(captured.url.path, '/api/pair/risk_feedback');
    expect(sent['triggered_by_msg_id'], 'real-msg-1');
    expect(sent['role'], 'receiver');
    expect(sent['feedback'], 'uncomfortable');
    expect(sent['detail'], '他連續傳了很多訊息，讓我有點壓力。');
  });

  test('submitFeedback omits blank detail', () async {
    late http.Request captured;
    final service = ChatService(
      client: MockClient((request) async {
        captured = request;
        return http.Response('{"status":"ok"}', 200);
      }),
    );

    await service.submitFeedback(
      triggeredByMsgId: 'real-msg-2',
      role: 'receiver',
      feedback: 'comfortable',
      detail: '   ',
    );
    final sent = jsonDecode(captured.body) as Map<String, dynamic>;

    expect(sent.containsKey('detail'), isFalse);
  });

  test(
    'receiver feedback status is bounded and parses known choices',
    () async {
      late http.Request captured;
      final service = ChatService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'feedback_by_message': {
                'risk-1': 'comfortable',
                'risk-2': 'uncomfortable',
                'risk-3': 'pending',
              },
            }),
            200,
          );
        }),
      );

      final statuses = await service.getReceiverFeedbackStatuses(
        currentUserId: 'owner',
        contactId: 'other',
        triggeredByMessageIds: <String>['risk-1', 'risk-2', 'risk-1'],
      );
      final sent = jsonDecode(captured.body) as Map<String, dynamic>;

      expect(captured.url.path, '/api/pair/risk_feedback/status');
      expect(sent['user_id'], 'owner');
      expect(sent['contact_id'], 'other');
      expect(sent['triggered_by_msg_ids'], <String>['risk-1', 'risk-2']);
      expect(statuses, <String, String>{
        'risk-1': 'comfortable',
        'risk-2': 'uncomfortable',
      });
    },
  );

  test('submitAppeal posts sender appeal text', () async {
    late http.Request captured;
    final service = ChatService(
      client: MockClient((request) async {
        captured = request;
        return http.Response('{"status":"ok"}', 200);
      }),
    );

    await service.submitAppeal(
      triggeredByMsgId: 'real-blocked-9',
      senderId: 'owner',
      appealText: '那是誤會，我們認識很久了。',
    );
    final sent = jsonDecode(captured.body) as Map<String, dynamic>;

    expect(captured.url.path, '/api/pair/risk_appeal');
    expect(sent['triggered_by_msg_id'], 'real-blocked-9');
    expect(sent['sender_id'], 'owner');
    expect(sent['appeal_text'], '那是誤會，我們認識很久了。');
  });

  test('realtime event parses triggered_by_msg_id from risk metadata', () {
    final message = ChatMessage.fromRealtimeEvent(
      {
        '\$id': 'doc-4',
        'room_id': 'other_owner',
        'sender_id': 'other',
        'content': '有風險的訊息',
        'message_type': 'text',
        'timestamp': 1700000003,
        'metadata':
            '{"risk":{"level":"warning","delivery":"delivered","triggered_by_msg_id":"real-msg-7"}}',
      },
      currentUserId: 'owner',
      contactId: 'other',
    );

    expect(message.riskLevel, 'warning');
    expect(message.triggeredByMsgId, 'real-msg-7');
  });

  test(
    'blocked notice identifies sender and receiver from directive targets',
    () {
      final payload = <String, dynamic>{
        'message_id': 'notice-1',
        'room_id': 'other_owner',
        'sender_id': 'ai_assistant',
        'content': 'system notice',
        'message_type': 'system',
        'timestamp': 1700000004,
        'metadata': <String, dynamic>{
          'event_type': 'blocked_notice',
          'risk': <String, dynamic>{
            'level': 'blocked',
            'delivery': 'blocked',
            'sender_directive': <String, dynamic>{
              'action': 'block_message',
              'target_user_id': 'owner',
            },
            'receiver_directive': <String, dynamic>{
              'action': 'show_blocked_notice',
              'target_user_id': 'other',
            },
          },
        },
      };

      final senderView = ChatMessage.fromApiJson(
        payload,
        currentUserId: 'owner',
        contactId: 'other',
      );
      final receiverView = ChatMessage.fromApiJson(
        payload,
        currentUserId: 'other',
        contactId: 'owner',
      );

      expect(
        senderView.blockedNoticePerspective,
        BlockedNoticePerspective.sender,
      );
      expect(
        receiverView.blockedNoticePerspective,
        BlockedNoticePerspective.receiver,
      );
      expect(senderView.receiverDirective, isNull);
      expect(receiverView.receiverDirective, isNotNull);
    },
  );

  test('legacy blocked notice without targets stays neutral', () {
    final message = ChatMessage.fromRealtimeEvent(
      <String, dynamic>{
        '\$id': 'legacy-notice',
        'room_id': 'other_owner',
        'sender_id': 'ai_assistant',
        'content': 'legacy',
        'message_type': 'system',
        'timestamp': 1700000005,
        'metadata': jsonEncode(<String, dynamic>{
          'event_type': 'blocked_notice',
          'risk': <String, dynamic>{
            'level': 'blocked',
            'delivery': 'blocked',
            'triggered_by_msg_id': 'legacy-risk',
            'receiver_directive': <String, dynamic>{
              'action': 'show_blocked_notice',
            },
          },
        }),
      },
      currentUserId: 'owner',
      contactId: 'other',
    );

    expect(message.blockedNoticePerspective, BlockedNoticePerspective.unknown);
    expect(message.receiverDirective, isNull);
  });
}
