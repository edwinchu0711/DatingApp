import 'package:dating_app/services/chat_list_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('round-trips contacts through the cache', () async {
    final cache = ChatListCacheService();

    final contacts = [
      CachedChatContact(
        id: 'user-1',
        name: '小明',
        photoId: 'photo-1',
        latestMessage: '哈囉',
        mediatorUnreadCount: 2,
      ),
      CachedChatContact(
        id: 'user-2',
        name: '小美',
        photoId: null,
        latestMessage: '週末去哪裡？',
      ),
    ];

    await cache.save('owner', contacts);

    final loaded = await cache.load('owner');
    expect(loaded, isNotNull);
    expect(loaded!.length, 2);
    expect(loaded[0].id, 'user-1');
    expect(loaded[0].name, '小明');
    expect(loaded[0].photoId, 'photo-1');
    expect(loaded[0].latestMessage, '哈囉');
    expect(loaded[0].mediatorUnreadCount, 2);
    expect(loaded[1].photoId, isNull);
    expect(loaded[1].unread, isFalse);
  });

  test('load returns null when nothing cached yet', () async {
    final cache = ChatListCacheService();
    expect(await cache.load('owner'), isNull);
  });

  test('cache is isolated per user', () async {
    final cache = ChatListCacheService();

    await cache.save('owner-a', [
      const CachedChatContact(
        id: 'user-1',
        name: 'A',
        photoId: null,
        latestMessage: 'hi',
      ),
    ]);

    expect(await cache.load('owner-b'), isNull);
    expect(await cache.load('owner-a'), isNotNull);
  });

  test('corrupt cache payload is treated as a miss', () async {
    SharedPreferences.setMockInitialValues({
      'chat_list_cache_v1:owner': 'not-json{',
    });
    final cache = ChatListCacheService();
    expect(await cache.load('owner'), isNull);
  });

  test('isFresh reflects the save timestamp', () async {
    final cache = ChatListCacheService();
    await cache.save('owner', const []);
    expect(await cache.isFresh('owner'), isTrue);
    expect(
      await cache.isFresh('owner', maxAge: Duration.zero),
      isFalse,
    );
  });
}
