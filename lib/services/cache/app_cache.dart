import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'cache_store.dart';

/// Serialized writes and account generations prevent late requests resurrecting
/// data after logout. Cache failures never turn successful API reads into errors.
class AppCache {
  static final AppCache _defaultInstance = AppCache();
  @visibleForTesting
  static AppCache? instanceForTesting;
  static AppCache get instance => instanceForTesting ?? _defaultInstance;
  final CacheStore store;
  final Map<String, Map<String, dynamic>> _snapshots = {};
  final Map<String, int> _generations = {};
  final Set<String> _revoked = {};
  Future<void> _writes = Future.value();
  AppCache({CacheStore? store}) : store = store ?? createCacheStore();
  int generation(String user) => _generations[user] ?? 0;
  bool isCurrent(String user, int generation) =>
      !_revoked.contains(user) && this.generation(user) == generation;
  void allow(String user) => _revoked.remove(user);
  String prefix(String user) => 'account:${Uri.encodeComponent(user)}:';
  String key(String user, String kind, String id) =>
      '${prefix(user)}$kind:${Uri.encodeComponent(id)}';
  Map<String, dynamic>? peek(String user, String kind, String id) =>
      _snapshots[key(user, kind, id)];
  Future<Map<String, dynamic>?> load(
    String user,
    String kind,
    String id,
  ) async {
    if (_revoked.contains(user)) return null;
    final cacheKey = key(user, kind, id);
    if (_snapshots.containsKey(cacheKey)) return _snapshots[cacheKey];
    final ticket = generation(user);
    final value = await readJson(cacheKey);
    if (!isCurrent(user, ticket)) return null;
    if (value != null) _snapshots[cacheKey] = value;
    return value;
  }

  Future<Map<String, dynamic>?> readJson(String key) async {
    try {
      final bytes = await store.read(key);
      if (bytes == null) return null;
      final value = jsonDecode(utf8.decode(bytes));
      return value is Map ? Map<String, dynamic>.from(value) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> serial(Future<void> Function() operation) {
    final work = _writes.then((_) async {
      try {
        await operation();
      } catch (error) {
        debugPrint('Cache unavailable: $error');
      }
    });
    _writes = work;
    return work;
  }

  Future<void> save(
    String user,
    String kind,
    String id,
    Map<String, dynamic> value, {
    int? ticket,
  }) {
    final expected = ticket ?? generation(user);
    if (!isCurrent(user, expected)) return Future.value();
    final cacheKey = key(user, kind, id);
    // Snapshot callers may keep mutating their lists while I/O is pending.
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(value)));
    _snapshots[cacheKey] =
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    return serial(() async {
      if (isCurrent(user, expected)) {
        await store.write(cacheKey, bytes);
        if (!isCurrent(user, expected)) await store.remove(cacheKey);
      }
    });
  }

  Future<void> writeJsonDirect(
    String user,
    String kind,
    String id,
    Map<String, dynamic> value,
  ) async {
    final cacheKey = key(user, kind, id);
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(value)));
    await store.write(cacheKey, bytes);
    _snapshots[cacheKey] = value;
  }

  Future<void> remove(String user, String kind, String id) {
    final cacheKey = key(user, kind, id);
    _snapshots.remove(cacheKey);
    return serial(() => store.remove(cacheKey));
  }

  void revokeMemory(String user) {
    _generations[user] = generation(user) + 1;
    _revoked.add(user);
    _snapshots.removeWhere((key, _) => key.startsWith(prefix(user)));
  }

  Future<void> clearUser(String user) {
    revokeMemory(user);
    return serial(() async {
      for (final key in await store.keys()) {
        if (key.startsWith(prefix(user))) await store.remove(key);
      }
    });
  }
}

class MessageCache {
  static const limit = 50;
  final AppCache cache;
  MessageCache({AppCache? cache}) : cache = cache ?? AppCache.instance;
  Future<Map<String, dynamic>?> load(String user, String room) async {
    final value = await cache.load(user, 'messages', room);
    if (value == null) return null;
    if (value['messages'] is! List ||
        (value['messages'] as List).any((m) => m is! Map)) {
      await cache.remove(user, 'messages', room);
      return null;
    }
    return value;
  }

  Future<void> save(
    String user,
    String room,
    List<Map<String, dynamic>> messages, {
    Map<String, dynamic> state = const {},
    int? ticket,
  }) {
    return cache.save(user, 'messages', room, {
      ...state,
      'messages': messages
          .skip(messages.length > limit ? messages.length - limit : 0)
          .toList(),
      'saved_at': DateTime.now().toIso8601String(),
    }, ticket: ticket);
  }
}
