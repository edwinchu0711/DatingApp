import 'cache/app_cache.dart';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Serializable snapshot of one chat-list contact.
class CachedChatContact {
  final String id;
  final String name;
  final String? photoId;
  final String latestMessage;
  final bool unread;
  final int mediatorUnreadCount;

  const CachedChatContact({
    required this.id,
    required this.name,
    required this.photoId,
    required this.latestMessage,
    this.unread = false,
    this.mediatorUnreadCount = 0,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'photo_id': photoId,
    'latest_message': latestMessage,
    'unread': unread,
    'mediator_unread_count': mediatorUnreadCount,
  };

  static CachedChatContact? fromJson(dynamic json) {
    if (json is! Map) return null;
    return CachedChatContact(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      photoId: json['photo_id']?.toString(),
      latestMessage: json['latest_message']?.toString() ?? '',
      unread: json['unread'] == true,
      mediatorUnreadCount: (json['mediator_unread_count'] is num
          ? (json['mediator_unread_count'] as num).toInt()
          : int.tryParse(json['mediator_unread_count']?.toString() ?? '') ?? 0),
    );
  }
}

/// Persists the chat-list page content so entering the page can render
/// instantly from cache while fresh data loads in the background.
///
/// Data is stored per user so switching accounts never leaks contacts, and a
/// timestamp allows stale data to be discarded when a full refresh finishes.
class ChatListCacheService {
  static const String _keyPrefix = 'chat_list_cache_v1';

  String _key(String userId) => '$_keyPrefix:$userId';

  String get _currentUserIdKey => '$_keyPrefix:current_user';

  /// The last logged-in user id, persisted so the cached contact list can be
  /// located without any network call.
  Future<String?> loadUserId() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_currentUserIdKey);
    return (id == null || id.isEmpty) ? null : id;
  }

  Future<void> saveUserId(String userId) async {
    if (!AppCache.instance.isCurrent(
      userId,
      AppCache.instance.generation(userId),
    )) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_currentUserIdKey, userId);
  }

  Future<DateTime?> _cacheTime(SharedPreferences prefs, String userId) async {
    final raw = prefs.getString('$_keyPrefix:time:$userId');
    return raw == null ? null : DateTime.tryParse(raw);
  }

  /// Loads the cached contact list for [userId], or null when nothing is
  /// cached yet.
  Future<List<CachedChatContact>?> load(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(userId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final contacts = decoded
          .map(CachedChatContact.fromJson)
          .whereType<CachedChatContact>()
          .toList();
      return contacts.isEmpty ? null : contacts;
    } catch (_) {
      return null;
    }
  }

  /// Saves [contacts] for [userId] and marks them as the newest snapshot.
  Future<void> save(String userId, List<CachedChatContact> contacts) async {
    if (!AppCache.instance.isCurrent(
      userId,
      AppCache.instance.generation(userId),
    )) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(userId),
      jsonEncode(contacts.map((c) => c.toJson()).toList()),
    );
    await prefs.setString(
      '$_keyPrefix:time:$userId',
      DateTime.now().toIso8601String(),
    );
  }

  /// Removes one hidden/blocked contact from the local list snapshot.
  Future<void> removeContact(String userId, String contactId) async {
    final prefs = await SharedPreferences.getInstance();
    final contacts = await load(userId);
    if (contacts == null) return;
    final filtered = contacts
        .where((contact) => contact.id != contactId)
        .toList();
    await prefs.setString(
      _key(userId),
      jsonEncode(filtered.map((contact) => contact.toJson()).toList()),
    );
    await prefs.setString(
      '$_keyPrefix:time:$userId',
      DateTime.now().toIso8601String(),
    );
  }

  /// True when the cache is recent enough to keep showing while the network
  /// refresh is pending.
  Future<bool> isFresh(
    String userId, {
    Duration maxAge = const Duration(hours: 6),
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final time = await _cacheTime(prefs, userId);
    if (time == null) return false;
    return DateTime.now().difference(time) <= maxAge;
  }
}
