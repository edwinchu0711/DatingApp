import 'dart:convert';

import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'Big Five bootstrap uses canonical chat initialization contract',
    () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response('{}', 200);
      });
      final service = MatchmakingApiService(
        baseUrl: 'http://example.test',
        client: client,
      );

      await service.initializeBigFiveProfile(
        userId: 'appwrite-user-id',
        initialInterest: '散步',
      );
      final sent = jsonDecode(captured.body) as Map<String, dynamic>;

      expect(captured.url.path, '/api/chat');
      expect(sent['user_id'], 'appwrite-user-id');
      expect(sent['state'], 'big_five');
      expect(sent['initialize'], isTrue);
      expect(sent['initial_interest'], '散步');
    },
  );
}
