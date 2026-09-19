import 'dart:convert';

import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _streamResponse(Map<String, dynamic> response) {
  return http.Response.bytes(
    utf8.encode('${jsonEncode({'type': 'final', 'response': response})}\n'),
    200,
    headers: {'content-type': 'application/x-ndjson; charset=utf-8'},
  );
}

void main() {
  test('final response decodes pending prompt and resolved choice', () {
    final response = AyueV3FinalResponse.fromJson({
      'reply': '要開始嗎？',
      'choice_prompt': {
        'id': 'choice-new',
        'state': 'pending',
        'selected': null,
        'expires_at': 4102444800,
      },
      'choice_resolution': {
        'id': 'choice-old',
        'state': 'superseded',
        'selected': null,
        'expires_at': 4102444700,
      },
    });

    expect(response.choicePrompt?.id, 'choice-new');
    expect(response.choicePrompt?.state, 'pending');
    expect(response.choiceResolution?.id, 'choice-old');
    expect(response.choiceResolution?.state, 'superseded');
  });

  test('final response decodes the private relationship memory entry', () {
    final response = AyueV3FinalResponse.fromJson({
      'reply': '你可以從這裡查看。',
      'relationship_memory_entry': {
        'kind': 'relationship_memory_entry',
        'title': '我記得的相處線索',
        'summary': '進去確認，也可以修改或撤銷。',
        'label': '查看記憶',
        'placement': 'after_reply',
      },
    });

    expect(response.relationshipMemoryEntry?['title'], '我記得的相處線索');
    expect(response.relationshipMemoryEntry?['placement'], 'after_reply');
  });

  test(
    'final response decodes interaction layout and server display facts',
    () {
      final response = AyueV3FinalResponse.fromJson({
        'reply': '你確認一下。',
        'messages': ['你確認一下。'],
        'interaction_blocks_v1': [
          {'type': 'text', 'message_index': 0},
          {'type': 'confirmation', 'slot': 'primary_write_confirmation'},
        ],
        'choice_prompt': {
          'id': 'choice-calendar',
          'state': 'pending',
          'expires_at': 4102444800,
          'display': {
            'title': '確認行事曆變更',
            'summary': '9/19 19:00–20:00 晚餐',
            'consequence': '確認後才會寫入行事曆',
          },
        },
      });

      expect(response.interactionBlocksV1, hasLength(2));
      expect(response.choicePrompt?.display?['title'], '確認行事曆變更');
      expect(
        AyueChatChoice.tryParse(
          response.choicePrompt?.toJson(),
        )?.display?['summary'],
        contains('晚餐'),
      );
    },
  );

  test(
    'public button action sends typed fields without conversation text',
    () async {
      late http.Request captured;
      final service = AyueV3ApiService(
        baseUrl: 'http://example.test',
        client: MockClient((request) async {
          captured = request;
          return _streamResponse({'reply': '已開始'});
        }),
      );

      await service
          .streamPublicMessage(
            userId: 'owner',
            message: '',
            choiceId: 'choice-1',
            choiceAction: 'confirm',
          )
          .toList();
      final body = jsonDecode(captured.body) as Map<String, dynamic>;

      expect(captured.url.path, '/api/direct_chat/stream');
      expect(body['message'], '');
      expect(body['choice_id'], 'choice-1');
      expect(body['choice_action'], 'confirm');
    },
  );

  test('private button action stays on the isolated private stream', () async {
    late http.Request captured;
    final service = AyueV3ApiService(
      baseUrl: 'http://example.test',
      client: MockClient((request) async {
        captured = request;
        return _streamResponse({'reply': '先不通知對方'});
      }),
    );

    await service
        .streamPrivateMessage(
          userId: 'owner',
          otherId: 'other',
          message: '',
          choiceId: 'choice-2',
          choiceAction: 'cancel',
        )
        .toList();
    final body = jsonDecode(captured.body) as Map<String, dynamic>;

    expect(captured.url.path, '/api/mediator/private/stream');
    expect(body['other_id'], 'other');
    expect(body['choice_id'], 'choice-2');
    expect(body['choice_action'], 'cancel');
  });
}
