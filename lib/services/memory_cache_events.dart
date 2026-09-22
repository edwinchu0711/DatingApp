import 'dart:async';

import 'app_session.dart';
import 'cache/app_cache.dart';

enum MemoryCacheKind { profile, relationship }

/// Identifies the login that started a request. Anonymous fixture/API reads
/// remain uncached; only the authenticated owner may populate shared caches.
class MemoryCacheScope {
  final String ownerId;
  final String? sessionOwner;
  final int epoch;
  final int generation;

  MemoryCacheScope.capture(this.ownerId)
    : sessionOwner = AppSession.instance.userId,
      epoch = AppSession.instance.epoch,
      generation = AppCache.instance.generation(ownerId);

  bool get cacheable => sessionOwner == ownerId;
  bool get current =>
      AppSession.instance.epoch == epoch &&
      AppSession.instance.userId == sessionOwner &&
      (sessionOwner == null || cacheable) &&
      (!cacheable || AppCache.instance.isCurrent(ownerId, generation));

  (String, int, int) get key => (ownerId, epoch, generation);
}

class MemoryCacheChange {
  final MemoryCacheScope scope;
  final MemoryCacheKind kind;
  final String id;
  final Map<String, dynamic>? value;

  const MemoryCacheChange({
    required this.scope,
    required this.kind,
    required this.id,
    this.value,
  });

  bool get removed => value == null;
}

/// Successful writes publish synchronously so an older read cannot race ahead
/// of cache invalidation when an API future completes (including voice writes).
abstract final class MemoryCacheEvents {
  static final _changes = StreamController<MemoryCacheChange>.broadcast(
    sync: true,
  );
  static Stream<MemoryCacheChange> get changes => _changes.stream;

  static void publish(MemoryCacheChange change) {
    if (!change.scope.cacheable || !change.scope.current) return;
    _changes.add(change);
  }
}
