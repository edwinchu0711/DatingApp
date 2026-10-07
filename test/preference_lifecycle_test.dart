import 'dart:async';
import 'dart:convert';
import 'package:dating_app/pages/ayue_memory_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/preference_lifecycle_models.dart';
import 'package:dating_app/services/preference_lifecycle_errors.dart';
import 'package:dating_app/services/profile_form_validation.dart';
import 'package:dating_app/widgets/preference_lifecycle_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'support/memory_cache_store.dart';

const owner = 'future-enabled-owner';
Map<String, dynamic> sourceJson({
  bool legacy = true,
  bool empty = false,
  bool enabled = true,
  bool keys = true,
  int count = 2,
}) {
  final items = empty
      ? <Map<String, dynamic>>[]
      : [
          for (var i = 0; i < count; i++)
            {
              if (keys) 'key': 'opaque-server-reference-$i',
              'text': i == 0 ? '完整喜好，保留尾端限制' : '完整的不喜歡 $i',
              'polarity': i == 0 ? 'PREFERS' : 'AVOIDS',
              'identity_status': legacy ? 'legacy_unconfirmed' : 'verified_v2',
            },
        ];
  return {
    'status': legacy && !empty ? 'confirmation_required' : 'current',
    'complete': true,
    'revision': 4,
    'bootstrap_enabled': enabled,
    'source_token': 'opaque-source-receipt',
    'items': items,
    'prefers': [
      for (final item in items)
        if (item['polarity'] == 'PREFERS') item['text'],
    ],
    'avoids': [
      for (final item in items)
        if (item['polarity'] == 'AVOIDS') item['text'],
    ],
  };
}

http.Response jsonResponse(Object body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json'},
    );
PreferencePreview preview({int revision = 4}) => PreferencePreview(
  receipt: 'server-signed-preview',
  operationId: 'operation-one',
  snapshotHash: 'server-snapshot',
  planHash: 'server-plan',
  revision: revision,
  expiresAt: DateTime.now().add(const Duration(minutes: 5)),
  prefers: ['伺服器完整喜好'],
  avoids: ['伺服器完整不喜歡'],
  retiredAssociations: 2,
);
const consent = PreferenceConsent(
  confirmItems: true,
  completeSet: true,
  reviewedPrefers: true,
  reviewedAvoids: true,
  retireLegacy: true,
);

class LifecycleApi extends AyueV3ApiService {
  Map<String, dynamic> source = sourceJson();
  int reads = 0, previews = 0, commits = 0, statusReads = 0, reconciles = 0;
  Object? previewError, commitError;
  bool pending = false;
  final writes = <Map<String, dynamic>>[];
  List<String>? submittedPrefers, submittedAvoids;
  @override
  Future<List<AyueRelationshipMemory>> getRelationshipMemories(
    String userId, {
    String? otherUserId,
  }) async => [];
  @override
  Future<PreferenceSource> getPreferenceSource(String userId) async {
    expect(userId, owner);
    reads++;
    return PreferenceSource.fromJson(source);
  }

  @override
  Future<PreferencePreview> previewPreferences({
    required String userId,
    required PreferenceSource source,
    required List<String> prefers,
    required List<String> avoids,
  }) async {
    previews++;
    submittedPrefers = List.of(prefers);
    submittedAvoids = List.of(avoids);
    expect(source.receipt, 'opaque-source-receipt');
    if (previewError != null) throw previewError!;
    return preview();
  }

  @override
  Future<PreferenceOperation> commitPreferences({
    required String userId,
    required PreferencePreview preview,
    required PreferenceConsent consent,
  }) async {
    commits++;
    expect(consent.complete, isTrue);
    expect(preview.receipt, 'server-signed-preview');
    if (commitError != null) throw commitError!;
    if (pending) {
      return PreferenceOperation(
        preview.operationId,
        'reconciliation_required',
      );
    }
    source = sourceJson(legacy: false);
    return PreferenceOperation(preview.operationId, 'committed');
  }

  @override
  Future<PreferenceOperation> preferenceOperation(
    String userId,
    String operationId, {
    bool reconcile = false,
  }) async {
    if (reconcile) {
      reconciles++;
    } else {
      statusReads++;
    }
    source = sourceJson(legacy: false);
    return PreferenceOperation(operationId, 'committed');
  }

  @override
  Future<AyueProfileMemory> addProfileMemory({
    required String userId,
    required String label,
    required String stance,
    required String requestId,
  }) async {
    writes.add({'label': label, 'stance': stance, 'request_id': requestId});
    source = sourceJson(legacy: false, count: 1);
    return AyueProfileMemory(
      key: 'from-server',
      label: label,
      stance: stance,
      category: 'preference',
      embeddingStatus: 'pending',
    );
  }

  @override
  Future<void> correctProfileMemory({
    required String userId,
    required String key,
    required String value,
  }) async {
    writes.add({'key': key, 'value': value, 'action': 'correct'});
  }

  @override
  Future<void> disableProfileMemory({
    required String userId,
    required String key,
  }) async {
    writes.add({'key': key, 'action': 'disable'});
    source = sourceJson(empty: true);
  }
}

Future<void> openPage(WidgetTester tester, LifecycleApi api) async {
  await tester.pumpWidget(
    MaterialApp(
      home: AyueMemoryPage(userId: owner, api: api),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  final found = find.text(text).last;
  await tester.ensureVisible(found);
  await tester.tap(found);
  await tester.pumpAndSettle();
}

Future<void> preferenceAction(WidgetTester tester, String action) async {
  final menu = find.byKey(const ValueKey('preference-menu-0'));
  await tester.ensureVisible(menu);
  await tester.tap(menu);
  await tester.pumpAndSettle();
  await tapText(tester, action);
}

Future<void> acceptChecks(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    final checkbox = find.byType(CheckboxListTile).at(i);
    await tester.ensureVisible(checkbox);
    await tester.pumpAndSettle();
    // The unified page has one outer scroll view for both sections.
    await tester.ensureVisible(checkbox);
    await tester.pumpAndSettle();
    expect(checkbox.hitTestable(), findsOneWidget);
    await tester.tap(checkbox);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppSession.instance.user = {r'$id': owner};
    AppSession.instance.mode = SessionMode.online;
    AppSession.instance.epoch++;
    AppCache.instance.allow(owner);
  });
  tearDown(() {
    AppSession.instance.user = null;
    AppSession.instance.epoch++;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  test(
    'source requires explicit both polarities; no guessed AVOIDS or action identity',
    () {
      expect(
        () => PreferenceSource.fromJson(sourceJson()..remove('avoids')),
        throwsFormatException,
      );
      expect(
        () => PreferenceSource.fromJson(sourceJson()..['complete'] = false),
        throwsFormatException,
      );
      final old = PreferenceSource.fromJson(sourceJson(keys: false));
      expect(old.items.every((x) => !x.actionable), isTrue);
      final full = PreferenceSource.fromJson(
        sourceJson(legacy: false, count: 64),
      );
      expect(full.items, hasLength(64));
      expect(full.items.last.key, 'opaque-server-reference-63');
    },
  );
  test('Unicode and complete-set resource limits do not truncate or split', () {
    expect(PreferenceInput.validate('😀' * 500), isNull);
    expect(PreferenceInput.validate('😀' * 501), isNotNull);
    expect(PreferenceInput.validate('x' * 501), isNotNull);
    expect(
      PreferenceInput.validateSet(List.generate(11, (i) => 'Reading $i'), []),
      isNull,
    );
    expect(
      PreferenceInput.validateSet(List.filled(65, 'Reading'), []),
      isNotNull,
    );
    expect(
      PreferenceInput.validateSet(List.filled(12, '喜' * 490), []),
      isNotNull,
    );
    expect(ProfileFormValidation.interest('😀' * 120), isNull);
    expect(ProfileFormValidation.interest('😀' * 121), isNotNull);
  });
  test(
    'strict owner API sends full text and receives only server v2 identity; pending is success',
    () async {
      final text = '😀' * 500;
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'owner-proof',
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer owner-proof');
          expect(request.followRedirects, isFalse);
          final body = jsonDecode(request.body) as Map;
          expect(body.keys.toSet(), {
            'user_id',
            'label',
            'stance',
            'request_id',
          });
          expect(body['label'], text);
          expect(body['user_id'], owner);
          return jsonResponse({
            'memory': {
              'key': 'opaque-issued-by-server',
              'label': 'short display',
              'semantic_text': text,
              'canonicalization_version': 'v2',
              'fidelity_status': 'complete',
              'stance': 'like',
              'embedding_status': 'pending',
            },
          });
        }),
      );
      addTearDown(api.dispose);
      final saved = await api.addProfileMemory(
        userId: owner,
        label: text,
        stance: 'like',
        requestId: 'explicit-test-request',
      );
      expect(saved.label, text);
      expect(saved.embeddingStatus, 'pending');
      expect(saved.key, 'opaque-issued-by-server');
    },
  );
  test(
    'opaque correction/delete and receipt commit are owner authenticated',
    () async {
      final calls = <http.Request>[];
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'jwt',
        client: MockClient((r) async {
          calls.add(r);
          expect(r.headers['Authorization'], 'Bearer jwt');
          return jsonResponse(
            r.url.path.endsWith('/commit')
                ? {'operation_id': 'operation-one', 'status': 'committed'}
                : {'status': 'success', 'key': 'new-server-key'},
          );
        }),
      );
      addTearDown(api.dispose);
      await api.correctProfileMemory(
        userId: owner,
        key: 'opaque-key',
        value: 'Complete new text',
      );
      await api.disableProfileMemory(userId: owner, key: 'opaque-key');
      await api.commitPreferences(
        userId: owner,
        preview: preview(),
        consent: consent,
      );
      expect(jsonDecode(calls[0].body), {
        'user_id': owner,
        'key': 'opaque-key',
        'action': 'correct',
        'value': 'Complete new text',
      });
      expect(jsonDecode(calls[1].body), {
        'user_id': owner,
        'key': 'opaque-key',
        'action': 'disable',
      });
      expect(jsonDecode(calls[2].body), {
        'preview_token': 'server-signed-preview',
        'consent': consent.toJson(),
      });
    },
  );
  test(
    '401 retains typed code and unknown error never implies migration',
    () async {
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'jwt',
        client: MockClient(
          (_) async => jsonResponse({
            'detail': {'code': 'appwrite_authentication_failed'},
          }, 401),
        ),
      );
      addTearDown(api.dispose);
      try {
        await api.getPreferenceSource(owner);
        fail('expected 401');
      } on AyueV3ApiException catch (e) {
        expect(e.code, 'appwrite_authentication_failed');
        expect(preferenceErrorMessage(e), contains('重新登入'));
      }
      expect(
        preferenceErrorMessage(
          const AyueV3ApiException('', code: 'profile_missing_or_ambiguous'),
        ),
        contains('不能繼續提交'),
      );
    },
  );
  test(
    'no JWT, other owner or untrusted origin never sends preference write',
    () async {
      var sent = 0;
      final client = MockClient((_) async {
        sent++;
        return jsonResponse({});
      });
      final api = AyueV3ApiService(
        agentJwtProvider: () async => null,
        client: client,
      );
      await expectLater(
        api.disableProfileMemory(userId: owner, key: 'server-key'),
        throwsA(isA<AyueV3ApiException>()),
      );
      await expectLater(
        api.getPreferenceSource('different-owner'),
        throwsA(isA<AyueV3ApiException>()),
      );
      final other = AyueV3ApiService(
        baseUrl: 'https://untrusted.invalid',
        agentJwtProvider: () async => 'jwt',
        client: client,
      );
      await expectLater(
        other.getPreferenceSource(owner),
        throwsA(isA<AyueV3ApiException>()),
      );
      expect(sent, 0);
      api.dispose();
    },
  );
  test('account change while acquiring proof cancels write', () async {
    final jwt = Completer<String?>();
    var sent = 0;
    final api = AyueV3ApiService(
      agentJwtProvider: () => jwt.future,
      client: MockClient((_) async {
        sent++;
        return jsonResponse({});
      }),
    );
    final request = api.disableProfileMemory(userId: owner, key: 'server-key');
    AppSession.instance.epoch++;
    jwt.complete('old-owner-proof');
    await expectLater(request, throwsA(isA<AyueV3ApiException>()));
    expect(sent, 0);
    api.dispose();
  });
  test(
    'future enabled requester forwards intent only; no canary membership or validator reinterpretation',
    () async {
      var count = 0;
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'jwt',
        client: MockClient((r) async {
          final b = jsonDecode(r.body) as Map;
          expect(b['user_id'], owner);
          expect(b['confirmed'], isTrue);
          expect((b['search_context'] as Map).keys.toSet(), {
            'search_intent',
            'normalized_topic',
            'query_text',
          });
          count++;
          return jsonResponse({'status': 'queued'});
        }),
      );
      for (final topic in ['exact', 'related', 'unrelated', 'partial-error']) {
        expect(
          await api.requestMatchSearch(
            userId: owner,
            confirmed: true,
            searchContext: {
              'search_intent': 'preference',
              'normalized_topic': topic,
              'query_text': topic,
            },
          ),
          'queued',
        );
      }
      expect(count, 4);
      api.dispose();
    },
  );
  testWidgets(
    'legacy full source requires server preview and five explicit unchecked consents',
    (tester) async {
      final api = LifecycleApi();
      await openPage(tester, api);
      expect(find.text('完整喜好，保留尾端限制'), findsWidgets);
      expect(api.commits, 0);
      await tapText(tester, '確認這是完整偏好 — 檢視變更');
      expect(api.previews, 1);
      expect(api.submittedAvoids, ['完整的不喜歡 1']);
      expect(find.text('伺服器完整喜好'), findsOneWidget);
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .every((w) => w.value == false),
        isTrue,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, '確認完整集合並儲存'),
            )
            .onPressed,
        isNull,
      );
      await acceptChecks(tester);
      await tapText(tester, '確認完整集合並儲存');
      expect(api.commits, 1);
      expect(find.textContaining('完整偏好已儲存'), findsOneWidget);
    },
  );
  testWidgets('stale preview refetches source and never commits', (
    tester,
  ) async {
    final api = LifecycleApi()
      ..previewError = const AyueV3ApiException(
        '',
        statusCode: 409,
        code: 'stale_source',
      );
    await openPage(tester, api);
    await tapText(tester, '確認這是完整偏好 — 檢視變更');
    expect(api.reads, 2);
    expect(api.commits, 0);
    expect(find.textContaining('請再次檢視與確認'), findsOneWidget);
  });
  testWidgets(
    'EMPTY skips migration and saves first preference without waiting for embedding',
    (tester) async {
      final api = LifecycleApi()..source = sourceJson(empty: true);
      await openPage(tester, api);
      expect(find.text('確認這是完整偏好 — 檢視變更'), findsNothing);
      await tapText(tester, '新增偏好');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('喜歡').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('preference-text')),
        '完整新偏好，保留限制',
      );
      await tapText(tester, '儲存內容');
      expect(api.writes.single['label'], '完整新偏好，保留限制');
      expect(find.textContaining('偏好已儲存'), findsOneWidget);
      expect(api.commits, 0);
    },
  );
  testWidgets('edit and delete echo server key, never delete shared identity', (
    tester,
  ) async {
    final api = LifecycleApi()..source = sourceJson(legacy: false, count: 1);
    await openPage(tester, api);
    await preferenceAction(tester, '編輯');
    await tester.enterText(find.byKey(const Key('preference-text')), '新的完整偏好');
    await tapText(tester, '儲存內容');
    expect(api.writes.single, {
      'key': 'opaque-server-reference-0',
      'value': '新的完整偏好',
      'action': 'correct',
    });
    await preferenceAction(tester, '刪除');
    expect(api.writes, hasLength(1));
    await tapText(tester, '刪除我的偏好');
    expect(api.writes.last, {
      'key': 'opaque-server-reference-0',
      'action': 'disable',
    });
  });
  testWidgets('old keyless source and bootstrap-disabled source fail closed', (
    tester,
  ) async {
    final api = LifecycleApi()
      ..source = sourceJson(enabled: false, keys: false);
    await openPage(tester, api);
    expect(find.textContaining('目前尚未開放'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, '確認這是完整偏好 — 檢視變更'),
          )
          .onPressed,
      isNull,
    );
    expect(find.text('修改偏好'), findsNothing);
    expect(find.text('刪除我的偏好'), findsNothing);
    expect(api.commits, 0);
  });
  testWidgets(
    'unknown commit outcome can only query/reconcile, never repeat commit',
    (tester) async {
      final api = LifecycleApi()
        ..commitError = TimeoutException('lost response');
      await openPage(tester, api);
      await tapText(tester, '確認這是完整偏好 — 檢視變更');
      await acceptChecks(tester);
      await tapText(tester, '確認完整集合並儲存');
      expect(api.commits, 1);
      expect(find.textContaining('不會重複提交'), findsOneWidget);
      await tapText(tester, '查詢處理狀態');
      expect(api.commits, 1);
      expect(api.statusReads, 1);
    },
  );
  testWidgets(
    'first-use prompt does not block search and EMPTY has no migration prompt',
    (tester) async {
      final api = LifecycleApi();
      await tester.pumpWidget(
        MaterialApp(
          home: PreferenceLifecyclePrompt(
            userId: owner,
            api: api,
            child: const Scaffold(body: Text('搜尋仍可使用')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('搜尋仍可使用'), findsOneWidget);
      expect(find.text('檢視完整偏好'), findsOneWidget);
      expect(api.commits, 0);
      await tapText(tester, '稍後再說');
      expect(find.text('檢視完整偏好'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      api.source = sourceJson(empty: true);
      await tester.pumpWidget(
        MaterialApp(
          home: PreferenceLifecyclePrompt(
            userId: owner,
            api: api,
            child: const SizedBox(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('檢視完整偏好'), findsNothing);
    },
  );

  test(
    'profile reader uses the full owner source, not the 12-item cache',
    () async {
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'owner-proof',
        client: MockClient((r) async {
          expect(r.method, 'GET');
          expect(r.url.path, '/api/profile/preferences/bootstrap/source');
          expect(r.headers['Authorization'], 'Bearer owner-proof');
          return jsonResponse(sourceJson(legacy: false, count: 64));
        }),
      );
      addTearDown(api.dispose);
      final rows = await api.getProfileMemories(owner);
      expect(rows, hasLength(64));
      expect(rows.last.key, 'opaque-server-reference-63');
      expect(rows.last.stance, 'avoid');
    },
  );

  testWidgets('stale commit clears every consent and requires a fresh review', (
    tester,
  ) async {
    final api = LifecycleApi()
      ..commitError = const AyueV3ApiException(
        '',
        statusCode: 409,
        code: 'stale_preview',
      );
    await openPage(tester, api);
    await tapText(tester, '確認這是完整偏好 — 檢視變更');
    await acceptChecks(tester);
    await tapText(tester, '確認完整集合並儲存');
    expect(api.commits, 1);
    expect(api.reads, 2);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('查詢處理狀態'), findsNothing);
    await tapText(tester, '確認這是完整偏好 — 檢視變更');
    expect(
      tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .every((w) => w.value == false),
      isTrue,
    );
  });

  testWidgets('blocked identity gives no cached editable or migratable set', (
    tester,
  ) async {
    final api = AyueV3ApiService(
      agentJwtProvider: () async => 'jwt',
      client: MockClient(
        (_) async => jsonResponse({
          'detail': {'code': 'profile_missing_or_ambiguous'},
        }, 409),
      ),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AyueMemoryPage(userId: owner, api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('不能繼續提交'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '新增偏好'))
          .onPressed,
      isNull,
    );
    expect(find.text('確認完整集合並儲存'), findsNothing);
  });
}
