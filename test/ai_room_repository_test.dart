import 'dart:async';
import 'dart:convert';

import 'package:dating_app/services/ai_room_repository.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_cache_store.dart';

Map<String, dynamic> room(String id, String title) => {
  'room_id': id,
  'title': title,
  'needs_title': false,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppCache cache;
  late AiRoomRepository repository;
  late DateTime now;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.utc(2026, 9, 22, 12);
    cache = AppCache(store: MemoryCacheStore());
    AppSession.instance.epoch++;
    AppSession.instance.user = {r'$id': 'owner'};
    AppSession.instance.mode = SessionMode.online;
    repository = AiRoomRepository(cache: cache, now: () => now);
  });
  tearDown(() {
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
  });

  test(
    'concurrent cold reads share one request; fresh disk metadata survives a recreated repository',
    () async {
      final gate = Completer<List<Map<String, dynamic>>>();
      var reads = 0;
      Future<List<Map<String, dynamic>>> fetch() {
        reads++;
        return gate.future;
      }

      final first = repository.load('owner', fetch: fetch);
      final second = repository.load('owner', fetch: fetch);
      await Future<void>.delayed(Duration.zero);
      expect(reads, 1);
      gate.complete([room('a', '真實標題')]);
      await Future.wait([first, second]);
      final reopened = AiRoomRepository(
        cache: AppCache(store: cache.store),
        now: () => now,
      );
      final restored = await reopened.load(
        'owner',
        fetch: () async {
          reads++;
          return [room('wrong', '不該讀取')];
        },
      );
      expect(restored.single['title'], '真實標題');
      expect(reads, 1);
    },
  );

  test(
    'expired data renders immediately while only one background refresh runs',
    () async {
      await repository.load('owner', fetch: () async => [room('a', '快取標題')]);
      now = now.add(const Duration(minutes: 6));
      final gate = Completer<List<Map<String, dynamic>>>();
      var reads = 0;
      Future<List<Map<String, dynamic>>> fetch() {
        reads++;
        return gate.future;
      }

      expect(
        (await repository.load('owner', fetch: fetch)).single['title'],
        '快取標題',
      );
      expect(
        (await repository.load('owner', fetch: fetch)).single['title'],
        '快取標題',
      );
      expect(reads, 1);
      gate.complete([room('a', '更新標題')]);
      await Future<void>.delayed(Duration.zero);
      expect(repository.peek('owner')!.single['title'], '更新標題');
    },
  );

  test(
    'a late list and temporarily stale server projection cannot undo a successful rename',
    () async {
      await repository.load('owner', fetch: () async => [room('a', '原名')]);
      final gate = Completer<List<Map<String, dynamic>>>();
      final staleRead = repository.load(
        'owner',
        fetch: () => gate.future,
        forceRefresh: true,
      );
      await Future<void>.delayed(Duration.zero);
      await repository.recordRenamed('owner', 'a', '使用者新名稱');
      gate.complete([room('a', '原名')]);
      expect((await staleRead).single['title'], '使用者新名稱');
      final stillStale = await repository.load(
        'owner',
        fetch: () async => [room('a', '原名')],
        forceRefresh: true,
      );
      expect(stillStale.single['title'], '使用者新名稱');
      await repository.load(
        'owner',
        fetch: () async => [room('a', '使用者新名稱')],
        forceRefresh: true,
      );
      final laterEdit = await repository.load(
        'owner',
        fetch: () async => [room('a', '後來的新名稱')],
        forceRefresh: true,
      );
      expect(laterEdit.single['title'], '後來的新名稱');
    },
  );

  test(
    'deletion tombstones hide late and stale rows until the server acknowledges deletion',
    () async {
      await repository.load(
        'owner',
        fetch: () async => [room('a', '要刪除'), room('b', '保留')],
      );
      final gate = Completer<List<Map<String, dynamic>>>();
      final oldRead = repository.load(
        'owner',
        fetch: () => gate.future,
        forceRefresh: true,
      );
      await Future<void>.delayed(Duration.zero);
      await repository.recordDeleted('owner', 'a');
      gate.complete([room('a', '要刪除'), room('b', '保留')]);
      expect((await oldRead).map((r) => r['room_id']), ['b']);
      final stale = await repository.load(
        'owner',
        fetch: () async => [room('a', '要刪除'), room('b', '保留')],
        forceRefresh: true,
      );
      expect(stale.map((r) => r['room_id']), ['b']);
      final reopened = AiRoomRepository(
        cache: AppCache(store: cache.store),
        now: () => now,
      );
      expect(
        (await reopened.readCached('owner'))!.rooms.map((r) => r['room_id']),
        ['b'],
      );
    },
  );

  test(
    'concurrent creates survive an older list that does not contain either room',
    () async {
      final gate = Completer<List<Map<String, dynamic>>>();
      final oldRead = repository.load(
        'owner',
        fetch: () => gate.future,
        forceRefresh: true,
      );
      await Future<void>.delayed(Duration.zero);
      await Future.wait([
        repository.recordCreated('owner', room('a', '第一個')),
        repository.recordCreated('owner', room('b', '第二個')),
      ]);
      gate.complete([]);
      expect((await oldRead).map((r) => r['room_id']).toSet(), {'a', 'b'});
      final stale = await repository.load(
        'owner',
        fetch: () async => [],
        forceRefresh: true,
      );
      expect(stale.map((r) => r['room_id']).toSet(), {'a', 'b'});
    },
  );

  test(
    'pending title refresh bypasses freshness and a preview does not become canonical',
    () async {
      await repository.load(
        'owner',
        fetch: () async => [
          {'room_id': 'a', 'title': '', 'needs_title': true},
        ],
      );
      await repository.rememberPreview('owner', 'a', '使用者已說的話');
      var reads = 0;
      final updated = await repository.load(
        'owner',
        forceRefresh: true,
        fetch: () async {
          reads++;
          return [room('a', '後端真正標題')];
        },
      );
      expect(reads, 1);
      expect(updated.single['title'], '後端真正標題');
      expect(updated.single['local_title_preview'], '使用者已說的話');
      expect(updated.single['needs_title'], isFalse);
    },
  );

  test(
    'old account responses are rejected and never persisted after logout and reentry',
    () async {
      final gate = Completer<List<Map<String, dynamic>>>();
      final oldRead = repository.load('owner', fetch: () => gate.future);
      final rejected = expectLater(oldRead, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      await cache.clearUser('owner');
      AppSession.instance.epoch++;
      AppSession.instance.user = {r'$id': 'other'};
      gate.complete([room('private', '舊帳號資料')]);
      await rejected;
      expect(repository.peek('owner'), isNull);
      expect(await repository.readCached('owner'), isNull);
      AppSession.instance.epoch++;
      AppSession.instance.user = {r'$id': 'owner'};
      cache.allow('owner');
      expect(await repository.readCached('owner'), isNull);
    },
  );

  test(
    'logout blocks legacy migration immediately and removes its persisted source',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'ai_rooms_cache_v1:owner',
        jsonEncode([room('old', '登出前舊資料')]),
      );
      await prefs.setString('ai_rooms_cache_v1:current_user', 'owner');
      repository.clearUser('owner');
      AppSession.instance.epoch++;
      expect(await repository.readCached('owner'), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(prefs.getString('ai_rooms_cache_v1:owner'), isNull);
      expect(prefs.getString('ai_rooms_cache_v1:current_user'), isNull);
      final reopened = AiRoomRepository(cache: AppCache(store: cache.store));
      expect(await reopened.readCached('owner'), isNull);
    },
  );

  test(
    'a preview write cannot revert metadata refreshed during its await',
    () async {
      await repository.load(
        'owner',
        fetch: () async => [
          {...room('a', '舊標題'), 'unread_count': 1},
        ],
      );
      final gate = Completer<List<Map<String, dynamic>>>();
      final refresh = repository.load(
        'owner',
        fetch: () => gate.future,
        forceRefresh: true,
      );
      await Future<void>.delayed(Duration.zero);
      gate.complete([
        {...room('a', '最新標題'), 'unread_count': 8},
      ]);
      final preview = repository.rememberPreview('owner', 'a', '只新增本機預覽');
      await Future.wait([refresh, preview]);
      final latest = repository.peek('owner')!.single;
      expect(latest['title'], '最新標題');
      expect(latest['unread_count'], 8);
      expect(latest['local_title_preview'], '只新增本機預覽');
    },
  );
}
