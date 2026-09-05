import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/sender_cooldown_cache.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';

void main() {
  test(
    'cooldown survives page recreation and decreases by wall clock',
    () async {
      final store = MemoryCacheStore();
      final now = DateTime.utc(2026, 9, 5, 12);
      final first = SenderCooldownCache(cache: AppCache(store: store));
      await first.remember('alice', 'alice_bob', 60, now: now);
      expect(first.peekRemaining('alice', 'alice_bob', now: now), 60);

      final recreated = SenderCooldownCache(cache: AppCache(store: store));
      expect(
        await recreated.remaining(
          'alice',
          'alice_bob',
          now: now.add(const Duration(seconds: 7)),
        ),
        53,
      );
    },
  );

  test(
    'a late zero server response cannot briefly unlock local cooldown',
    () async {
      final cache = SenderCooldownCache(
        cache: AppCache(store: MemoryCacheStore()),
      );
      final now = DateTime.utc(2026, 9, 5, 12);
      await cache.remember('alice', 'room', 1800, now: now);

      final effective = await cache.mergeServerRemaining(
        'alice',
        'room',
        0,
        now: now.add(const Duration(seconds: 5)),
      );

      expect(effective, 1795);
    },
  );

  test(
    'a newer server sanction extends but never shortens the deadline',
    () async {
      final cache = SenderCooldownCache(
        cache: AppCache(store: MemoryCacheStore()),
      );
      final now = DateTime.utc(2026, 9, 5, 12);
      await cache.remember('alice', 'room', 60, now: now);

      expect(
        await cache.mergeServerRemaining(
          'alice',
          'room',
          1800,
          now: now.add(const Duration(seconds: 1)),
        ),
        1800,
      );
    },
  );

  test('expired cooldown clears itself and remains account scoped', () async {
    final store = MemoryCacheStore();
    final cache = SenderCooldownCache(cache: AppCache(store: store));
    final now = DateTime.utc(2026, 9, 5, 12);
    await cache.remember('alice', 'room', 1, now: now);

    expect(
      await cache.remaining(
        'alice',
        'room',
        now: now.add(const Duration(seconds: 2)),
      ),
      0,
    );
    expect(await cache.remaining('bob', 'room', now: now), 0);
  });
}
