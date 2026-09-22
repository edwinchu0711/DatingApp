import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/app_voice/app_voice_action_executor.dart';
import 'package:dating_app/services/app_voice/app_voice_capabilities.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_cache_store.dart';

class _MemoryAuth implements AuthService {
  @override
  Future<models.User?> getCurrentUser() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth call');
}

String _source(String kind, int codePoints) => switch (kind) {
  'chinese' => List.filled(codePoints, '靜').join(),
  'emoji' => List.filled(codePoints, '🦦').join(),
  'combining' =>
    List.filled(codePoints ~/ 2, 'e\u0301').join() +
        (codePoints.isOdd ? 'e' : ''),
  _ => throw ArgumentError(kind),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AyueV3ApiService api;
  late AppVoiceActionExecutor executor;
  late AppVoicePreferences preferences;
  late List<Map<String, dynamic>> requests;
  late Map<String, dynamic>? previousUser;
  late SessionMode previousMode;
  var rejectAfterNormalization = false;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    previousUser = AppSession.instance.user;
    previousMode = AppSession.instance.mode;
    AppSession.instance.epoch++;
    AppSession.instance.user = {r'$id': 'synthetic-voice-owner'};
    AppSession.instance.mode = SessionMode.online;
    requests = [];
    rejectAfterNormalization = false;
    api = AyueV3ApiService(
      agentJwtProvider: () async => null,
      client: MockClient((request) async {
        expect(request.url.path, '/api/profile/memories/add');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(body);
        return http.Response(
          jsonEncode(
            rejectAfterNormalization
                ? {
                    'detail': {
                      'code': 'preference_text_too_long',
                      'message': '正規化後內容過長。',
                    },
                  }
                : {
                    'status': 'success',
                    'memory': {
                      'key': 'synthetic-v2-memory',
                      'label': body['label'],
                      'stance': body['stance'],
                      'category': 'preference',
                    },
                  },
          ),
          rejectAfterNormalization ? 422 : 200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    preferences = AppVoicePreferences();
    await preferences.load();
    await preferences.setPermission('memory_write', true);
    executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _MemoryAuth(),
      ayueV3: api,
      preferences: preferences,
    );
  });

  tearDown(() {
    executor.clearVoiceSessionState();
    api.dispose();
    AppCache.instanceForTesting = null;
    AppSession.instance.user = previousUser;
    AppSession.instance.mode = previousMode;
  });

  AppVoiceAction action(Object? label, {bool confirmed = true}) =>
      AppVoiceAction(
        actionId: 'synthetic-memory-action',
        intent: 'memory.add',
        arguments: {'label': label, 'stance': 'like'},
        confirmed: confirmed,
      );

  test('generated voice semantic input contract is 500 code points', () {
    final properties =
        appVoiceActionArgumentSchemas['memory.add']!['properties']
            as Map<String, dynamic>;
    expect((properties['label'] as Map<String, dynamic>)['maxLength'], 500);
  });

  for (final kind in ['chinese', 'emoji', 'combining']) {
    for (final count in [40, 41, 499, 500, 501]) {
      test('$kind input preserves raw $count-code-point boundary', () async {
        final label = _source(kind, count);
        expect(label.runes.length, count);
        final result = await executor.execute(action(label));
        expect(result.success, count <= 500, reason: result.message);
        if (count <= 500) {
          expect(requests, hasLength(1));
          expect(requests.single['label'], label);
          expect(requests.single['user_id'], 'synthetic-voice-owner');
        } else {
          expect(requests, isEmpty);
        }
      });
    }
  }

  test(
    'long qualifier and surrounding whitespace reach API unchanged',
    () async {
      const label =
          '  Walking through quiet historical gardens with step-free wheelchair '
          'access and no guided tours  ';
      final result = await executor.execute(action(label));
      expect(result.success, isTrue, reason: result.message);
      expect(requests.single['label'], label);
    },
  );

  test(
    '500 code points including whitespace are preserved, not trimmed',
    () async {
      final label = ' ${_source('chinese', 499)}';
      final result = await executor.execute(action(label));
      expect(result.success, isTrue, reason: result.message);
      expect(requests.single['label'], label);
    },
  );

  test('trim cannot launder a raw 501-code-point input', () async {
    final label = ' ${_source('chinese', 500)}';
    expect(label.trim().runes.length, 500);
    final result = await executor.execute(action(label));
    expect(result.success, isFalse);
    expect(requests, isEmpty);
  });

  for (final invalid in [
    null,
    42,
    '',
    '   ',
    String.fromCharCode(0xD800),
    String.fromCharCode(0xDFFF),
  ]) {
    test(
      'rejects invalid input ${invalid.runtimeType} ${invalid.hashCode}',
      () async {
        final result = await executor.execute(action(invalid));
        expect(result.success, isFalse);
        expect(requests, isEmpty);
      },
    );
  }

  test('unconfirmed memory action never sends a request', () async {
    final result = await executor.execute(
      action(_source('chinese', 41), confirmed: false),
    );
    expect(result.success, isFalse);
    expect(requests, isEmpty);
  });

  test(
    'memory permission remains required before sending full input',
    () async {
      await preferences.setPermission('memory_write', false);
      final result = await executor.execute(action(_source('emoji', 500)));
      expect(result.success, isFalse);
      expect(result.errorCode, 'permission_denied');
      expect(requests, isEmpty);
    },
  );

  test('server retains authority over normalization expansion', () async {
    rejectAfterNormalization = true;
    final label = List.filled(167, '\uFB03').join();
    expect(label.runes.length, 167); // NFKC expands this to 501 code points.
    final result = await executor.execute(action(label));
    expect(requests, hasLength(1));
    expect(requests.single['label'], label);
    expect(result.success, isFalse);
  });
}
