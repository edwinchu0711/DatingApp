import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'ai_room_title.dart';
import 'app_session.dart';
import 'cache/app_cache.dart';

typedef _RoomKey = (String, int, int);

class AiRoomsSnapshot {
  final List<Map<String, dynamic>> rooms;
  final DateTime fetchedAt;
  final Set<String> deletedIds;
  final Map<String, String> renamedTitles;
  final Map<String, Map<String, dynamic>> createdRooms;

  AiRoomsSnapshot({
    required Iterable<Map<String, dynamic>> rooms,
    required this.fetchedAt,
    Set<String> deletedIds = const {},
    Map<String, String> renamedTitles = const {},
    Map<String, Map<String, dynamic>> createdRooms = const {},
  }) : rooms = List.unmodifiable(
         rooms.map((room) => Map<String, dynamic>.unmodifiable(room)),
       ),
       deletedIds = Set.unmodifiable(deletedIds),
       renamedTitles = Map.unmodifiable(renamedTitles),
       createdRooms = Map.unmodifiable(createdRooms);

  Map<String, dynamic> toJson() => {
    'rooms': rooms,
    'fetched_at': fetchedAt.toIso8601String(),
    'deleted_ids': deletedIds.toList(),
    'renamed_titles': renamedTitles,
    'created_rooms': createdRooms,
  };

  static AiRoomsSnapshot? fromJson(Map<String, dynamic>? value) {
    if (value == null || value['rooms'] is! List) return null;
    final renamed = value['renamed_titles'];
    final created = value['created_rooms'];
    return AiRoomsSnapshot(
      rooms: (value['rooms'] as List).whereType<Map>().map(
        (room) => Map<String, dynamic>.from(room),
      ),
      fetchedAt:
          DateTime.tryParse('${value['fetched_at'] ?? ''}') ?? DateTime(1970),
      deletedIds: (value['deleted_ids'] as List? ?? const [])
          .map((id) => '$id')
          .toSet(),
      renamedTitles: renamed is Map
          ? {
              for (final entry in renamed.entries)
                '${entry.key}': '${entry.value}',
            }
          : const {},
      createdRooms: created is Map
          ? {
              for (final entry in created.entries)
                if (entry.value is Map)
                  '${entry.key}': Map<String, dynamic>.from(entry.value as Map),
            }
          : const {},
    );
  }
}

class AiRoomsUpdate {
  final String ownerId;
  final int sessionEpoch;
  final AiRoomsSnapshot snapshot;
  final bool authoritative;
  const AiRoomsUpdate(
    this.ownerId,
    this.sessionEpoch,
    this.snapshot, {
    this.authoritative = true,
  });
}

/// Shared by the main-page coordinator and every room menu. Reads are display
/// snapshots; mutations still go through the API's live authorization.
class AiRoomRepository {
  static final instance = AiRoomRepository();
  static const ttl = Duration(minutes: 5);
  final AppCache? _providedCache;
  final DateTime Function() _now;
  final Map<_RoomKey, AiRoomsSnapshot> _memory = {};
  final Map<_RoomKey, Future<AiRoomsSnapshot?>> _diskReads = {};
  final Map<_RoomKey, Future<List<Map<String, dynamic>>>> _pending = {};
  final Map<_RoomKey, int> _revisions = {};
  final Set<String> _legacyRevokedOwners = {};
  final _updates = StreamController<AiRoomsUpdate>.broadcast();

  AiRoomRepository({AppCache? cache, DateTime Function()? now})
    : _providedCache = cache,
      _now = now ?? DateTime.now;
  AppCache get _cache => _providedCache ?? AppCache.instance;
  Stream<AiRoomsUpdate> get updates => _updates.stream;
  _RoomKey _key(String owner) =>
      (owner, AppSession.instance.epoch, _cache.generation(owner));
  bool _current(_RoomKey key, AppCache cache) =>
      AppSession.instance.userId == key.$1 &&
      AppSession.instance.epoch == key.$2 &&
      cache.isCurrent(key.$1, key.$3);
  int _revision(_RoomKey key) => _revisions[key] ?? 0;
  int revisionFor(String owner) => _revision(_key(owner));
  void _ensureCurrent(_RoomKey key, AppCache cache) {
    if (!_current(key, cache)) throw StateError('Account changed');
  }

  List<Map<String, dynamic>>? peek(String owner) {
    final key = _key(owner);
    return _current(key, _cache) ? _memory[key]?.rooms : null;
  }

  Future<AiRoomsSnapshot?> readCached(String owner) {
    final key = _key(owner), cache = _cache;
    if (!_current(key, cache)) return Future.value();
    if (_memory[key] case final cached?) return Future.value(cached);
    return _diskReads.putIfAbsent(key, () async {
      final revision = _revision(key);
      try {
        var snapshot = AiRoomsSnapshot.fromJson(
          await cache.load(owner, 'ai_rooms', 'list'),
        );
        if (snapshot == null && !_legacyRevokedOwners.contains(owner)) {
          // One-way migration of the previous drawer-only metadata snapshot.
          try {
            final prefs = await SharedPreferences.getInstance();
            final raw = prefs.getString('ai_rooms_cache_v1:$owner');
            final decoded = raw == null ? null : jsonDecode(raw);
            if (decoded is List) {
              snapshot = AiRoomsSnapshot(
                rooms: decoded.whereType<Map>().map(
                  (room) => Map<String, dynamic>.from(room),
                ),
                fetchedAt: DateTime(1970),
              );
              if (_current(key, cache) &&
                  revision == _revision(key) &&
                  !_legacyRevokedOwners.contains(owner)) {
                await cache.save(
                  owner,
                  'ai_rooms',
                  'list',
                  snapshot.toJson(),
                  ticket: key.$3,
                );
                await _removeLegacy(owner);
              }
            }
          } catch (_) {}
        }
        if (!_current(key, cache)) return null;
        if (revision != _revision(key)) return _memory[key];
        if (snapshot != null) _memory[key] = snapshot;
        return snapshot;
      } finally {
        _diskReads.remove(key);
      }
    });
  }

  Future<List<Map<String, dynamic>>> load(
    String owner, {
    required Future<List<Map<String, dynamic>>> Function() fetch,
    bool forceRefresh = false,
  }) async {
    final key = _key(owner), cache = _cache;
    final cached = await readCached(owner);
    _ensureCurrent(key, cache);
    if (AppSession.instance.readOnly) {
      if (cached != null) return cached.rooms;
      throw StateError('阿月房間清單尚未快取');
    }
    if (cached != null && !forceRefresh) {
      final fresh = _now().difference(cached.fetchedAt) <= ttl;
      if (!fresh || cached.rooms.any(aiRoomTitlePending)) {
        unawaited(
          _refresh(
            key,
            cache,
            fetch,
          ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
        );
      }
      return cached.rooms;
    }
    return _refresh(key, cache, fetch);
  }

  Future<List<Map<String, dynamic>>> _refresh(
    _RoomKey key,
    AppCache cache,
    Future<List<Map<String, dynamic>>> Function() fetch,
  ) {
    final existing = _pending[key];
    if (existing != null) return existing;
    final revision = _revision(key);
    final operation = () async {
      final incoming = await fetch();
      _ensureCurrent(key, cache);
      // A successful create/rename/delete supersedes every earlier list read.
      if (revision != _revision(key)) {
        return _memory[key]?.rooms ?? const <Map<String, dynamic>>[];
      }
      final previous = _memory[key];
      final byId = {
        for (final room in previous?.rooms ?? const <Map<String, dynamic>>[])
          '${room['room_id'] ?? ''}': room,
      };
      final incomingIds = incoming
          .map((room) => '${room['room_id'] ?? ''}')
          .toSet();
      final renamed = Map<String, String>.from(
        previous?.renamedTitles ?? const {},
      );
      final created = Map<String, Map<String, dynamic>>.from(
        previous?.createdRooms ?? const {},
      );
      final rooms = <Map<String, dynamic>>[];
      for (final room in incoming) {
        final id = '${room['room_id'] ?? ''}';
        if (previous?.deletedIds.contains(id) == true) continue;
        var merged = mergeAiRoomTitle(room, previous: byId[id] ?? const {});
        final renamedTitle = renamed[id];
        if (renamedTitle != null) {
          if (room['title']?.toString().trim() == renamedTitle &&
              room['needs_title'] != true) {
            renamed.remove(id);
          } else {
            merged = {...merged, 'title': renamedTitle, 'needs_title': false};
          }
        }
        created.remove(id);
        rooms.add(merged);
      }
      rooms.addAll(created.values);
      final snapshot = AiRoomsSnapshot(
        rooms: rooms,
        fetchedAt: _now(),
        renamedTitles: renamed,
        createdRooms: created,
        deletedIds: (previous?.deletedIds ?? const <String>{}).intersection(
          incomingIds,
        ),
      );
      await _publish(key, cache, snapshot);
      _ensureCurrent(key, cache);
      return revision == _revision(key)
          ? snapshot.rooms
          : _memory[key]?.rooms ?? const <Map<String, dynamic>>[];
    }();
    _pending[key] = operation;
    return operation.whenComplete(() {
      if (identical(_pending[key], operation)) _pending.remove(key);
    });
  }

  Future<void> _publish(
    _RoomKey key,
    AppCache cache,
    AiRoomsSnapshot snapshot, {
    bool authoritative = true,
  }) async {
    _ensureCurrent(key, cache);
    _memory[key] = snapshot;
    _updates.add(
      AiRoomsUpdate(key.$1, key.$2, snapshot, authoritative: authoritative),
    );
    await cache.save(
      key.$1,
      'ai_rooms',
      'list',
      snapshot.toJson(),
      ticket: key.$3,
    );
  }

  Future<void> _mutate(
    String owner,
    AiRoomsSnapshot Function(AiRoomsSnapshot) update,
  ) async {
    final key = _key(owner), cache = _cache;
    final restored = await readCached(owner);
    _ensureCurrent(key, cache);
    final previous = _memory[key] ?? restored;
    _revisions[key] = _revision(key) + 1;
    _pending.remove(key);
    await _publish(
      key,
      cache,
      update(
        previous ?? AiRoomsSnapshot(rooms: const [], fetchedAt: DateTime(1970)),
      ),
    );
  }

  Future<void> recordCreated(String owner, Map<String, dynamic> room) =>
      _mutate(owner, (previous) {
        final id = '${room['room_id'] ?? ''}';
        if (id.isEmpty) return previous;
        return AiRoomsSnapshot(
          rooms: [room, ...previous.rooms.where((r) => r['room_id'] != id)],
          fetchedAt: DateTime(1970),
          deletedIds: {...previous.deletedIds}..remove(id),
          renamedTitles: previous.renamedTitles,
          createdRooms: {...previous.createdRooms, id: room},
        );
      });

  Future<void> recordRenamed(String owner, String roomId, String title) =>
      _mutate(owner, (previous) {
        final rooms = [
          for (final room in previous.rooms)
            if (room['room_id'] == roomId)
              {...room, 'title': title, 'needs_title': false}
            else
              room,
        ];
        return AiRoomsSnapshot(
          rooms: rooms,
          fetchedAt: DateTime(1970),
          deletedIds: previous.deletedIds,
          renamedTitles: {...previous.renamedTitles, roomId: title},
          createdRooms: {
            for (final entry in previous.createdRooms.entries)
              entry.key: entry.key == roomId
                  ? {...entry.value, 'title': title, 'needs_title': false}
                  : entry.value,
          },
        );
      });

  Future<void> recordDeleted(String owner, String roomId) => _mutate(
    owner,
    (previous) => AiRoomsSnapshot(
      rooms: previous.rooms.where((room) => room['room_id'] != roomId),
      fetchedAt: DateTime(1970),
      deletedIds: {...previous.deletedIds, roomId},
      renamedTitles: {...previous.renamedTitles}..remove(roomId),
      createdRooms: {...previous.createdRooms}..remove(roomId),
    ),
  );

  Future<void> invalidate(String owner) => _mutate(
    owner,
    (previous) => AiRoomsSnapshot(
      rooms: previous.rooms,
      fetchedAt: DateTime(1970),
      deletedIds: previous.deletedIds,
      renamedTitles: previous.renamedTitles,
      createdRooms: previous.createdRooms,
    ),
  );

  Future<void> rememberPreview(
    String owner,
    String roomId,
    String preview,
  ) async {
    if (preview.trim().isEmpty) return;
    final key = _key(owner), cache = _cache;
    final revision = _revision(key);
    final restored = await readCached(owner);
    if (restored == null ||
        !_current(key, cache) ||
        revision != _revision(key)) {
      return;
    }
    // A normal metadata refresh does not change the mutation revision. Keep
    // the newest title/counts if one completed while the cache read awaited.
    final previous = _memory[key] ?? restored;
    if (previous.rooms.any(
      (room) =>
          room['room_id'] == roomId && room['local_title_preview'] == preview,
    )) {
      return;
    }
    await _publish(
      key,
      cache,
      AiRoomsSnapshot(
        rooms: [
          for (final room in previous.rooms)
            if (room['room_id'] == roomId)
              {...room, 'local_title_preview': preview}
            else
              room,
        ],
        fetchedAt: previous.fetchedAt,
        deletedIds: previous.deletedIds,
        renamedTitles: previous.renamedTitles,
        createdRooms: previous.createdRooms,
      ),
      authoritative: false,
    );
  }

  void clearUser(String owner) {
    // Logout cleanup cannot rely on a later epoch: a rapid re-login must not
    // hydrate an old SharedPreferences snapshot while removal is in flight.
    _legacyRevokedOwners.add(owner);
    unawaited(_removeLegacy(owner));
    for (final key in {
      ..._memory.keys,
      ..._pending.keys,
      ..._diskReads.keys,
    }.where((key) => key.$1 == owner)) {
      _revisions[key] = _revision(key) + 1;
      _memory.remove(key);
      _pending.remove(key);
      _diskReads.remove(key);
    }
  }

  Future<void> _removeLegacy(String owner) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('ai_rooms_cache_v1:$owner');
      if (prefs.getString('ai_rooms_cache_v1:current_user') == owner) {
        await prefs.remove('ai_rooms_cache_v1:current_user');
      }
    } catch (_) {
      // The synchronous migration block above still protects this process.
    }
  }
}
