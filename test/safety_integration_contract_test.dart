import 'dart:convert';

import 'package:dating_app/services/chat_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _historyMessage({
  required String senderId,
  required Map<String, dynamic> directive,
  String messageType = 'text',
}) {
  return <String, dynamic>{
    'message_id': 'm-$senderId-$messageType',
    'room_id': 'other_owner',
    'sender_id': senderId,
    'content': 'history',
    'message_type': messageType,
    'timestamp': 1,
    'metadata': <String, dynamic>{
      'risk': <String, dynamic>{
        'triggered_by_msg_id': 'risk-1',
        'receiver_directive': directive,
      },
    },
  };
}

void main() {
  group('8/31 directive contract', () {
    test(
      'keeps valid actions in backend order and ignores unknown actions',
      () {
        final directive = InterventionDirective.tryParse(<String, dynamic>{
          'action': 'show_safety_card',
          'target_user_id': 'owner',
          'show_options': true,
          'action_options': <Map<String, String>>[
            <String, String>{'action': 'report_user', 'label': '先檢舉'},
            <String, String>{'action': 'unknown', 'label': '未知'},
            <String, String>{'action': 'dismiss', 'label': '晚點再說'},
            <String, String>{'action': 'block_user', 'label': '封鎖對方'},
            <String, String>{'action': 'leave_conversation', 'label': '離開'},
            <String, String>{'action': 'dismiss', 'label': '超過四個'},
          ],
        });

        expect(directive, isNotNull);
        expect(directive!.targetUserId, 'owner');
        expect(directive.actionOptions.map((option) => option.action), <String>[
          'report_user',
          'dismiss',
          'block_user',
          'leave_conversation',
        ]);
        expect(directive.actionOptions.map((option) => option.label), <String>[
          '先檢舉',
          '晚點再說',
          '封鎖對方',
          '離開',
        ]);
      },
    );

    test(
      'strictly targets new directives and safely bounds legacy history',
      () {
        const base = <String, dynamic>{
          'action': 'show_safety_card',
          'content': <String, dynamic>{'title': '安全提醒'},
        };

        final targeted = ChatMessage.fromApiJson(
          _historyMessage(
            senderId: 'other',
            directive: <String, dynamic>{...base, 'target_user_id': 'owner'},
          ),
          currentUserId: 'owner',
          contactId: 'other',
        );
        final wrongTarget = ChatMessage.fromApiJson(
          _historyMessage(
            senderId: 'other',
            directive: <String, dynamic>{
              ...base,
              'target_user_id': 'someone-else',
            },
          ),
          currentUserId: 'owner',
          contactId: 'other',
        );
        final legacyFromOther = ChatMessage.fromApiJson(
          _historyMessage(senderId: 'other', directive: base),
          currentUserId: 'owner',
          contactId: 'other',
        );
        final legacyFromSelf = ChatMessage.fromApiJson(
          _historyMessage(senderId: 'owner', directive: base),
          currentUserId: 'owner',
          contactId: 'other',
        );

        expect(targeted.receiverDirective, isNotNull);
        expect(wrongTarget.receiverDirective, isNull);
        expect(legacyFromOther.receiverDirective, isNotNull);
        expect(legacyFromSelf.receiverDirective, isNull);
      },
    );

    test('sender ignores a directive targeted at another user', () async {
      final service = ChatService(
        client: MockClient((_) async {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'risk_assessment': <String, dynamic>{
                'level': 'restricted',
                'delivery': 'delivered',
                'sender_directive': <String, dynamic>{
                  'action': 'show_modal_warning',
                  'target_user_id': 'someone-else',
                },
              },
            }),
            200,
          );
        }),
      );

      final result = await service.sendMessage(
        senderId: 'owner',
        receiverId: 'other',
        content: 'hello',
        clientMessageId: 'local-1',
      );

      expect(result.senderReceipt?.senderDirective, isNull);
    });
  });

  group('safety service endpoint routing', () {
    test(
      'uses distinct state, block, unblock, list, report and intervention routes',
      () async {
        final requests = <http.Request>[];
        final service = ChatService(
          client: MockClient((request) async {
            requests.add(request);
            switch (request.url.path) {
              case '/api/pair/risk_state':
                return http.Response(
                  '{"risk_level":"restricted","remaining_cooldown":41}',
                  200,
                );
              case '/api/pair/risk_block':
                return http.Response('{"status":"ok","already":true}', 200);
              case '/api/pair/risk_unblock':
                return http.Response('{"status":"ok"}', 200);
              case '/api/pair/risk_blocks':
                return http.Response(
                  '{"blocked_user_ids":["u2","u3"],"count":2}',
                  200,
                );
              case '/api/pair/risk_report_user':
                return http.Response(
                  '{"report_id":"r1","review_status":"pending"}',
                  200,
                );
              case '/api/pair/risk_report':
                return http.Response('{"status":"ok"}', 200);
              default:
                return http.Response('not found', 404);
            }
          }),
        );

        final state = await service.getRiskState(
          conversationId: 'other_owner',
          userId: 'owner',
        );
        final block = await service.blockUser(
          blockerId: 'owner',
          blockedId: 'other',
          conversationId: 'other_owner',
          source: 'intervention',
        );
        await service.unblockUser(blockerId: 'owner', blockedId: 'other');
        final blockedIds = await service.getBlockedUserIds('owner');
        final report = await service.reportUser(
          reporterId: 'owner',
          reportedId: 'other',
          conversationId: 'other_owner',
          reasonCategory: 'harassment',
          detailText: '  repeated messages  ',
          triggeredByMsgId: 'm1',
        );
        await service.submitReceiverReport(
          triggeredByMsgId: 'm1',
          receiverId: 'owner',
          reportText: '  intervention detail  ',
        );

        expect(state.riskLevel, 'restricted');
        expect(state.remainingCooldown, 41);
        expect(block.already, isTrue);
        expect(blockedIds, <String>['u2', 'u3']);
        expect(report.reportId, 'r1');
        expect(report.reviewStatus, 'pending');
        expect(requests.map((request) => request.url.path), <String>[
          '/api/pair/risk_state',
          '/api/pair/risk_block',
          '/api/pair/risk_unblock',
          '/api/pair/risk_blocks',
          '/api/pair/risk_report_user',
          '/api/pair/risk_report',
        ]);

        final blockBody = jsonDecode(requests[1].body) as Map<String, dynamic>;
        expect(blockBody['source'], 'intervention');
        final personReportBody =
            jsonDecode(requests[4].body) as Map<String, dynamic>;
        expect(personReportBody['reason_category'], 'harassment');
        expect(personReportBody['detail_text'], 'repeated messages');
        final interventionReportBody =
            jsonDecode(requests[5].body) as Map<String, dynamic>;
        expect(interventionReportBody.containsKey('reason_category'), isFalse);
        expect(interventionReportBody['report_text'], 'intervention detail');
      },
    );

    test('surfaces generic relationship 403 as a typed status error', () async {
      final service = ChatService(
        client: MockClient(
          (_) async => http.Response('{"detail":"message unavailable"}', 403),
        ),
      );

      await expectLater(
        service.sendMessage(
          senderId: 'owner',
          receiverId: 'other',
          content: 'hello',
          clientMessageId: 'local-403',
        ),
        throwsA(
          isA<ChatServiceException>()
              .having((error) => error.statusCode, 'statusCode', 403)
              .having(
                (error) => error.message,
                'message',
                'message unavailable',
              ),
        ),
      );
    });
  });
}
