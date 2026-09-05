import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/receiver_feedback_cache.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';

void main() {
  test(
    'feedback survives a new cache instance and stays account-scoped',
    () async {
      final store = MemoryCacheStore();
      final first = ReceiverFeedbackCache(cache: AppCache(store: store));
      await first.merge('alice', 'alice_bob', <String, String>{
        'risk-1': 'comfortable',
      });

      final restarted = ReceiverFeedbackCache(cache: AppCache(store: store));
      expect(await restarted.load('alice', 'alice_bob'), <String, String>{
        'risk-1': 'comfortable',
      });
      expect(await restarted.load('bob', 'alice_bob'), isEmpty);
    },
  );

  test(
    'only valid feedback is stored and the newest one hundred are retained',
    () async {
      final cache = ReceiverFeedbackCache(
        cache: AppCache(store: MemoryCacheStore()),
      );
      for (var index = 0; index < 105; index++) {
        await cache.merge('alice', 'room', <String, String>{
          'risk-$index': index.isEven ? 'comfortable' : 'uncomfortable',
          'invalid-$index': 'pending',
        });
      }

      final values = await cache.load('alice', 'room');
      expect(values, hasLength(100));
      expect(values.containsKey('risk-0'), isFalse);
      expect(values.containsKey('risk-104'), isTrue);
      expect(values.keys.any((value) => value.startsWith('invalid-')), isFalse);
    },
  );

  test('prompt watermark survives restart and feedback merges', () async {
    final store = MemoryCacheStore();
    final first = ReceiverFeedbackCache(cache: AppCache(store: store));
    final shownAt = DateTime.utc(2026, 9, 4, 12, 30);

    await first.markPromptShown('alice', 'alice_bob', shownAt);
    await first.merge('alice', 'alice_bob', <String, String>{
      'risk-1': 'comfortable',
    });

    final restarted = ReceiverFeedbackCache(cache: AppCache(store: store));
    final state = await restarted.loadState('alice', 'alice_bob');
    expect(state.lastPromptedAt, shownAt);
    expect(state.feedbackByMessage, <String, String>{'risk-1': 'comfortable'});
  });
}
