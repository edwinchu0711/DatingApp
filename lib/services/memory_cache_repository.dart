import 'dart:async';

import 'app_session.dart';
import 'ayue_v3_api_service.dart';
import 'memory_cache_events.dart';
import 'preference_lifecycle_models.dart';

class MemoryCacheInvalidated implements Exception {}

class _MemoryEntry<T> {
  final List<T> items;
  final DateTime fetchedAt;
  final bool needsRefresh;
  _MemoryEntry(Iterable<T> items, this.fetchedAt, {this.needsRefresh = false})
    : items = List<T>.unmodifiable(items);
}

class MemoryCacheSnapshot {
  final List<AyueProfileMemory>? profile;
  final List<AyueRelationshipMemory>? relationships;
  const MemoryCacheSnapshot({this.profile, this.relationships});
}

/// Brief, memory-only snapshots; sensitive memories are not written to disk.
/// Profile and each relationship filter have independent reads and failures.
class MemoryCacheRepository {
  static final instance = MemoryCacheRepository();
  static const ttl = Duration(seconds: 90);
  final DateTime Function() _now;
  final AyueV3ApiService Function() _apiFactory;
  AyueV3ApiService? _ownedApi;
  AyueV3ApiService get api => _ownedApi ??= _apiFactory();
  final _profiles = <(String, int, int), _MemoryEntry<AyueProfileMemory>>{};
  // Full authoritative source is memory-only, never reconstructed from the
  // legacy display projection. Cached references are not mutation authority.
  final _preferenceSources =
      <
        (String, int, int),
        ({PreferenceSource source, DateTime fetchedAt, bool stale})
      >{};
  final _sourcePending =
      <((String, int, int), int), Future<PreferenceSource>>{};
  final _relationships =
      <(String, int, int, String?), _MemoryEntry<AyueRelationshipMemory>>{};
  final _profileRevisions = <(String, int, int), int>{};
  final _relationshipRevisions = <(String, int, int), int>{};
  final _profilePending =
      <((String, int, int), int), Future<List<AyueProfileMemory>>>{};
  final _relationshipPending =
      <
        ((String, int, int, String?), int),
        Future<List<AyueRelationshipMemory>>
      >{};
  final _updates = StreamController<MemoryCacheChange>.broadcast(sync: true);
  late final StreamSubscription<MemoryCacheChange> _subscription;
  late (String?, int) _session;
  bool _disposed = false;

  MemoryCacheRepository({
    DateTime Function()? now,
    AyueV3ApiService Function()? apiFactory,
  }) : _now = now ?? DateTime.now,
       _apiFactory = apiFactory ?? AyueV3ApiService.new {
    _session = (AppSession.instance.userId, AppSession.instance.epoch);
    AppSession.instance.addListener(_onSessionChanged);
    _subscription = MemoryCacheEvents.changes.listen(_onMutation);
  }

  Stream<MemoryCacheChange> get updates => _updates.stream;

  void _onSessionChanged() {
    final session = (AppSession.instance.userId, AppSession.instance.epoch);
    if (session == _session) return;
    _session = session;
    _profiles.clear();
    _preferenceSources.clear();
    _sourcePending.clear();
    _relationships.clear();
    _profilePending.clear();
    _relationshipPending.clear();
    _profileRevisions.clear();
    _relationshipRevisions.clear();
  }

  void _prune() {
    _onSessionChanged();
    _profiles.removeWhere(
      (_, value) => _now().difference(value.fetchedAt) >= ttl,
    );
    _preferenceSources.removeWhere(
      (_, entry) => _now().difference(entry.fetchedAt) >= ttl,
    );
    _relationships.removeWhere(
      (_, value) => _now().difference(value.fetchedAt) >= ttl,
    );
    while (_relationships.length > 32) {
      _relationships.remove(_relationships.keys.first);
    }
  }

  MemoryCacheSnapshot peek(String ownerId, {String? otherUserId}) {
    _prune();
    final scope = MemoryCacheScope.capture(ownerId);
    if (!scope.cacheable || !scope.current || _disposed) {
      return const MemoryCacheSnapshot();
    }
    return MemoryCacheSnapshot(
      profile: otherUserId == null ? _profiles[scope.key]?.items : null,
      relationships:
          _relationships[(
                scope.key.$1,
                scope.key.$2,
                scope.key.$3,
                otherUserId,
              )]
              ?.items,
    );
  }

  PreferenceSource? peekPreferenceSource(String ownerId) {
    _prune();
    final scope = MemoryCacheScope.capture(ownerId);
    if (!scope.cacheable || !scope.current || _disposed) return null;
    return _preferenceSources[scope.key]?.source;
  }

  Future<PreferenceSource> loadPreferenceSource(
    String ownerId, {
    required Future<PreferenceSource> Function() fetch,
    bool forceRefresh = false,
  }) {
    _prune();
    final scope = MemoryCacheScope.capture(ownerId);
    if (!scope.current || _disposed) {
      return Future.error(MemoryCacheInvalidated());
    }
    final revision = _profileRevisions[scope.key] ?? 0;
    final cached = scope.cacheable ? _preferenceSources[scope.key] : null;
    if (!forceRefresh && cached != null && !cached.stale) {
      return Future.value(cached.source);
    }
    final key = (scope.key, revision);
    return _sourcePending[key] ??= () async {
      try {
        final source = await Future.sync(fetch);
        if (_disposed ||
            !scope.current ||
            revision != (_profileRevisions[scope.key] ?? 0)) {
          throw MemoryCacheInvalidated();
        }
        if (scope.cacheable) {
          _preferenceSources[scope.key] = (
            source: source,
            fetchedAt: _now(),
            stale: false,
          );
          // Compatibility display cache; only the full source supplies refs
          // and receipts to the management surface.
          _profiles[scope.key] = _MemoryEntry(
            source.items.map(
              (item) => AyueProfileMemory(
                key: item.key ?? '',
                label: item.text,
                stance: item.polarity == 'PREFERS' ? 'like' : 'avoid',
                category: 'preference',
                identityStatus: item.identityStatus,
              ),
            ),
            _now(),
          );
        }
        return source;
      } finally {
        _sourcePending.remove(key);
      }
    }();
  }

  Future<List<AyueProfileMemory>> loadProfile(
    String ownerId, {
    required Future<List<AyueProfileMemory>> Function() fetch,
    bool forceRefresh = false,
  }) {
    _prune();
    final scope = MemoryCacheScope.capture(ownerId);
    final revision = _profileRevisions[scope.key] ?? 0;
    final cached = scope.cacheable ? _profiles[scope.key] : null;
    if (!scope.current || _disposed) {
      return Future.error(MemoryCacheInvalidated());
    }
    if (!forceRefresh && cached != null && !cached.needsRefresh) {
      return Future.value(cached.items);
    }
    final key = (scope.key, revision);
    return _profilePending[key] ??= () async {
      try {
        final values = await Future.sync(fetch);
        if (_disposed ||
            !scope.current ||
            revision != (_profileRevisions[scope.key] ?? 0)) {
          throw MemoryCacheInvalidated();
        }
        final items = List<AyueProfileMemory>.unmodifiable(values);
        if (scope.cacheable) _profiles[scope.key] = _MemoryEntry(items, _now());
        return items;
      } finally {
        _profilePending.remove(key);
      }
    }();
  }

  Future<List<AyueRelationshipMemory>> loadRelationships(
    String ownerId, {
    String? otherUserId,
    required Future<List<AyueRelationshipMemory>> Function() fetch,
    bool forceRefresh = false,
  }) {
    _prune();
    final scope = MemoryCacheScope.capture(ownerId);
    final filter = (scope.key.$1, scope.key.$2, scope.key.$3, otherUserId);
    final revision = _relationshipRevisions[scope.key] ?? 0;
    final cached = scope.cacheable ? _relationships[filter] : null;
    if (!scope.current || _disposed) {
      return Future.error(MemoryCacheInvalidated());
    }
    if (!forceRefresh && cached != null && !cached.needsRefresh) {
      return Future.value(cached.items);
    }
    final key = (filter, revision);
    return _relationshipPending[key] ??= () async {
      try {
        final values = await Future.sync(fetch);
        if (_disposed ||
            !scope.current ||
            revision != (_relationshipRevisions[scope.key] ?? 0)) {
          throw MemoryCacheInvalidated();
        }
        final items = List<AyueRelationshipMemory>.unmodifiable(values);
        if (scope.cacheable) {
          _relationships[filter] = _MemoryEntry(items, _now());
        }
        return items;
      } finally {
        _relationshipPending.remove(key);
      }
    }();
  }

  static List<AyueProfileMemory> applyProfileChange(
    List<AyueProfileMemory> previous,
    MemoryCacheChange change,
  ) {
    final items = previous.where((item) => item.key != change.id).toList();
    if (change.value != null) {
      items.add(AyueProfileMemory.fromJson(change.value!));
    }
    return List.unmodifiable(items);
  }

  static List<AyueRelationshipMemory> applyRelationshipChange(
    List<AyueRelationshipMemory> previous,
    MemoryCacheChange change, {
    String? otherUserId,
  }) {
    final replacement = change.value == null
        ? null
        : AyueRelationshipMemory.fromJson(change.value!);
    final items = previous.where((item) => item.memoryId != change.id).toList();
    if (replacement != null &&
        (otherUserId == null || replacement.otherUserId == otherUserId)) {
      items.add(replacement);
    }
    return List.unmodifiable(items);
  }

  void _onMutation(MemoryCacheChange change) {
    if (_disposed || !change.scope.current) return;
    final owner = change.scope.key;
    if (change.kind == MemoryCacheKind.profile) {
      _profileRevisions[owner] = (_profileRevisions[owner] ?? 0) + 1;
      final source = _preferenceSources[owner];
      if (source != null) {
        _preferenceSources[owner] = (
          source: source.source,
          fetchedAt: source.fetchedAt,
          stale: true,
        );
      }
      final entry = _profiles[owner];
      if (entry != null) {
        _profiles[owner] = _MemoryEntry(
          applyProfileChange(entry.items, change),
          _now(),
          needsRefresh: true,
        );
      }
    } else {
      _relationshipRevisions[owner] = (_relationshipRevisions[owner] ?? 0) + 1;
      for (final key in _relationships.keys.toList()) {
        if ((key.$1, key.$2, key.$3) != owner) continue;
        final entry = _relationships[key]!;
        _relationships[key] = _MemoryEntry(
          applyRelationshipChange(entry.items, change, otherUserId: key.$4),
          _now(),
          needsRefresh: true,
        );
      }
    }
    _updates.add(change);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _ownedApi?.dispose();
    AppSession.instance.removeListener(_onSessionChanged);
    unawaited(_subscription.cancel());
    unawaited(_updates.close());
    _profiles.clear();
    _preferenceSources.clear();
    _sourcePending.clear();
    _relationships.clear();
    _profilePending.clear();
    _relationshipPending.clear();
  }
}
