import 'package:flutter/foundation.dart';

/// Keeps the last successfully rendered main-tab state for the current login
/// session. Main tabs can be rebuilt (for example after returning from a
/// nested route) without replacing useful content with a full-page spinner.
///
/// The key includes both the account and the caller-supplied session epoch, so
/// snapshots can never cross a logout/login boundary. Authoritative
/// network reads still run in the background after a cache hit.
class MainTabSnapshotCache {
  MainTabSnapshotCache._();

  static final MainTabSnapshotCache instance = MainTabSnapshotCache._();

  final Map<String, Object> _snapshots = <String, Object>{};

  String _key(String userId, int sessionEpoch, String slot) =>
      '$userId::$sessionEpoch::$slot';

  T? read<T>({
    required String userId,
    required int sessionEpoch,
    required String slot,
  }) {
    final value = _snapshots[_key(userId, sessionEpoch, slot)];
    return value is T ? value : null;
  }

  void write<T extends Object>({
    required String userId,
    required int sessionEpoch,
    required String slot,
    required T value,
  }) {
    final prefix = '$userId::';
    final activePrefix = '$userId::$sessionEpoch::';
    _snapshots.removeWhere(
      (key, _) => key.startsWith(prefix) && !key.startsWith(activePrefix),
    );
    _snapshots[_key(userId, sessionEpoch, slot)] = value;
  }

  void clearUser(String userId) {
    final prefix = '$userId::';
    _snapshots.removeWhere((key, _) => key.startsWith(prefix));
  }

  @visibleForTesting
  void clear() => _snapshots.clear();
}
