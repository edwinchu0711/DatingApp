import 'dart:async';

import 'package:dating_app/models/post_model.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/post_cache_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';

PostModel post(String id, {String userId = 'owner', int day = 1}) => PostModel(
  id: id,
  userId: userId,
  userName: 'Owner',
  caption: id,
  imageIds: const [],
  createdAt: DateTime.utc(2026, 9, day),
);

PostsPage page(List<PostModel> items, {bool hasMore = false}) =>
    PostsPage(items: items, hasMore: hasMore);

void signIn(String userId) {
  AppSession.instance.epoch++;
  AppSession.instance.user = {r'$id': userId};
  AppSession.instance.mode = SessionMode.online;
  AppCache.instance.allow(userId);
}

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppCache cache;
  late PostCacheRepository repository;

  setUp(() {
    cache = AppCache(store: MemoryCacheStore());
    AppCache.instanceForTesting = cache;
    signIn('owner');
    repository = PostCacheRepository();
  });

  tearDown(() {
    repository.clear();
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  test('cold loads share one request and publish one snapshot', () async {
    final response = Completer<PostsPage>();
    var calls = 0;
    final updates = <PostUpdate>[];
    final subscription = repository.updates.listen(updates.add);
    addTearDown(subscription.cancel);

    Future<PostsPage> fetch() {
      calls++;
      return response.future;
    }

    final pending = List.generate(
      8,
      (_) => repository.load(subjectId: 'owner', fetch: fetch),
    );
    await flush();
    expect(calls, 1);

    response.complete(page([post('first')]));
    final results = await Future.wait(pending);
    await flush();
    expect(results, everyElement(isA<PostsPage>()));
    expect(updates, hasLength(1));
    expect(updates.single.kind, PostUpdateKind.refreshed);
  });

  test(
    'transient network failures retry before exposing a cold-load error',
    () async {
      var calls = 0;
      final result = await repository.load(
        subjectId: 'owner',
        fetch: () async {
          calls++;
          if (calls < 3) throw StateError('connection reset');
          return page([post('recovered')]);
        },
      );
      expect(result.items.single.id, 'recovered');
      expect(calls, 3);
    },
  );

  test('non-transient query errors are not retried', () async {
    var calls = 0;
    await expectLater(
      repository.load(
        subjectId: 'owner',
        fetch: () async {
          calls++;
          throw StateError('invalid query');
        },
      ),
      throwsStateError,
    );
    expect(calls, 1);
  });

  test(
    'created post is immediate and triggers first-page reconciliation',
    () async {
      await repository.load(
        subjectId: 'owner',
        fetch: () async => page([post('old', day: 1)], hasMore: true),
      );
      final updates = <PostUpdate>[];
      final subscription = repository.updates.listen(updates.add);
      addTearDown(subscription.cancel);

      final created = post('new', day: 2);
      repository.applyCreated('owner', created);
      final immediate = await repository.load(
        subjectId: 'owner',
        fetch: () async => page([created, post('old', day: 1)], hasMore: true),
      );
      expect(immediate.items.map((item) => item.id), ['new', 'old']);
      expect(updates.single.kind, PostUpdateKind.created);

      // The fresh optimistic snapshot still causes one background authoritative
      // first-page read because local creation changed offset pagination.
      await flush();
      expect(
        updates.where((item) => item.kind == PostUpdateKind.refreshed),
        hasLength(1),
      );
    },
  );

  test('update and delete publish snapshots without a page reload', () async {
    final original = post('post-1');
    await repository.load(
      subjectId: 'owner',
      fetch: () async => page([original]),
    );
    final updates = <PostUpdate>[];
    final subscription = repository.updates.listen(updates.add);
    addTearDown(subscription.cancel);

    final edited = PostModel(
      id: original.id,
      userId: original.userId,
      userName: original.userName,
      caption: 'edited',
      imageIds: original.imageIds,
      createdAt: original.createdAt,
      updatedAt: DateTime.utc(2026, 9, 3),
    );
    repository.applyUpdated('owner', edited);
    expect(
      (await repository.readCached(
        'owner',
        ownerId: 'owner',
      ))!.items.single.caption,
      'edited',
    );
    repository.applyDeleted('owner', edited);
    expect(
      (await repository.readCached('owner', ownerId: 'owner'))!.items,
      isEmpty,
    );
    expect(updates.map((item) => item.kind), [
      PostUpdateKind.updated,
      PostUpdateKind.deleted,
    ]);
  });

  test(
    'a late response from the old account cannot populate the new session',
    () async {
      final response = Completer<PostsPage>();
      final oldLoad = repository.load(
        subjectId: 'owner',
        fetch: () => response.future,
      );
      final rejected = expectLater(oldLoad, throwsStateError);
      await flush();

      signIn('new-owner');
      response.complete(page([post('late')]));
      await rejected;
      expect(await repository.readCached('owner', ownerId: 'owner'), isNull);
      final current = await repository.load(
        subjectId: 'new-owner',
        fetch: () async => page([post('current', userId: 'new-owner')]),
      );
      expect(current.items.single.id, 'current');
    },
  );

  test(
    'offline cached reads never start a forced or reconciliation request',
    () async {
      await repository.load(
        subjectId: 'owner',
        fetch: () async => page([post('cached')]),
      );
      repository.applyCreated('owner', post('local', day: 2));
      AppSession.instance.mode = SessionMode.offline;
      var calls = 0;
      final result = await repository.load(
        subjectId: 'owner',
        forceRefresh: true,
        fetch: () async {
          calls++;
          return page([post('network')]);
        },
      );
      expect(result.items.map((item) => item.id), ['local', 'cached']);
      expect(calls, 0);
    },
  );
}
