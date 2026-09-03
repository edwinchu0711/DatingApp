import 'package:dating_app/services/chat_list_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('blocking removes only the affected contact from local cache', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final cache = ChatListCacheService();
    await cache.save('owner', const <CachedChatContact>[
      CachedChatContact(
        id: 'blocked',
        name: 'Blocked',
        photoId: null,
        latestMessage: 'hidden',
      ),
      CachedChatContact(
        id: 'kept',
        name: 'Kept',
        photoId: null,
        latestMessage: 'visible',
      ),
    ]);

    await cache.removeContact('owner', 'blocked');

    final contacts = await cache.load('owner');
    expect(contacts, isNotNull);
    expect(contacts!.map((contact) => contact.id), <String>['kept']);
  });
}
