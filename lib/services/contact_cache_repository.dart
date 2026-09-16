import 'dart:async';

import 'app_session.dart';
import 'chat_list_cache.dart';
import 'matchmaking_api_service.dart';
import 'cache/app_cache.dart';

class ContactsSnapshot {
  const ContactsSnapshot({required this.items, required this.fetchedAt});

  final List<MatchContact> items;
  final DateTime fetchedAt;

  List<MatchContact> get userContacts =>
      items.where((contact) => contact.role == 'user').toList(growable: false);
}

class ContactsUpdate {
  const ContactsUpdate({required this.ownerId, required this.snapshot});

  final String ownerId;
  final ContactsSnapshot snapshot;
}

/// Shares the lightweight contact-list request between the startup warmup and
/// ChatListPage. Full profiles remain a separate, bounded enrichment step.
class ContactCacheRepository {
  static final ContactCacheRepository instance = ContactCacheRepository();

  static const ttl = Duration(minutes: 5);

  final Map<(String, int, int), ContactsSnapshot> _memory = {};
  final Map<(String, int, int), Future<ContactsSnapshot>> _pending = {};
  final StreamController<ContactsUpdate> _updates =
      StreamController<ContactsUpdate>.broadcast();

  Stream<ContactsUpdate> get updates => _updates.stream;

  Future<ContactsSnapshot?> readCached(String userId) async {
    final key = _key(userId);
    final memory = _memory[key];
    if (memory != null) return memory;

    final cached = await ChatListCacheService().load(userId);
    if (cached == null) return null;
    final fresh = await ChatListCacheService().isFresh(userId, maxAge: ttl);
    final snapshot = ContactsSnapshot(
      items: List<MatchContact>.unmodifiable(
        cached
            .map(
              (item) => MatchContact(
                id: item.id,
                name: item.name,
                role: 'user',
                context: '',
                isLocked: false,
                mediatorUnreadCount: item.mediatorUnreadCount,
                latestMessage: item.latestMessage,
                unread: item.unread,
                unreadCount: item.unread ? 1 : 0,
              ),
            )
            .toList(),
      ),
      fetchedAt: fresh ? DateTime.now() : DateTime(1970),
    );
    _memory[key] = snapshot;
    return snapshot;
  }

  Future<ContactsSnapshot> load(
    String userId, {
    required Future<List<MatchContact>> Function() fetch,
    bool forceRefresh = false,
  }) async {
    final cached = await readCached(userId);
    if (cached != null && AppSession.instance.readOnly) return cached;
    if (cached != null && !forceRefresh) {
      final age = DateTime.now().difference(cached.fetchedAt);
      if (age <= ttl) return cached;
      unawaited(
        _refresh(
          userId,
          fetch,
        ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return cached;
    }

    if (AppSession.instance.readOnly && cached == null) {
      throw StateError('聊天室清單尚未快取');
    }
    return _refresh(userId, fetch);
  }

  Future<ContactsSnapshot> _refresh(
    String userId,
    Future<List<MatchContact>> Function() fetch,
  ) {
    final key = _key(userId);
    final existing = _pending[key];
    if (existing != null) return existing;

    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(userId);
    final operation = () async {
      final contacts = await fetch();
      if (!_current(userId, epoch, generation)) {
        throw StateError('Account changed');
      }
      final snapshot = ContactsSnapshot(
        items: List<MatchContact>.unmodifiable(contacts),
        fetchedAt: DateTime.now(),
      );
      _memory[key] = snapshot;
      await _persist(userId, snapshot);
      _updates.add(ContactsUpdate(ownerId: userId, snapshot: snapshot));
      return snapshot;
    }();
    _pending[key] = operation;
    return operation.whenComplete(() {
      if (identical(_pending[key], operation)) _pending.remove(key);
    });
  }

  Future<void> _persist(String userId, ContactsSnapshot snapshot) {
    final items = snapshot.userContacts
        .map(
          (contact) => CachedChatContact(
            id: contact.id,
            name: contact.name,
            photoId: null,
            latestMessage: contact.latestMessage,
            unread: contact.unread,
            mediatorUnreadCount: contact.mediatorUnreadCount,
          ),
        )
        .toList(growable: false);
    return ChatListCacheService().save(userId, items);
  }

  (String, int, int) _key(String userId) =>
      (userId, AppSession.instance.epoch, AppCache.instance.generation(userId));

  bool _current(String userId, int epoch, int generation) =>
      AppSession.instance.epoch == epoch &&
      AppSession.instance.userId == userId &&
      AppCache.instance.isCurrent(userId, generation);

  void clearUser(String userId) {
    _memory.removeWhere((key, _) => key.$1 == userId);
    _pending.removeWhere((key, _) => key.$1 == userId);
  }

  void clear() {
    _memory.clear();
    _pending.clear();
  }
}
