import 'package:dating_app/services/ai_room_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('round-trips the room list through the cache', () async {
    final cache = AiRoomCacheService();

    final rooms = [
      <String, dynamic>{
        'room_id': 'ai_room::owner::a',
        'title': '牽線提案',
        'needs_title': false,
        'is_legacy': false,
        'updated_at': 1000.0,
        'latest_message': 2000.0,
        'is_new': true,
      },
      <String, dynamic>{
        'room_id': 'owner_ai_assistant',
        'title': '找阿月配對',
        'needs_title': false,
        'is_legacy': true,
        'updated_at': 900.0,
        'latest_message': 1500.0,
      },
    ];

    await cache.save('owner', rooms);

    final loaded = await cache.load('owner');
    expect(loaded, isNotNull);
    expect(loaded!.length, 2);
    expect(loaded[0].roomId, 'ai_room::owner::a');
    expect(loaded[0].title, '牽線提案');
    expect(loaded[0].isNew, isTrue);
    expect(loaded[0].latestMessage, 2000.0);
    expect(loaded[1].isLegacy, isTrue);
    expect(loaded[1].isNew, isFalse);
  });

  test('load returns null when nothing cached yet', () async {
    final cache = AiRoomCacheService();
    expect(await cache.load('owner'), isNull);
  });

  test('preserves room-scoped assessment status', () async {
    final cache = AiRoomCacheService();
    await cache.save('owner', [
      <String, dynamic>{
        'room_id': 'ai_room::owner::deep',
        'title': '價值觀探索',
        'assessment_state': 'active',
        'assessment_kind': 'deep_profile',
        'assessment_revision': 4,
      },
    ]);

    final room = (await cache.load('owner'))!.single;
    expect(room.assessmentState, 'active');
    expect(room.assessmentKind, 'deep_profile');
    expect(room.assessmentRevision, 4);
    expect(room.toApiJson()['assessment_kind'], 'deep_profile');
  });

  test('cache is isolated per user', () async {
    final cache = AiRoomCacheService();
    await cache.save('owner', [
      <String, dynamic>{'room_id': 'r1', 'title': '房一'},
    ]);
    expect(await cache.load('other'), isNull);
    expect((await cache.load('owner'))!.length, 1);
  });

  test('clear removes the cached room list', () async {
    final cache = AiRoomCacheService();
    await cache.save('owner', [
      <String, dynamic>{'room_id': 'r1', 'title': '房一'},
    ]);
    await cache.clear('owner');
    expect(await cache.load('owner'), isNull);
  });

  test('corrupted cache payload loads as null', () async {
    SharedPreferences.setMockInitialValues({
      'ai_rooms_cache_v1:owner': 'not-json',
    });
    final cache = AiRoomCacheService();
    expect(await cache.load('owner'), isNull);
  });
}
