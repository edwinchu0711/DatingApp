import 'dart:async';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/profile_cache_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';

models.Document profile(String name) =>
    models.Document.fromMap({r'$id': 'friend', 'name': name});

void signIn(String owner) {
  AppSession.instance.epoch++;
  AppSession.instance.user = {r'$id': owner};
  AppSession.instance.mode = SessionMode.online;
  AppCache.instance.allow(owner);
}

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppCache cache;
  late ProfileCacheRepository repository;
  late DateTime clock;

  setUp(() {
    cache = AppCache(store: MemoryCacheStore());
    AppCache.instanceForTesting = cache;
    signIn('alice');
    clock = DateTime.utc(2026, 9, 8);
    repository = ProfileCacheRepository(now: () => clock);
  });

  tearDown(() {
    repository.clear();
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  test(
    'fresh memory and persisted metadata avoid a network read within TTL',
    () async {
      var calls = 0;
      Future<models.Document> fetch() async => profile('version-${++calls}');
      expect(
        (await repository.load('friend', fetch: fetch)).data['name'],
        'version-1',
      );
      clock = clock.add(const Duration(minutes: 4, seconds: 59));
      expect(
        (await repository.load('friend', fetch: fetch)).data['name'],
        'version-1',
      );
      final restarted = ProfileCacheRepository(now: () => clock);
      expect(
        (await restarted.load('friend', fetch: fetch)).data['name'],
        'version-1',
      );
      expect(calls, 1);
    },
  );

  test(
    'expired snapshot renders immediately and one refresh publishes new profile',
    () async {
      await repository.load('friend', fetch: () async => profile('cached'));
      clock = clock.add(ProfileCacheRepository.ttl);
      final response = Completer<models.Document>();
      var calls = 0;
      final updates = <ProfileUpdate>[];
      final subscription = repository.updates.listen(updates.add);
      addTearDown(subscription.cancel);
      Future<models.Document> fetch() {
        calls++;
        return response.future;
      }

      final results = await Future.wait(
        List.generate(6, (_) => repository.load('friend', fetch: fetch)),
      );
      expect(results.map((item) => item.data['name']), everyElement('cached'));
      expect(calls, 1);
      expect(response.isCompleted, isFalse);
      response.complete(profile('refreshed'));
      await flush();
      expect(updates, hasLength(1));
      expect(updates.single.owner, 'alice');
      expect(updates.single.document.data['name'], 'refreshed');
      expect(
        (await repository.load('friend', fetch: fetch)).data['name'],
        'refreshed',
      );
      expect(calls, 1);
    },
  );

  test(
    'simultaneous cold loads deduplicate and forceRefresh bypasses fresh cache',
    () async {
      final response = Completer<models.Document>();
      var calls = 0;
      Future<models.Document> fetch() {
        calls++;
        return response.future;
      }

      final pending = List.generate(
        8,
        (_) => repository.load('friend', fetch: fetch),
      );
      await flush();
      expect(calls, 1);
      response.complete(profile('initial'));
      expect(await Future.wait(pending), hasLength(8));
      final refreshed = await repository.load(
        'friend',
        forceRefresh: true,
        fetch: () async {
          calls++;
          return profile('forced');
        },
      );
      expect(refreshed.data['name'], 'forced');
      expect(calls, 2);
    },
  );

  test(
    'failed stale refresh retains snapshot while forceRefresh exposes error',
    () async {
      await repository.load('friend', fetch: () async => profile('cached'));
      clock = clock.add(const Duration(minutes: 6));
      Future<models.Document> failing() async =>
          throw StateError('network unavailable');
      expect(
        (await repository.load('friend', fetch: failing)).data['name'],
        'cached',
      );
      await flush();
      await expectLater(
        repository.load('friend', fetch: failing, forceRefresh: true),
        throwsStateError,
      );
      AppSession.instance.mode = SessionMode.offline;
      expect(
        (await repository.load('friend', fetch: failing)).data['name'],
        'cached',
      );
    },
  );

  test('offline cold miss never invokes fetch', () async {
    AppSession.instance.mode = SessionMode.offline;
    var called = false;
    await expectLater(
      repository.load(
        'friend',
        fetch: () async {
          called = true;
          return profile('unexpected');
        },
      ),
      throwsStateError,
    );
    expect(called, isFalse);
  });

  test(
    'legacy nested Appwrite document cache remains readable offline',
    () async {
      await cache.save(
        'alice',
        'profile',
        'friend',
        profile('legacy-name').toMap(),
      );
      AppSession.instance.mode = SessionMode.offline;
      final restored = await repository.load(
        'friend',
        fetch: () async => throw StateError('offline must not fetch'),
      );
      expect(restored.data['name'], 'legacy-name');
      expect(restored.$id, 'friend');
    },
  );

  test(
    'late fetch from prior account epoch cannot populate memory disk or stream',
    () async {
      final oldResponse = Completer<models.Document>();
      final updates = <ProfileUpdate>[];
      final subscription = repository.updates.listen(updates.add);
      addTearDown(subscription.cancel);
      final old = repository.load('friend', fetch: () => oldResponse.future);
      final rejected = expectLater(old, throwsStateError);
      await flush();
      signIn('bob');
      final current = await repository.load(
        'friend',
        fetch: () async => profile('bob-visible'),
      );
      oldResponse.complete(profile('alice-late'));
      await rejected;
      await flush();
      expect(current.data['name'], 'bob-visible');
      expect(await cache.load('alice', 'profile', 'friend'), isNull);
      final reopened = ProfileCacheRepository(now: () => clock);
      expect(
        (await reopened.load(
          'friend',
          fetch: () async => throw StateError('must use fresh disk'),
        )).data['name'],
        'bob-visible',
      );
      expect(updates.map((item) => item.owner), ['bob']);
    },
  );

  test('same account logout and relogin rejects old generation', () async {
    final response = Completer<models.Document>();
    final old = repository.load('friend', fetch: () => response.future);
    final rejected = expectLater(old, throwsStateError);
    await flush();
    await cache.clearUser('alice');
    signIn('alice');
    response.complete(profile('revoked'));
    await rejected;
    expect(await cache.load('alice', 'profile', 'friend'), isNull);
    expect(
      (await repository.load(
        'friend',
        fetch: () async => profile('new-session'),
      )).data['name'],
      'new-session',
    );
  });

  test(
    'remembered local edit wins over an already pending stale fetch',
    () async {
      await repository.load('friend', fetch: () async => profile('initial'));
      final response = Completer<models.Document>();
      final old = repository.load(
        'friend',
        fetch: () => response.future,
        forceRefresh: true,
      );
      final rejected = expectLater(old, throwsStateError);
      await flush();
      repository.remember('friend', profile('edited'));
      response.complete(profile('older-network-copy'));
      await rejected;
      expect(
        (await repository.load(
          'friend',
          fetch: () async => throw StateError('must stay fresh'),
        )).data['name'],
        'edited',
      );
    },
  );

  test(
    'stale profiles do not start 50 background network reads at once',
    () async {
      for (var index = 0; index < 50; index++) {
        await repository.load('$index', fetch: () async => profile('cached'));
      }
      clock = clock.add(const Duration(minutes: 6));
      final responses = List.generate(50, (_) => Completer<models.Document>());
      var started = 0;
      var active = 0;
      var peak = 0;
      final stale = await Future.wait(
        List.generate(
          50,
          (index) => repository.load(
            '$index',
            fetch: () async {
              started++;
              active++;
              if (active > peak) peak = active;
              try {
                return await responses[index].future;
              } finally {
                active--;
              }
            },
          ),
        ),
      );
      expect(stale.map((item) => item.data['name']), everyElement('cached'));
      await flush();
      expect(started, lessThanOrEqualTo(4));
      for (final response in responses) {
        response.complete(profile('fresh'));
      }
      await flush();
      expect(started, 50);
      expect(peak, lessThanOrEqualTo(4));
    },
  );

  testWidgets(
    'UI timeouts keep raw requests bounded and never cache late results',
    (tester) async {
      cache = AppCache(store: MemoryCacheStore());
      AppCache.instanceForTesting = cache;
      final responses = List.generate(8, (_) => Completer<models.Document>());
      final errors = <Object>[];
      final updates = <ProfileUpdate>[];
      final subscription = repository.updates.listen(updates.add);
      addTearDown(subscription.cancel);
      var started = 0;
      var active = 0;
      var peak = 0;
      final callers = List.generate(
        8,
        (index) => repository
            .load(
              'slow-$index',
              fetch: () async {
                started++;
                active++;
                if (active > peak) peak = active;
                try {
                  return await responses[index].future;
                } finally {
                  active--;
                }
              },
            )
            .then<void>(
              (_) => fail('A request exceeding its wait must not succeed'),
              onError: (Object error, StackTrace _) => errors.add(error),
            ),
      );
      await tester.pump();
      expect(started, 4);
      expect(active, 4);
      await tester.pump(const Duration(seconds: 11));
      await Future.wait(callers);
      expect(errors, hasLength(8));
      expect(errors, everyElement(isA<TimeoutException>()));
      expect(started, 4);
      expect(active, 4);
      expect(peak, 4);

      for (var index = 0; index < 4; index++) {
        if (index == 3) {
          responses[index].completeError(StateError('late transport failure'));
        } else {
          responses[index].complete(profile('too-late'));
        }
      }
      await tester.pump();
      expect(active, 0);
      expect(started, 4);
      expect(updates, isEmpty);
      for (var index = 0; index < 8; index++) {
        expect(cache.peek('alice', 'profile', 'slow-$index'), isNull);
      }
    },
  );

  testWidgets(
    'timed-out queue entries are removed and a later request gets one freed slot',
    (tester) async {
      cache = AppCache(store: MemoryCacheStore());
      AppCache.instanceForTesting = cache;
      final raw = List.generate(4, (_) => Completer<models.Document>());
      final started = <String>[];
      final errors = <Object>[];
      for (var index = 0; index < 8; index++) {
        unawaited(
          repository
              .load(
                'old-$index',
                fetch: () {
                  started.add('old-$index');
                  if (index >= 4) fail('A timed-out queued fetch was started');
                  return raw[index].future;
                },
              )
              .then<void>(
                (_) {},
                onError: (Object error, StackTrace _) {
                  errors.add(error);
                },
              ),
        );
      }
      await tester.pump();
      await tester.pump(const Duration(seconds: 11));
      expect(errors, hasLength(8));
      final laterResponse = Completer<models.Document>();
      final later = repository.load(
        'later',
        fetch: () {
          started.add('later');
          return laterResponse.future;
        },
      );
      await tester.pump();
      expect(started, ['old-0', 'old-1', 'old-2', 'old-3']);
      raw[0].complete(profile('old'));
      await tester.pump();
      expect(started.last, 'later');
      expect(started, hasLength(5));
      laterResponse.complete(profile('recovered'));
      await tester.pump();
      expect((await later).data['name'], 'recovered');
      for (final response in raw.skip(1)) {
        response.complete(profile('old'));
      }
      await tester.pump();
      final afterDrain = repository.load(
        'after-drain',
        fetch: () async => profile('all-slots-restored'),
      );
      await tester.pump();
      expect((await afterDrain).data['name'], 'all-slots-restored');
      // A duplicate release would make the count negative and start more
      // than four; a leaked permit would start fewer than four.
      final nextRaw = List.generate(8, (_) => Completer<models.Document>());
      var nextStarted = 0;
      final nextLoads = List.generate(
        8,
        (index) => repository.load(
          'next-$index',
          fetch: () {
            nextStarted++;
            return nextRaw[index].future;
          },
        ),
      );
      await tester.pump();
      expect(nextStarted, 4);
      for (final response in nextRaw.take(4)) {
        response.complete(profile('first-batch'));
      }
      await tester.pump();
      expect(nextStarted, 8);
      for (final response in nextRaw.skip(4)) {
        response.complete(profile('second-batch'));
      }
      await tester.pump();
      expect(await Future.wait(nextLoads), hasLength(8));
    },
  );

  testWidgets(
    'account change cancels queued fetches without releasing active raw slots',
    (tester) async {
      cache = AppCache(store: MemoryCacheStore());
      AppCache.instanceForTesting = cache;
      final raw = List.generate(4, (_) => Completer<models.Document>());
      final started = <String>[];
      final errors = <Object>[];
      final oldLoads = List.generate(
        6,
        (index) => repository
            .load(
              'friend-$index',
              fetch: () {
                started.add('alice-$index');
                if (index >= 4) fail('A queued request from Alice was started');
                return raw[index].future;
              },
            )
            .then<void>(
              (_) {},
              onError: (Object error, StackTrace _) {
                errors.add(error);
              },
            ),
      );
      await tester.pump();
      expect(started, hasLength(4));
      signIn('bob');
      final current = repository.load(
        'bob-friend',
        fetch: () async {
          started.add('bob');
          return profile('bob-visible');
        },
      );
      await tester.pump();
      expect(errors, hasLength(2));
      expect(errors, everyElement(isA<StateError>()));
      expect(started, hasLength(4));
      raw[0].complete(profile('alice-late'));
      await tester.pump();
      expect((await current).data['name'], 'bob-visible');
      expect(started, ['alice-0', 'alice-1', 'alice-2', 'alice-3', 'bob']);
      for (final response in raw.skip(1)) {
        response.complete(profile('alice-late'));
      }
      await tester.pump();
      await Future.wait(oldLoads);
      expect(errors, hasLength(6));
      expect(errors, everyElement(isA<StateError>()));
      for (var index = 0; index < 6; index++) {
        expect(cache.peek('alice', 'profile', 'friend-$index'), isNull);
      }
      expect(
        cache.peek('bob', 'profile', 'bob-friend')?['name'],
        'bob-visible',
      );
    },
  );
}
