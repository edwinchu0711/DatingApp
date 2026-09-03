import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/image_cache_repository.dart';
import 'support/memory_cache_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'all room snapshots retain newest 50, preserve multiline and isolate accounts',
    () async {
      final store = MemoryCacheStore();
      final cache = MessageCache(cache: AppCache(store: store));
      for (final room in [
        'pair:1',
        'public:legacy',
        'public:room',
        'private:2',
        'personality:default',
      ]) {
        await cache.save(
          'alice',
          room,
          List.generate(75, (i) => {'id': i, 'content': '第 $i 則\n第二行\n\n第四行'}),
        );
        final restarted = MessageCache(cache: AppCache(store: store));
        final loaded = await restarted.load('alice', room);
        expect(loaded!['messages'], hasLength(50));
        expect(loaded['messages'].first['id'], 25);
        expect(loaded['messages'].last['content'], contains('\n\n'));
        expect(await restarted.load('bob', room), isNull);
      }
    },
  );
  test(
    'revoked generations cannot resurrect data even after re-login',
    () async {
      final store = MemoryCacheStore();
      final cache = AppCache(store: store);
      final ticket = cache.generation('alice');
      await cache.save('alice', 'messages', 'room', {'messages': []});
      await cache.clearUser('alice');
      cache.allow('alice');
      await cache.save('alice', 'messages', 'room', {
        'secret': 'late',
      }, ticket: ticket);
      expect(await cache.load('alice', 'messages', 'room'), isNull);
      expect(store.entries, isEmpty);
    },
  );
  test('corrupt snapshots are cache misses', () async {
    final store = MemoryCacheStore();
    final cache = AppCache(store: store);
    await store.write(
      cache.key('alice', 'messages', 'room'),
      Uint8List.fromList([1, 2]),
    );
    expect(await cache.load('alice', 'messages', 'room'), isNull);
  });
  test(
    'images deduplicate downloads and survive a new repository instance',
    () async {
      final store = MemoryCacheStore();
      var requests = 0;
      final repo = ImageCacheRepository(
        cache: AppCache(store: store),
        downloader: (_) async {
          requests++;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          return Uint8List.fromList([1, 2, 3]);
        },
      );
      const ref = ImageResource(owner: 'alice', bucket: 'avatars', id: 'a');
      await Future.wait(List.generate(8, (_) => repo.load(ref)));
      expect(requests, 1);
      final restarted = ImageCacheRepository(
        cache: AppCache(store: store),
        downloader: (_) async => throw StateError('offline'),
      );
      expect(await restarted.load(ref), [1, 2, 3]);
    },
  );
  test('image budget evicts least recently used file', () async {
    final store = MemoryCacheStore();
    final repo = ImageCacheRepository(
      cache: AppCache(store: store),
      maxBytes: 6,
      downloader: (_) async => Uint8List.fromList([1, 2, 3]),
    );
    for (final id in ['a', 'b', 'c']) {
      await repo.load(ImageResource(owner: 'alice', bucket: 'posts', id: id));
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    final imageKeys = (await store.keys())
        .where((key) => key.contains(':image:'))
        .toList();
    expect(imageKeys, hasLength(2));
    expect(imageKeys.any((key) => key.endsWith('posts%3Aa')), isFalse);
  });
  test('logout during an image download never writes the response', () async {
    final store = MemoryCacheStore();
    final cache = AppCache(store: store);
    final gate = Completer<Uint8List>();
    final repo = ImageCacheRepository(
      cache: cache,
      downloader: (_) => gate.future,
    );
    final loading = repo.load(
      const ImageResource(owner: 'alice', bucket: 'posts', id: 'a'),
    );
    final rejected = expectLater(loading, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    await cache.clearUser('alice');
    gate.complete(Uint8List.fromList([1]));
    await rejected;
    expect(store.entries, isEmpty);
  });
}
