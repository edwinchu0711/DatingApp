import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/matching_home_cache.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';

void main() {
  late AppCache cache;
  setUp(() {
    cache = AppCache(store: MemoryCacheStore());
    AppSession.instance.epoch++;
    AppSession.instance.user = {r'$id': 'owner'};
  });
  tearDown(() {
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
  });

  test(
    'home display snapshot survives process-local cache recreation',
    () async {
      await MatchingHomeCache(cache: cache).save(
        'owner',
        {
          'analysis': {'my_context': '上次的近況'},
        },
        sessionEpoch: AppSession.instance.epoch,
        ticket: cache.generation('owner'),
      );
      final cold = MatchingHomeCache(cache: AppCache(store: cache.store));
      expect((await cold.load('owner'))!['analysis'], {'my_context': '上次的近況'});
    },
  );

  test(
    'an account cannot restore another account snapshot or resurrect data after logout',
    () async {
      final home = MatchingHomeCache(cache: cache);
      final epoch = AppSession.instance.epoch;
      final ticket = cache.generation('owner');
      await home.save(
        'owner',
        {
          'analysis': {'my_context': '私人內容'},
        },
        sessionEpoch: epoch,
        ticket: ticket,
      );
      AppSession.instance.epoch++;
      AppSession.instance.user = {r'$id': 'other'};
      expect(await home.load('owner'), isNull);
      await cache.clearUser('owner');
      await home.save(
        'owner',
        {
          'analysis': {'my_context': '晚回資料'},
        },
        sessionEpoch: epoch,
        ticket: ticket,
      );
      AppSession.instance.epoch++;
      AppSession.instance.user = {r'$id': 'owner'};
      cache.allow('owner');
      expect(await home.load('owner'), isNull);
    },
  );
}
