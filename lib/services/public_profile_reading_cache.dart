import 'dart:async';

import '../models/post_model.dart';
import 'app_session.dart';
import 'cache/app_cache.dart';
import 'post_cache_repository.dart';

class PublicProfileReadingSnapshot {
  const PublicProfileReadingSnapshot({
    required this.posts,
    required this.hasMore,
    required this.scrollOffset,
  });

  final List<PostModel> posts;
  final bool hasMore;
  final double scrollOffset;
}

/// A bounded reading history for the current login, separate from the shared
/// authoritative post cache. It never survives an account/session boundary.
class PublicProfileReadingCache {
  PublicProfileReadingCache({
    PostCacheRepository? posts,
    this.maxProfiles = 6,
  }) {
    _subscription = (posts ?? PostCacheRepository.instance).updates.listen(
      _postChanged,
    );
    AppSession.instance.addListener(_syncIdentity);
  }

  static final instance = PublicProfileReadingCache();
  static const maxPosts = 60;
  final int maxProfiles;
  final _snapshots = <String, PublicProfileReadingSnapshot>{};
  final Map<String, int> _revisions = {};
  late final StreamSubscription<PostUpdate> _subscription;
  (AppCache, String?, int, int)? _identity;

  void _syncIdentity() {
    final session = AppSession.instance;
    final cache = AppCache.instance;
    final next = (
      cache,
      session.userId,
      session.epoch,
      cache.generation(session.userId ?? ''),
    );
    if (_identity == next) return;
    _identity = next;
    _snapshots.clear();
    _revisions.clear();
  }

  bool _current(String owner, int epoch, int generation) {
    _syncIdentity();
    return AppSession.instance.userId == owner &&
        AppSession.instance.epoch == epoch &&
        AppCache.instance.isCurrent(owner, generation);
  }

  int revision(String subject) {
    _syncIdentity();
    return _revisions[subject] ?? 0;
  }

  PublicProfileReadingSnapshot? read({
    required String owner,
    required int epoch,
    required int generation,
    required String subject,
  }) {
    if (!_current(owner, epoch, generation)) return null;
    final snapshot = _snapshots.remove(subject);
    if (snapshot != null) _snapshots[subject] = snapshot;
    return snapshot;
  }

  void save({
    required String owner,
    required int epoch,
    required int generation,
    required String subject,
    required int revision,
    required PublicProfileReadingSnapshot snapshot,
  }) {
    if (!_current(owner, epoch, generation) ||
        revision != (_revisions[subject] ?? 0)) {
      return;
    }
    _snapshots.remove(subject);
    _snapshots[subject] = PublicProfileReadingSnapshot(
      posts: List.unmodifiable(snapshot.posts.take(maxPosts)),
      hasMore: snapshot.hasMore || snapshot.posts.length > maxPosts,
      scrollOffset: snapshot.scrollOffset.isFinite
          ? snapshot.scrollOffset.clamp(0.0, double.infinity)
          : 0,
    );
    while (_snapshots.length > maxProfiles) {
      _snapshots.remove(_snapshots.keys.first);
    }
  }

  void _postChanged(PostUpdate update) {
    _syncIdentity();
    if (update.ownerId != AppSession.instance.userId ||
        update.kind == PostUpdateKind.refreshed) {
      return;
    }
    _revisions[update.subjectId] = (_revisions[update.subjectId] ?? 0) + 1;
    _snapshots.remove(update.subjectId);
  }

  void dispose() {
    AppSession.instance.removeListener(_syncIdentity);
    unawaited(_subscription.cancel());
    _snapshots.clear();
    _revisions.clear();
  }
}

/// A refreshed prefix may come from a different page that only requested 12
/// posts. Preserve the known tail only when the boundary still overlaps.
List<PostModel> mergePublicProfilePrefix(
  List<PostModel> previous,
  List<PostModel> incoming, {
  required bool hasMore,
}) {
  if (!hasMore || incoming.isEmpty || incoming.length >= previous.length) {
    return List.of(incoming);
  }
  final boundary = previous.indexWhere((post) => post.id == incoming.last.id);
  if (boundary < 0) return List.of(incoming);
  final merged = <String, PostModel>{
    for (final post in incoming) post.id: post,
  };
  for (final post in previous.skip(boundary + 1)) {
    merged.putIfAbsent(post.id, () => post);
  }
  return merged.values.toList();
}
