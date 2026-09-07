import 'dart:convert';
import 'dart:io';

import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'ensure endpoint posts the account id and parses its stable message',
    () async {
      late http.Request request;
      final service = AyueV3ApiService(
        baseUrl: 'http://example.test',
        client: MockClient((incoming) async {
          request = incoming;
          return http.Response(
            jsonEncode({
              'version': 2,
              'created': true,
              'message': {
                'message_id': 'system-event:onboarding-v2',
                'sender_id': 'ai_assistant',
                'content': '嗨，我是阿月。',
                'message_type': 'text',
                'metadata': {'onboarding_version': 2},
                'timestamp': 1788700000,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final result = await service.ensurePublicAyueOnboarding('owner');
      expect(request.method, 'POST');
      expect(request.url.path, '/api/public-ayue/onboarding/ensure');
      expect(jsonDecode(request.body), {'user_id': 'owner'});
      expect(result.version, 2);
      expect(result.created, isTrue);
      expect(result.messageId, 'system-event:onboarding-v2');
      expect(result.message?['content'], '嗨，我是阿月。');
      service.dispose();
    },
  );

  test(
    'client onboarding trigger is limited to the normal room and merges by id',
    () {
      final chat = File('lib/pages/match_chat_page.dart').readAsStringSync();
      final legacyStart = chat.indexOf('Future<void> _initializeLegacyRoom');
      final aiStart = chat.indexOf('Future<void> _initializeAiRoom');
      expect(legacyStart, greaterThan(0));
      expect(aiStart, greaterThan(legacyStart));
      final legacy = chat.substring(legacyStart, aiStart);
      expect(legacy, contains('_requestPublicAyueOnboarding(userId)'));
      expect(legacy, contains('_mergePublicAyueOnboarding'));
      expect(legacy, contains("rawMessage['message_id']"));
      expect(legacy, contains('existingIndex'));

      final aiRoomEnd = chat.indexOf('Future<void> _loadAiRooms', aiStart);
      expect(aiRoomEnd, greaterThan(aiStart));
      final aiRoom = chat.substring(aiStart, aiRoomEnd);
      expect(aiRoom, contains('isPublicAyueOnboardingRoom(roomId)'));
      expect(aiRoom, contains('aiRoomId: roomId'));

      final init = chat.substring(0, legacyStart);
      expect(
        init,
        contains("widget.aiRoomId?.endsWith('::match_hub') == true"),
      );
      expect(
        init,
        contains("widget.aiRoomId != null && widget.aiRoomId!.isNotEmpty"),
      );
      expect(init, contains(r'_initializeAiRoom(user.$id)'));

      final main = File('lib/pages/main_page.dart').readAsStringSync();
      expect(main, isNot(contains('_showOnboardingIfNeeded')));
      expect(main, isNot(contains('showAppOnboardingDialog')));
    },
  );
}
