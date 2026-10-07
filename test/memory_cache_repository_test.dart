import 'dart:async';
import 'dart:convert';

import 'package:dating_app/pages/ayue_memory_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/memory_cache_events.dart';
import 'package:dating_app/services/memory_cache_repository.dart';
import 'package:dating_app/services/preference_lifecycle_models.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/memory_cache_store.dart';
import 'support/preference_source_fixture.dart';

const owner = 'memory-cache-owner';
const profile = AyueProfileMemory(
  key: 'coffee',
  label: '喜歡安靜的咖啡店',
  stance: 'require',
  category: '生活',
);
Map<String, dynamic> relationshipJson(
  String id,
  String other, {
  int version = 1,
}) => {
  'memory_id': id,
  'other_user_id': other,
  'other_display_name': other,
  'topic': '相處方式',
  'statement': '和$other慢慢聊第$version版',
  'schema_version': 1,
  'version': version,
  'updated_at': version,
  'facets': <Map<String, dynamic>>[],
};
AyueRelationshipMemory relationship(
  String id,
  String other, {
  int version = 1,
}) => AyueRelationshipMemory.fromJson(
  relationshipJson(id, other, version: version),
);

http.Response response(Object value, {int status = 200}) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void signIn(String id) {
  AppSession.instance.epoch++;
  AppSession.instance.user = {r'$id': id};
  AppSession.instance.mode = SessionMode.online;
  AppSession.instance.explicitlySignedOut = false;
  AppCache.instance.allow(id);
}

class _PendingMemoryApi extends AyueV3ApiService {
  final profileResponse = Completer<List<AyueProfileMemory>>();
  final relationshipResponse = Completer<List<AyueRelationshipMemory>>();
  int profileReads = 0;
  bool closed = false;

  @override
  Future<PreferenceSource> getPreferenceSource(String userId) {
    profileReads++;
    return profileResponse.future.then(
      (rows) => PreferenceSource.fromJson(
        preferenceSourceFixture(
          rows
              .map((m) => {'key': m.key, 'label': m.label, 'stance': m.stance})
              .toList(),
        ),
      ),
    );
  }

  @override
  Future<List<AyueRelationshipMemory>> getRelationshipMemories(
    String userId, {
    String? otherUserId,
  }) => relationshipResponse.future;

  @override
  void dispose() {
    closed = true;
    super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryCacheRepository repository;
  late DateTime now;

  setUp(() {
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    signIn(owner);
    now = DateTime(2026, 1, 1);
    repository = MemoryCacheRepository(now: () => now);
  });
  tearDown(() {
    repository.dispose();
    AppSession.instance.user = null;
    AppSession.instance.epoch++;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  test(
    'profile reads coalesce and expire after 90 seconds without disk writes',
    () async {
      final pending = Completer<List<AyueProfileMemory>>();
      var reads = 0;
      Future<List<AyueProfileMemory>> fetch() {
        reads++;
        return pending.future;
      }

      final first = repository.loadProfile(owner, fetch: fetch);
      final second = repository.loadProfile(owner, fetch: fetch);
      expect(identical(first, second), isTrue);
      pending.complete([profile]);
      await first;
      expect(reads, 1);
      now = now.add(const Duration(seconds: 89));
      expect(
        await repository.loadProfile(
          owner,
          fetch: () async {
            reads++;
            return [];
          },
        ),
        [profile],
      );
      expect(reads, 1);
      now = now.add(const Duration(seconds: 1));
      expect(repository.peek(owner).profile, isNull);
      await repository.loadProfile(
        owner,
        fetch: () async {
          reads++;
          return [];
        },
      );
      expect(reads, 2);
      expect((AppCache.instance.store as MemoryCacheStore).entries, isEmpty);
    },
  );

  test(
    'relationship filters and accounts keep independent snapshots',
    () async {
      final a = relationship('a', 'Alice');
      final b = relationship('b', 'Bob');
      await repository.loadRelationships(owner, fetch: () async => [a, b]);
      await repository.loadRelationships(
        owner,
        otherUserId: 'Alice',
        fetch: () async => [a],
      );
      await repository.loadRelationships(
        owner,
        otherUserId: 'Bob',
        fetch: () async => [b],
      );
      expect(repository.peek(owner, otherUserId: 'Alice').relationships, [a]);
      expect(repository.peek(owner, otherUserId: 'Bob').relationships, [b]);
      expect(repository.peek(owner).relationships, [a, b]);
      signIn('different-owner');
      expect(repository.peek(owner).relationships, isNull);
      expect(repository.peek('different-owner').relationships, isNull);
    },
  );

  test(
    'edit patches all owner filters and invalidates an older read',
    () async {
      final a = relationship('a', 'Alice');
      final b = relationship('b', 'Bob');
      await repository.loadRelationships(owner, fetch: () async => [a, b]);
      await repository.loadRelationships(
        owner,
        otherUserId: 'Alice',
        fetch: () async => [a],
      );
      await repository.loadRelationships(
        owner,
        otherUserId: 'Bob',
        fetch: () async => [b],
      );
      final old = Completer<List<AyueRelationshipMemory>>();
      final pending = repository.loadRelationships(
        owner,
        forceRefresh: true,
        fetch: () => old.future,
      );
      final rejected = expectLater(
        pending,
        throwsA(isA<MemoryCacheInvalidated>()),
      );
      MemoryCacheEvents.publish(
        MemoryCacheChange(
          scope: MemoryCacheScope.capture(owner),
          kind: MemoryCacheKind.relationship,
          id: 'a',
          value: relationshipJson('a', 'Alice', version: 2),
        ),
      );
      old.complete([a, b]);
      await rejected;
      expect(
        repository
            .peek(owner)
            .relationships!
            .firstWhere((m) => m.memoryId == 'a')
            .version,
        2,
      );
      expect(
        repository
            .peek(owner, otherUserId: 'Alice')
            .relationships!
            .single
            .version,
        2,
      );
      expect(
        repository
            .peek(owner, otherUserId: 'Bob')
            .relationships!
            .single
            .memoryId,
        'b',
      );
      var refreshes = 0;
      await repository.loadRelationships(
        owner,
        otherUserId: 'Bob',
        fetch: () async {
          refreshes++;
          return [b];
        },
      );
      expect(refreshes, 1);
    },
  );

  test(
    'delete removes every matching filter and a late read cannot resurrect it',
    () async {
      final a = relationship('a', 'Alice');
      await repository.loadRelationships(owner, fetch: () async => [a]);
      await repository.loadRelationships(
        owner,
        otherUserId: 'Alice',
        fetch: () async => [a],
      );
      final old = Completer<List<AyueRelationshipMemory>>();
      final pending = repository.loadRelationships(
        owner,
        otherUserId: 'Alice',
        forceRefresh: true,
        fetch: () => old.future,
      );
      final rejected = expectLater(
        pending,
        throwsA(isA<MemoryCacheInvalidated>()),
      );
      MemoryCacheEvents.publish(
        MemoryCacheChange(
          scope: MemoryCacheScope.capture(owner),
          kind: MemoryCacheKind.relationship,
          id: 'a',
        ),
      );
      old.complete([a]);
      await rejected;
      expect(repository.peek(owner).relationships, isEmpty);
      expect(
        repository.peek(owner, otherUserId: 'Alice').relationships,
        isEmpty,
      );
    },
  );

  test(
    'revoking a profile memory prevents stale pending responses restoring it',
    () async {
      await repository.loadProfile(owner, fetch: () async => [profile]);
      final old = Completer<List<AyueProfileMemory>>();
      final pending = repository.loadProfile(
        owner,
        forceRefresh: true,
        fetch: () => old.future,
      );
      final rejected = expectLater(
        pending,
        throwsA(isA<MemoryCacheInvalidated>()),
      );
      MemoryCacheEvents.publish(
        MemoryCacheChange(
          scope: MemoryCacheScope.capture(owner),
          kind: MemoryCacheKind.profile,
          id: profile.key,
        ),
      );
      old.complete([profile]);
      await rejected;
      expect(repository.peek(owner).profile, isEmpty);
    },
  );

  test(
    'logout clears cached content and rejects outstanding reads after same-account login',
    () async {
      await repository.loadProfile(owner, fetch: () async => [profile]);
      final old = Completer<List<AyueProfileMemory>>();
      final pending = repository.loadProfile(
        owner,
        forceRefresh: true,
        fetch: () => old.future,
      );
      final rejected = expectLater(
        pending,
        throwsA(isA<MemoryCacheInvalidated>()),
      );
      await AppSession.instance.signOut();
      signIn(owner);
      old.complete([profile]);
      await rejected;
      expect(repository.peek(owner).profile, isNull);
    },
  );

  test(
    'generation revocation rejects writes without requiring a session callback',
    () async {
      final old = Completer<List<AyueProfileMemory>>();
      final pending = repository.loadProfile(owner, fetch: () => old.future);
      final rejected = expectLater(
        pending,
        throwsA(isA<MemoryCacheInvalidated>()),
      );
      AppCache.instance.revokeMemory(owner);
      AppCache.instance.allow(owner);
      old.complete([profile]);
      await rejected;
      expect(repository.peek(owner).profile, isNull);
    },
  );

  test('a failed request releases singleflight and can be retried', () async {
    await expectLater(
      repository.loadProfile(owner, fetch: () => throw StateError('offline')),
      throwsStateError,
    );
    expect(await repository.loadProfile(owner, fetch: () async => [profile]), [
      profile,
    ]);
  });

  testWidgets(
    'reopening a page shares a pending read without closing its API client',
    (tester) async {
      final api = _PendingMemoryApi();
      final shared = MemoryCacheRepository(apiFactory: () => api);
      addTearDown(shared.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: AyueMemoryPage(userId: owner, repository: shared),
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      expect(api.closed, isFalse);
      await tester.pumpWidget(
        MaterialApp(
          home: AyueMemoryPage(userId: owner, repository: shared),
        ),
      );
      expect(api.profileReads, 1);
      api.profileResponse.complete([profile]);
      api.relationshipResponse.complete([]);
      await tester.pumpAndSettle();
      expect(find.text(profile.label), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(api.closed, isFalse);
      shared.dispose();
      expect(api.closed, isTrue);
    },
  );

  testWidgets(
    'cached data is visible on entry while both fresh requests are pending',
    (tester) async {
      await repository.loadProfile(owner, fetch: () async => [profile]);
      await repository.loadRelationships(
        owner,
        fetch: () async => [relationship('a', 'Alice')],
      );
      final profileResponse = Completer<http.Response>();
      final relationshipResponse = Completer<http.Response>();
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'fixture-jwt',
        client: MockClient(
          (request) =>
              request.url.path == '/api/profile/preferences/bootstrap/source'
              ? profileResponse.future
              : relationshipResponse.future,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AyueMemoryPage(userId: owner, api: api, repository: repository),
        ),
      );
      expect(find.text(profile.label), findsOneWidget);
      expect(find.text('和Alice慢慢聊第1版'), findsOneWidget);
      expect(find.byType(TypingIndicator), findsNothing);
      profileResponse.complete(response({'detail': 'offline'}, status: 503));
      relationshipResponse.complete(
        response({'detail': 'offline'}, status: 503),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(profile.label), findsOneWidget);
      expect(find.textContaining('偏好更新失敗'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'one failed memory section does not hide the successful section',
    (tester) async {
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'fixture-jwt',
        client: MockClient(
          (request) async =>
              request.url.path == '/api/profile/preferences/bootstrap/source'
              ? response({'detail': 'offline'}, status: 503)
              : response({
                  'memories': [relationshipJson('a', 'Alice')],
                }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AyueMemoryPage(userId: owner, api: api, repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('和Alice慢慢聊第1版'), findsOneWidget);
      expect(find.textContaining('目前無法讀取你的偏好'), findsOneWidget);
      expect(find.text('目前沒有長期記憶'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'an empty first section does not claim all memories are empty while another loads',
    (tester) async {
      final second = Completer<http.Response>();
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'fixture-jwt',
        client: MockClient(
          (request) =>
              request.url.path == '/api/profile/preferences/bootstrap/source'
              ? Future.value(response(preferenceSourceFixture([])))
              : second.future,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AyueMemoryPage(userId: owner, api: api, repository: repository),
        ),
      );
      await tester.pump();
      expect(find.text('目前沒有長期記憶'), findsNothing);
      second.complete(response({'memories': []}));
      await tester.pumpAndSettle();
      expect(find.text('還沒有偏好，可以直接新增第一筆。'), findsOneWidget);
      expect(find.text('目前沒有關係記憶。'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );

  testWidgets(
    'session change clears currently visible memory data before a late response',
    (tester) async {
      await repository.loadProfile(owner, fetch: () async => [profile]);
      final api = _PendingMemoryApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: AyueMemoryPage(userId: owner, api: api, repository: repository),
        ),
      );
      expect(find.text(profile.label), findsOneWidget);
      // AppCache's serialized write chain is created by setUp outside the
      // widget fake clock. Drain logout's async cleanup in a real async zone;
      // awaiting it directly here can wait for work the fake clock never pumps.
      await tester.runAsync(AppSession.instance.signOut);
      await tester.pump();
      expect(find.text(profile.label), findsNothing);
      api.profileResponse.complete([profile]);
      api.relationshipResponse.complete([]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text(profile.label), findsNothing);
      expect(find.text('登入狀態已變更，請重新開啟記憶頁。'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
