import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/models/post_model.dart';
import 'package:dating_app/pages/public_profile_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/image_cache_repository.dart';
import 'package:dating_app/services/post_cache_repository.dart';
import 'package:dating_app/services/post_service.dart';
import 'package:dating_app/services/public_profile_reading_cache.dart';
import 'package:dating_app/widgets/profile_post_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';

PostModel _post(int index, {String subject = 'friend'}) => PostModel(
  id: 'post-$index',
  userId: subject,
  userName: '朋友',
  caption: '貼文 $index',
  imageIds: ['image-$index'],
  createdAt: DateTime(2026, 9, 30).subtract(Duration(hours: index)),
);

void _session([String owner = 'owner']) {
  AppSession.instance.epoch++;
  AppSession.instance.user = {r'$id': owner};
  AppSession.instance.mode = SessionMode.online;
  AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
  AppCache.instance.allow(owner);
}

class _Auth implements AuthService {
  @override
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) async => models.Document.fromMap({
    r'$id': userId,
    'name': '朋友',
    'interest': '喜歡散步',
  });
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth call');
}

class _Posts implements PostService {
  final data = List.generate(36, _post);
  final calls = <(int, int, bool)>[];
  Completer<PostsPage>? refresh;
  @override
  Future<PostsPage> listPosts({
    required String userId,
    int limit = 12,
    int offset = 0,
    bool forceRefresh = false,
  }) async {
    calls.add((limit, offset, forceRefresh));
    if (forceRefresh && refresh != null) return refresh!.future;
    return PostsPage(
      items: data.skip(offset).take(limit).toList(),
      hasMore: offset + limit < data.length,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected post call');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    PostCacheRepository.instance.clear();
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
    ImageCacheRepository.instanceForTesting = null;
  });

  test(
    'reading snapshots are bounded and isolate login epochs and revocations',
    () async {
      _session();
      final cache = PublicProfileReadingCache(maxProfiles: 2);
      addTearDown(cache.dispose);
      final epoch = AppSession.instance.epoch;
      final generation = AppCache.instance.generation('owner');
      void save(String subject) => cache.save(
        owner: 'owner',
        epoch: epoch,
        generation: generation,
        subject: subject,
        revision: cache.revision(subject),
        snapshot: PublicProfileReadingSnapshot(
          posts: List.generate(72, _post),
          hasMore: false,
          scrollOffset: 1200,
        ),
      );
      PublicProfileReadingSnapshot? read(String subject) => cache.read(
        owner: 'owner',
        epoch: epoch,
        generation: generation,
        subject: subject,
      );
      save('first');
      save('second');
      expect(read('first')!.posts.length, 60);
      expect(read('first')!.hasMore, isTrue);
      expect(read('first')!.scrollOffset, 1200);
      save('third');
      expect(read('second'), isNull);
      expect(read('first'), isNotNull);
      await AppCache.instance.clearUser('owner');
      AppCache.instance.allow('owner');
      expect(read('first'), isNull);
      save('late');
      expect(read('late'), isNull);
      _session('another');
      expect(read('third'), isNull);
      _session('owner');
      expect(read('first'), isNull);
    },
  );

  test(
    'mutations invalidate closed pages and reject an old page save',
    () async {
      _session();
      final posts = PostCacheRepository();
      final cache = PublicProfileReadingCache(posts: posts);
      addTearDown(cache.dispose);
      final epoch = AppSession.instance.epoch;
      final generation = AppCache.instance.generation('owner');
      final revision = cache.revision('friend');
      void save() => cache.save(
        owner: 'owner',
        epoch: epoch,
        generation: generation,
        subject: 'friend',
        revision: revision,
        snapshot: PublicProfileReadingSnapshot(
          posts: [_post(1)],
          hasMore: false,
          scrollOffset: 500,
        ),
      );
      save();
      posts.applyDeleted('owner', _post(1));
      await Future<void>.delayed(Duration.zero);
      save();
      expect(
        cache.read(
          owner: 'owner',
          epoch: epoch,
          generation: generation,
          subject: 'friend',
        ),
        isNull,
      );
    },
  );

  test('a refreshed prefix keeps later pages only across a known boundary', () {
    final previous = List.generate(24, _post);
    final merged = mergePublicProfilePrefix(previous, [
      _post(-1),
      ...previous.take(11),
    ], hasMore: true);
    expect(merged.length, 25);
    expect(merged.first.id, 'post--1');
    expect(merged.last.id, 'post-23');
    expect(
      mergePublicProfilePrefix(previous, [_post(99)], hasMore: true).length,
      1,
    );
    expect(
      mergePublicProfilePrefix(
        previous,
        previous.take(3).toList(),
        hasMore: false,
      ).length,
      3,
    );
  });

  test(
    'late post reads cannot resurrect a deletion or join a newer mutation revision',
    () async {
      _session();
      final posts = PostCacheRepository();
      await posts.load(
        subjectId: 'friend',
        fetch: () async => PostsPage(items: [_post(1)], hasMore: false),
      );
      final response = Completer<PostsPage>();
      final stale = posts.load(
        subjectId: 'friend',
        forceRefresh: true,
        fetch: () => response.future,
      );
      final staleCheck = expectLater(stale, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      posts.applyDeleted('owner', _post(1));
      var newReads = 0;
      await posts.load(
        subjectId: 'friend',
        forceRefresh: true,
        fetch: () async {
          newReads++;
          return const PostsPage(items: [], hasMore: false);
        },
      );
      response.complete(PostsPage(items: [_post(1)], hasMore: false));
      await staleCheck;
      expect(newReads, 1);
      expect((await posts.readCached('friend'))!.items, isEmpty);
    },
  );

  testWidgets(
    'reopening a profile immediately restores pages and position while refreshing',
    (tester) async {
      _session();
      ImageCacheRepository.instanceForTesting = ImageCacheRepository(
        cache: AppCache.instance,
        downloader: (_) async => Uint8List.fromList(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/u1sAAAAASUVORK5CYII=',
          ),
        ),
      );
      final posts = _Posts();
      Widget app() => MaterialApp(
        home: PublicProfilePage(
          userId: 'friend',
          userName: '朋友',
          authService: _Auth(),
          postService: posts,
        ),
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      var list = tester.widget<ListView>(find.byType(ListView).first);
      list.controller!.jumpTo(list.controller!.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ProfilePostGrid>(find.byType(ProfilePostGrid))
            .posts
            .length,
        24,
      );
      list.controller!.jumpTo(900);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());

      posts.refresh = Completer<PostsPage>();
      await tester.pumpWidget(app());
      await tester.pump();
      expect(
        tester
            .widget<ProfilePostGrid>(find.byType(ProfilePostGrid))
            .posts
            .length,
        24,
      );
      list = tester.widget<ListView>(find.byType(ListView).first);
      expect(list.controller!.offset, closeTo(900, 1));
      expect(posts.calls.last, (24, 0, true));
      posts.refresh!.complete(
        PostsPage(items: posts.data.take(24).toList(), hasMore: true),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ProfilePostGrid>(find.byType(ProfilePostGrid))
            .posts
            .length,
        24,
      );
      expect(list.controller!.offset, closeTo(900, 1));
      expect(tester.takeException(), isNull);
      await tester.runAsync(() => AppSession.instance.signOut());
      await tester.pump();
      expect(find.byType(ProfilePostGrid), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
