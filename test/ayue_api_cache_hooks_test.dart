import 'dart:async';
import 'dart:convert';

import 'package:dating_app/services/ai_room_repository.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/memory_cache_events.dart';
import 'package:dating_app/services/memory_cache_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/memory_cache_store.dart';

const owner = 'api-cache-hooks-owner';
const saved = AyueProfileMemory(
  key: 'coffee',
  label: '咖啡',
  stance: 'require',
  category: '生活',
);
Map<String, dynamic> relation(int version) => {
  'memory_id': 'relation',
  'other_user_id': 'other',
  'other_display_name': '小安',
  'topic': '相處',
  'statement': '更新第$version版',
  'version': version,
};
http.Response json(Object value, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryCacheRepository repository;
  late MemoryCacheStore store;

  setUp(() {
    store = MemoryCacheStore();
    AppCache.instanceForTesting = AppCache(store: store);
    AppSession.instance.user = {r'$id': owner};
    AppSession.instance.mode = SessionMode.online;
    AppSession.instance.epoch++;
    AppCache.instance.allow(owner);
    repository = MemoryCacheRepository();
  });
  tearDown(() {
    repository.dispose();
    AppSession.instance.user = null;
    AppSession.instance.epoch++;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  test(
    'profile add and revoke API hooks update the shared memory snapshot',
    () async {
      await repository.loadProfile(owner, fetch: () async => [saved]);
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'test-owner-jwt',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/add')) {
            return json({
              'memory': {
                'key': 'walk',
                'label': '散步',
                'semantic_text': '散步',
                'canonicalization_version': 'v2',
                'fidelity_status': 'complete',
                'stance': 'require',
              },
            });
          }
          expect(jsonDecode(request.body), {
            'user_id': owner,
            'key': 'coffee',
            'action': 'disable',
          });
          return json({'status': 'success'});
        }),
      );
      addTearDown(api.dispose);
      await api.addProfileMemory(
        userId: owner,
        label: '散步',
        stance: 'require',
        requestId: 'existing-contract-id',
      );
      expect(repository.peek(owner).profile!.map((m) => m.key), [
        'coffee',
        'walk',
      ]);
      await api.disableProfileMemory(userId: owner, key: 'coffee');
      expect(repository.peek(owner).profile!.map((m) => m.key), ['walk']);
    },
  );

  test(
    'relationship API preserves expectedVersion and updates all cached filters',
    () async {
      final old = AyueRelationshipMemory.fromJson(relation(1));
      await repository.loadRelationships(owner, fetch: () async => [old]);
      await repository.loadRelationships(
        owner,
        otherUserId: 'other',
        fetch: () async => [old],
      );
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'fixture-jwt',
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map;
          expect(body['expected_version'], body['action'] == 'delete' ? 2 : 1);
          expect(request.headers['Authorization'], 'Bearer fixture-jwt');
          return json({'memory': relation(2)});
        }),
      );
      addTearDown(api.dispose);
      await api.updateRelationshipMemory(
        userId: owner,
        memoryId: 'relation',
        expectedVersion: 1,
        statement: '更新',
      );
      expect(repository.peek(owner).relationships!.single.version, 2);
      expect(
        repository
            .peek(owner, otherUserId: 'other')
            .relationships!
            .single
            .version,
        2,
      );
      await api.updateRelationshipMemory(
        userId: owner,
        memoryId: 'relation',
        expectedVersion: 2,
        delete: true,
      );
      expect(repository.peek(owner).relationships, isEmpty);
      expect(
        repository.peek(owner, otherUserId: 'other').relationships,
        isEmpty,
      );
    },
  );

  test(
    'a rejected mutation neither invalidates nor publishes an optimistic success',
    () async {
      await repository.loadProfile(owner, fetch: () async => [saved]);
      var events = 0;
      final subscription = repository.updates.listen((_) => events++);
      addTearDown(subscription.cancel);
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'test-owner-jwt',
        client: MockClient((_) async => json({'detail': 'conflict'}, 409)),
      );
      addTearDown(api.dispose);
      await expectLater(
        api.disableProfileMemory(userId: owner, key: 'coffee'),
        throwsA(isA<AyueV3ApiException>()),
      );
      expect(repository.peek(owner).profile, [saved]);
      expect(events, 0);
    },
  );

  test(
    'successful API mutation invalidates an already-running stale read',
    () async {
      await repository.loadProfile(owner, fetch: () async => [saved]);
      final old = Completer<List<AyueProfileMemory>>();
      final reading = repository.loadProfile(
        owner,
        forceRefresh: true,
        fetch: () => old.future,
      );
      final rejected = expectLater(
        reading,
        throwsA(isA<MemoryCacheInvalidated>()),
      );
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'test-owner-jwt',
        client: MockClient((_) async => json({'status': 'success'})),
      );
      addTearDown(api.dispose);
      await api.disableProfileMemory(userId: owner, key: 'coffee');
      old.complete([saved]);
      await rejected;
      expect(repository.peek(owner).profile, isEmpty);
    },
  );

  test(
    'a memory mutation completing after logout cannot affect a later login',
    () async {
      final started = Completer<void>();
      final late = Completer<http.Response>();
      final api = AyueV3ApiService(
        agentJwtProvider: () async => 'test-owner-jwt',
        client: MockClient((_) {
          started.complete();
          return late.future;
        }),
      );
      addTearDown(api.dispose);
      var events = 0;
      final subscription = MemoryCacheEvents.changes.listen((_) => events++);
      addTearDown(subscription.cancel);
      final writing = api.disableProfileMemory(userId: owner, key: 'coffee');
      final rejected = expectLater(writing, throwsA(isA<AyueV3ApiException>()));
      await started.future;
      await AppSession.instance.signOut();
      AppSession.instance.user = {r'$id': owner};
      AppSession.instance.mode = SessionMode.online;
      AppSession.instance.epoch++;
      AppCache.instance.allow(owner);
      await repository.loadProfile(owner, fetch: () async => [saved]);
      late.complete(json({'status': 'success'}));
      await rejected;
      expect(events, 0);
      expect(repository.peek(owner).profile, [saved]);
    },
  );

  test(
    'AI room creation completing after logout returns its response without resurrecting cache',
    () async {
      final started = Completer<void>();
      final late = Completer<http.Response>();
      final api = AyueV3ApiService(
        client: MockClient((_) {
          started.complete();
          return late.future;
        }),
      );
      addTearDown(api.dispose);
      final creating = api.createAiRoom(owner);
      await started.future;
      await AppSession.instance.signOut();
      late.complete(
        json({
          'room': {
            'room_id': 'late-created-room',
            'title': null,
            'needs_title': false,
          },
        }),
      );
      final result = await creating;
      expect((result['room'] as Map)['room_id'], 'late-created-room');
      AppSession.instance.user = {r'$id': owner};
      AppSession.instance.mode = SessionMode.online;
      AppSession.instance.epoch++;
      AppCache.instance.allow(owner);
      expect(AiRoomRepository.instance.peek(owner), isNull);
      expect(
        store.entries.values.any(
          (bytes) => utf8.decode(bytes).contains('late-created-room'),
        ),
        isFalse,
      );
    },
  );
}
