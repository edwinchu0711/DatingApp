import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/chat_draft_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';

void main() {
  test(
    'drafts stay separate by account and contact across repository instances',
    () async {
      final cache = AppCache(store: MemoryCacheStore());
      final repository = ChatDraftRepository(cache: cache);
      await repository.save(
        'alice',
        'bob',
        const ChatDraftSnapshot(text: '給 Bob 的草稿'),
        ticket: 0,
      );
      await repository.save(
        'alice',
        'chris',
        const ChatDraftSnapshot(text: '給 Chris 的草稿'),
        ticket: 0,
      );
      await repository.save(
        'dana',
        'bob',
        const ChatDraftSnapshot(text: 'Dana 的草稿'),
        ticket: 0,
      );
      final reopened = ChatDraftRepository(cache: AppCache(store: cache.store));
      expect((await reopened.load('alice', 'bob')).text, '給 Bob 的草稿');
      expect((await reopened.load('alice', 'chris')).text, '給 Chris 的草稿');
      expect((await reopened.load('dana', 'bob')).text, 'Dana 的草稿');
    },
  );

  test(
    'an interrupted in-flight attempt restores as unknown with the same id',
    () async {
      final cache = AppCache(store: MemoryCacheStore());
      final repository = ChatDraftRepository(cache: cache);
      await repository.save(
        'alice',
        'bob',
        ChatDraftSnapshot(
          attempts: [
            ManualChatAttempt(
              id: 'local_42',
              text: '還有送到嗎？',
              createdAt: DateTime.utc(2026, 9, 22),
              delivery: ManualChatDelivery.sending,
            ),
          ],
        ),
        ticket: 0,
      );
      final attempt = (await repository.load('alice', 'bob')).attempts.single;
      expect(attempt.id, 'local_42');
      expect(attempt.delivery, ManualChatDelivery.unknown);
      expect(attempt.text, '還有送到嗎？');
    },
  );

  test('logout clears private drafts and rejects a late save', () async {
    final cache = AppCache(store: MemoryCacheStore());
    final repository = ChatDraftRepository(cache: cache);
    final ticket = cache.generation('alice');
    await repository.save(
      'alice',
      'bob',
      const ChatDraftSnapshot(text: '私人草稿'),
      ticket: ticket,
    );
    await cache.clearUser('alice');
    await repository.save(
      'alice',
      'bob',
      const ChatDraftSnapshot(text: '遲到的寫入'),
      ticket: ticket,
    );
    cache.allow('alice');
    expect((await repository.load('alice', 'bob')).text, isEmpty);
    expect(await cache.store.keys(), isEmpty);
  });
}
