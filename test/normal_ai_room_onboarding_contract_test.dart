import 'dart:convert';
import 'dart:io';

import 'package:dating_app/pages/match_chat_page.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'normal AI rooms send their room id to the onboarding ensure endpoint',
    () async {
      late http.Request request;
      final service = AyueV3ApiService(
        baseUrl: 'http://example.test',
        client: MockClient((incoming) async {
          request = incoming;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'version': 2,
                'created': false,
                'message': {
                  'message_id': 'system-event:room-intro',
                  'content': '嗨，我是阿月。',
                  'sender_id': 'ai_assistant',
                  'message_type': 'text',
                },
              }),
            ),
            200,
          );
        }),
      );

      final result = await service.ensurePublicAyueOnboarding(
        'owner',
        aiRoomId: 'ai_room::owner::normal',
      );
      expect(request.url.path, '/api/public-ayue/onboarding/ensure');
      expect(jsonDecode(request.body), {
        'user_id': 'owner',
        'ai_room_id': 'ai_room::owner::normal',
      });
      expect(result.messageId, 'system-event:room-intro');
      service.dispose();
    },
  );

  test(
    'client eligibility includes normal rooms and excludes Hub, proposal, and pair ids',
    () {
      expect(isPublicAyueOnboardingRoom(null), isTrue);
      expect(isPublicAyueOnboardingRoom(''), isTrue);
      expect(isPublicAyueOnboardingRoom('ai_room::owner::normal'), isTrue);
      expect(isPublicAyueOnboardingRoom('ai_room::owner::match_hub'), isFalse);
      expect(
        isPublicAyueOnboardingRoom('ai_room::owner::proposal::match-1'),
        isFalse,
      );
      expect(isPublicAyueOnboardingRoom('owner_peer'), isFalse);
    },
  );

  test(
    'normal-room initializer owns the ensure call while AI Hub/proposal paths do not',
    () {
      final source = File('lib/pages/match_chat_page.dart').readAsStringSync();
      final aiStart = source.indexOf('Future<void> _initializeAiRoom');
      final aiEnd = source.indexOf('Future<void> _loadAiRooms', aiStart);
      expect(aiStart, greaterThan(0));
      expect(aiEnd, greaterThan(aiStart));
      final aiRoom = source.substring(aiStart, aiEnd);
      expect(aiRoom, contains('isPublicAyueOnboardingRoom(roomId)'));
      expect(aiRoom, contains('aiRoomId: roomId'));
      expect(aiRoom, contains('_mergePublicAyueOnboarding'));
      expect(source, contains("!normalized.endsWith('::match_hub')"));
      expect(source, contains("!normalized.contains('::proposal::')"));
    },
  );
}
