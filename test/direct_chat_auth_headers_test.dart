import 'dart:convert';

import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/appwrite_jwt_provider.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Map<String, dynamic>? previousUser;
  late SessionMode previousMode;
  late AppwriteJwtProvider? previousProvider;
  var loads = 0;

  setUp(() {
    previousUser = AppSession.instance.user;
    previousMode = AppSession.instance.mode;
    previousProvider = AppwriteJwtProvider.instanceForTesting;
    loads = 0;
    AppSession.instance.user = <String, dynamic>{r'$id': 'owner-a'};
    AppSession.instance.mode = SessionMode.online;
    AppwriteJwtProvider.instanceForTesting = AppwriteJwtProvider(
      loader: () async {
        loads++;
        return 'offline-owner-jwt';
      },
    );
  });

  tearDown(() {
    AppwriteJwtProvider.instanceForTesting = previousProvider;
    AppSession.instance.user = previousUser;
    AppSession.instance.mode = previousMode;
  });

  test(
    'both existing direct-chat POST transports attach the owner JWT',
    () async {
      final captured = <http.Request>[];
      final client = SessionHttpClient(
        MockClient((request) async {
          captured.add(request);
          return http.Response('{}', 200);
        }),
      );
      addTearDown(client.close);
      final body = jsonEncode(<String, String>{
        'user_id': 'owner-a',
        'contact_id': 'contact-b',
        'message': 'offline message',
      });
      for (final path in ['/api/direct_chat', '/api/direct_chat/stream']) {
        await client.post(
          Uri.parse('https://service.misproject.us.ci$path'),
          headers: const {'Content-Type': 'application/json'},
          body: body,
        );
      }
      expect(captured, hasLength(2));
      expect(loads, 1);
      for (final request in captured) {
        expect(request.headers['Authorization'], 'Bearer offline-owner-jwt');
        expect(jsonDecode(request.body)['user_id'], 'owner-a');
      }
    },
  );

  test(
    'the pair-chat adapter preserves payload and sends authenticated headers',
    () async {
      late http.Request captured;
      final client = SessionHttpClient(
        MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'reply': '',
              'risk_assessment': {'level': 'safe', 'delivery': 'delivered'},
            }),
            200,
          );
        }),
      );
      final chat = ChatService(client: client);
      addTearDown(chat.dispose);
      await chat.sendMessage(
        senderId: 'owner-a',
        receiverId: 'contact-b',
        content: 'offline message',
        clientMessageId: 'offline-attempt',
      );
      expect(captured.headers['Authorization'], 'Bearer offline-owner-jwt');
      final sent = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(sent['user_id'], 'owner-a');
      expect(sent['contact_id'], 'contact-b');
      expect(sent['client_message_id'], 'offline-attempt');
    },
  );

  test(
    'a signed-out direct-chat request never reaches the HTTP transport',
    () async {
      AppSession.instance.user = null;
      AppSession.instance.mode = SessionMode.signedOut;
      var sent = 0;
      final client = SessionHttpClient(
        MockClient((_) async {
          sent++;
          return http.Response('{}', 200);
        }),
      );
      addTearDown(client.close);
      await expectLater(
        client.post(
          Uri.parse('https://service.misproject.us.ci/api/direct_chat'),
        ),
        throwsStateError,
      );
      expect(sent, 0);
      expect(loads, 0);
    },
  );
}
