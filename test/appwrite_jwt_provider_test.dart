import 'dart:async';
import 'dart:convert';

import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/appwrite_jwt_provider.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/google_calendar_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _jwt(DateTime expiresAt, {int generation = 1}) {
  String part(Map<String, Object> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${part(const {'alg': 'HS256', 'typ': 'JWT'})}.'
      '${part({'exp': expiresAt.millisecondsSinceEpoch ~/ 1000, 'gen': generation})}.'
      'signature';
}

void main() {
  test(
    'shares one JWT until its refresh window and rotates with session',
    () async {
      var now = DateTime.utc(2026, 9, 13, 12);
      var session = const AppwriteJwtSession(
        userId: 'owner-a',
        epoch: 7,
        online: true,
      );
      var loads = 0;
      final provider = AppwriteJwtProvider(
        now: () => now,
        sessionProvider: () => session,
        loader: () async {
          loads++;
          return _jwt(now.add(const Duration(minutes: 15)), generation: loads);
        },
      );

      final first = await provider.getJwt();
      expect(await provider.getJwt(), first);
      expect(loads, 1);

      now = now.add(const Duration(minutes: 14, seconds: 1));
      final refreshed = await provider.getJwt();
      expect(refreshed, isNot(first));
      expect(loads, 2);

      session = const AppwriteJwtSession(
        userId: 'owner-b',
        epoch: 8,
        online: true,
      );
      expect(await provider.getJwt(), isNot(refreshed));
      expect(loads, 3);
    },
  );

  test('coalesces concurrent JWT requests into one Appwrite call', () async {
    final now = DateTime.utc(2026, 9, 13, 12);
    final pending = Completer<String>();
    var loads = 0;
    final provider = AppwriteJwtProvider(
      now: () => now,
      sessionProvider: () =>
          const AppwriteJwtSession(userId: 'owner', epoch: 1, online: true),
      loader: () {
        loads++;
        return pending.future;
      },
    );

    final first = provider.getJwt();
    final second = provider.getJwt();
    expect(loads, 1);
    pending.complete(_jwt(now.add(const Duration(minutes: 15))));

    expect(await first, await second);
    expect(loads, 1);
  });

  test(
    'never creates or reuses a JWT outside an online owner session',
    () async {
      var loads = 0;
      final provider = AppwriteJwtProvider(
        sessionProvider: () =>
            const AppwriteJwtSession(userId: null, epoch: 2, online: false),
        loader: () async {
          loads++;
          return 'must-not-run';
        },
      );

      await expectLater(provider.getJwt(), throwsStateError);
      expect(loads, 0);
    },
  );

  test('Google Calendar and matching Ayue reuse the same owner JWT', () async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = <String, dynamic>{r'$id': 'owner'};
    AppSession.instance.mode = SessionMode.online;
    var loads = 0;
    AppwriteJwtProvider.instanceForTesting = AppwriteJwtProvider(
      sessionProvider: () =>
          const AppwriteJwtSession(userId: 'owner', epoch: 1, online: true),
      loader: () async {
        loads++;
        return 'shared-owner-jwt';
      },
    );
    addTearDown(() {
      AppwriteJwtProvider.instanceForTesting = null;
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });

    late http.Request googleRequest;
    final google = GoogleCalendarApiService(
      client: MockClient((request) async {
        googleRequest = request;
        return http.Response(
          jsonEncode(<String, Object>{'state': 'connected', 'connected': true}),
          200,
        );
      }),
    );
    await google.getStatus();

    late http.Request ayueRequest;
    final ayue = AyueV3ApiService(
      client: MockClient((request) async {
        ayueRequest = request;
        return http.Response.bytes(
          utf8.encode(
            '${jsonEncode({
              'type': 'final',
              'response': {'reply': '完成'},
            })}\n',
          ),
          200,
        );
      }),
    );
    await ayue
        .streamPublicMessage(userId: 'owner', message: '我有什麼行程？')
        .toList();

    expect(loads, 1);
    expect(googleRequest.headers['Authorization'], 'Bearer shared-owner-jwt');
    expect(ayueRequest.headers['Authorization'], 'Bearer shared-owner-jwt');
  });
}
