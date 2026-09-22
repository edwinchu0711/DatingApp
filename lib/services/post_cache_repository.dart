import 'dart:async';

import 'package:appwrite/appwrite.dart';

import '../models/post_model.dart';
import 'app_session.dart';
import 'cache/app_cache.dart';

enum PostUpdateKind { refreshed, created, updated, deleted }

class PostSnapshot {
  const PostSnapshot({
    required this.items,
    required this.hasMore,
    required this.fetchedAt,
  });

  final List<PostModel> items;
  final bool hasMore;
  final DateTime fetchedAt;

  PostsPage get page => PostsPage(items: items, hasMore: hasMore);
}

class PostUpdate {
  const PostUpdate({
    required this.ownerId,
    required this.subjectId,
    required this.kind,
    this.post,
    this.snapshot,
  });

  final String ownerId;
  final String subjectId;
  final PostUpdateKind kind;
  final PostModel? post;
  final PostSnapshot? snapshot;
}

/// Account-scoped first-page post cache with stale-while-revalidate reads.
///
/// The cache intentionally stores only the first page. New local writes are
/// applied immediately, while the next background refresh reconciles offset
/// pagination with the server's authoritative ordering.
class PostCacheRepository {
  static final PostCacheRepository instance = PostCacheRepository();

  static const ttl = Duration(minutes: 5);
  static const _retryDelays = <Duration>[
    Duration(milliseconds: 400),
    Duration(seconds: 1),
  ];

  final Map<(String, int, int, String), PostSnapshot> _memory = {};
  final Map<(String, int, int, String, int, int, int), Future<PostsPage>>
  _pending = {};
  final Map<(String, int, int, String), int> _mutationRevisions = {};
  final Set<(String, int, int, String)> _needsReconciliation = {};
  final StreamController<PostUpdate> _updates =
      StreamController<PostUpdate>.broadcast();

  Stream<PostUpdate> get updates => _updates.stream;

  bool hasSnapshot(String subjectId, {String? ownerId}) {
    final owner = _ownerFor(subjectId, ownerId);
    return _memory.containsKey(_key(owner, subjectId));
  }

  String _ownerFor(String subjectId, String? ownerId) =>
      ownerId ?? AppSession.instance.userId ?? subjectId;

  (String, int, int, String) _key(String ownerId, String subjectId) => (
    ownerId,
    AppSession.instance.epoch,
    AppCache.instance.generation(ownerId),
    subjectId,
  );

  bool _current(String ownerId, int epoch, int generation) =>
      AppSession.instance.epoch == epoch &&
      AppSession.instance.userId == ownerId &&
      AppCache.instance.isCurrent(ownerId, generation);

  Future<PostSnapshot?> readCached(String subjectId, {String? ownerId}) async {
    final owner = _ownerFor(subjectId, ownerId);
    final key = _key(owner, subjectId);
    final inMemory = _memory[key];
    if (inMemory != null) return inMemory;

    final saved = await AppCache.instance.load(owner, 'posts', subjectId);
    if (saved == null) return null;
    final snapshot = _snapshotFromJson(saved);
    if (snapshot != null) _memory[key] = snapshot;
    return snapshot;
  }

  Future<PostsPage> load({
    required String subjectId,
    String? ownerId,
    required Future<PostsPage> Function() fetch,
    bool forceRefresh = false,
    int limit = 12,
    int offset = 0,
  }) async {
    final owner = _ownerFor(subjectId, ownerId);
    final cached = offset == 0
        ? await readCached(subjectId, ownerId: owner)
        : null;

    final key = _key(owner, subjectId);
    final needsReconciliation = _needsReconciliation.contains(key);
    if (cached != null && AppSession.instance.readOnly) {
      return cached.page;
    }
    if (cached != null && !forceRefresh) {
      final age = DateTime.now().difference(cached.fetchedAt);
      if (age <= ttl && !needsReconciliation) return cached.page;
      unawaited(
        _refreshAndClearReconciliation(
          owner,
          subjectId,
          fetch,
          limit: limit,
          offset: 0,
        ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return cached.page;
    }

    if (AppSession.instance.readOnly && cached == null) {
      throw StateError('此個人貼文尚未快取');
    }
    return _refreshAndClearReconciliation(
      owner,
      subjectId,
      fetch,
      limit: limit,
      offset: offset,
    );
  }

  /// Reconciles the first page after a local create changed offset ordering.
  /// A failed reconciliation leaves the marker in place so a later page load
  /// can retry it without losing the optimistic local snapshot.
  Future<void> reconcile({
    required String ownerId,
    required String subjectId,
    required Future<PostsPage> Function() fetch,
    int limit = 12,
  }) async {
    final key = _key(ownerId, subjectId);
    _needsReconciliation.add(key);
    try {
      await _refreshAndClearReconciliation(
        ownerId,
        subjectId,
        fetch,
        limit: limit,
        offset: 0,
      );
    } catch (_) {
      // Keep the marker for a later stale-while-revalidate attempt.
    }
  }

  Future<PostsPage> _refreshAndClearReconciliation(
    String ownerId,
    String subjectId,
    Future<PostsPage> Function() fetch, {
    required int limit,
    required int offset,
  }) async {
    final page = await _refresh(
      ownerId,
      subjectId,
      fetch,
      limit: limit,
      offset: offset,
    );
    if (offset == 0) _needsReconciliation.remove(_key(ownerId, subjectId));
    return page;
  }

  Future<PostsPage> _refresh(
    String ownerId,
    String subjectId,
    Future<PostsPage> Function() fetch, {
    required int limit,
    required int offset,
  }) {
    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(ownerId);
    final key = _key(ownerId, subjectId);
    final revision = _mutationRevisions[key] ?? 0;
    final requestKey = (
      ownerId,
      epoch,
      generation,
      subjectId,
      limit,
      offset,
      revision,
    );
    final existing = _pending[requestKey];
    if (existing != null) return existing;

    final operation = () async {
      PostsPage? page;
      Object? lastError;
      StackTrace? lastStack;
      for (var attempt = 0; attempt <= _retryDelays.length; attempt++) {
        if (!_current(ownerId, epoch, generation)) {
          throw StateError('Account changed');
        }
        try {
          page = await fetch();
          break;
        } catch (error, stack) {
          lastError = error;
          lastStack = stack;
          if (attempt == _retryDelays.length || !_isRetryable(error)) {
            Error.throwWithStackTrace(error, stack);
          }
          await Future<void>.delayed(_retryDelays[attempt]);
        }
      }
      if (page == null) {
        Error.throwWithStackTrace(
          lastError ?? StateError('貼文載入失敗'),
          lastStack ?? StackTrace.current,
        );
      }
      if (!_current(ownerId, epoch, generation)) {
        throw StateError('Account changed');
      }
      if ((_mutationRevisions[key] ?? 0) != revision) {
        throw StateError('貼文已更新，請重新載入。');
      }
      _rememberPage(
        ownerId,
        subjectId,
        page,
        fetchedAt: DateTime.now(),
        offset: offset,
      );
      return page;
    }();
    _pending[requestKey] = operation;
    return operation.whenComplete(() {
      if (identical(_pending[requestKey], operation)) {
        _pending.remove(requestKey);
      }
    });
  }

  bool _isRetryable(Object error) {
    if (error is AppwriteException) {
      final code = error.code ?? 0;
      return code == 0 ||
          code == 408 ||
          code == 409 ||
          code == 425 ||
          code == 429 ||
          code >= 500;
    }
    final value = error.toString().toLowerCase();
    return value.contains('connection') ||
        value.contains('socket') ||
        value.contains('network') ||
        value.contains('timeout') ||
        value.contains('handshake') ||
        value.contains('502') ||
        value.contains('503') ||
        value.contains('504');
  }

  void _rememberPage(
    String ownerId,
    String subjectId,
    PostsPage page, {
    required DateTime fetchedAt,
    required int offset,
  }) {
    final key = _key(ownerId, subjectId);
    final previous = _memory[key];
    final items = offset == 0 || previous == null
        ? List<PostModel>.of(page.items)
        : _merge(previous.items, page.items);
    final snapshot = PostSnapshot(
      items: List<PostModel>.unmodifiable(items),
      hasMore: page.hasMore,
      fetchedAt: fetchedAt,
    );
    _memory[key] = snapshot;
    unawaited(_persist(ownerId, subjectId, snapshot));
    _updates.add(
      PostUpdate(
        ownerId: ownerId,
        subjectId: subjectId,
        kind: PostUpdateKind.refreshed,
        snapshot: snapshot,
      ),
    );
  }

  List<PostModel> _merge(List<PostModel> existing, List<PostModel> next) {
    final merged = <String, PostModel>{
      for (final item in existing) item.id: item,
    };
    for (final item in next) {
      merged[item.id] = item;
    }
    final values = merged.values.toList()
      ..sort((left, right) => right.createdAt.compareTo(left.createdAt));
    return values;
  }

  void applyCreated(String ownerId, PostModel post) {
    _apply(ownerId, post.userId, PostUpdateKind.created, post);
  }

  void applyUpdated(String ownerId, PostModel post) {
    _apply(ownerId, post.userId, PostUpdateKind.updated, post);
  }

  void applyDeleted(String ownerId, PostModel post) {
    final key = _key(ownerId, post.userId);
    _mutationRevisions[key] = (_mutationRevisions[key] ?? 0) + 1;
    final previous = _memory[key];
    if (previous == null) {
      _updates.add(
        PostUpdate(
          ownerId: ownerId,
          subjectId: post.userId,
          kind: PostUpdateKind.deleted,
          post: post,
        ),
      );
      return;
    }
    final snapshot = PostSnapshot(
      items: List<PostModel>.unmodifiable(
        previous.items.where((item) => item.id != post.id),
      ),
      hasMore: previous.hasMore,
      fetchedAt: DateTime.now(),
    );
    _memory[key] = snapshot;
    unawaited(_persist(ownerId, post.userId, snapshot));
    _updates.add(
      PostUpdate(
        ownerId: ownerId,
        subjectId: post.userId,
        kind: PostUpdateKind.deleted,
        post: post,
        snapshot: snapshot,
      ),
    );
  }

  void _apply(
    String ownerId,
    String subjectId,
    PostUpdateKind kind,
    PostModel post,
  ) {
    final key = _key(ownerId, subjectId);
    _mutationRevisions[key] = (_mutationRevisions[key] ?? 0) + 1;
    if (kind == PostUpdateKind.created) {
      _needsReconciliation.add(key);
    }
    final previous = _memory[key];
    final items = previous == null
        ? <PostModel>[post]
        : _merge(previous.items.where((item) => item.id != post.id).toList(), [
            post,
          ]);
    final snapshot = PostSnapshot(
      items: List<PostModel>.unmodifiable(items),
      hasMore: previous?.hasMore ?? true,
      fetchedAt: DateTime.now(),
    );
    _memory[key] = snapshot;
    unawaited(_persist(ownerId, subjectId, snapshot));
    _updates.add(
      PostUpdate(
        ownerId: ownerId,
        subjectId: subjectId,
        kind: kind,
        post: post,
        snapshot: snapshot,
      ),
    );
  }

  Future<void> _persist(
    String ownerId,
    String subjectId,
    PostSnapshot snapshot,
  ) async {
    if (AppSession.instance.userId != ownerId) return;
    final ticket = AppCache.instance.generation(ownerId);
    await AppCache.instance.save(ownerId, 'posts', subjectId, {
      'version': 1,
      'has_more': snapshot.hasMore,
      'fetched_at': snapshot.fetchedAt.toIso8601String(),
      'items': snapshot.items.map(_postJson).toList(),
    }, ticket: ticket);
  }

  Map<String, dynamic> _postJson(PostModel post) => {
    'id': post.id,
    'user_id': post.userId,
    'user_name': post.userName,
    'user_photo_id': post.userPhotoId,
    'caption': post.caption,
    'image_ids': post.imageIds,
    'created_at': post.createdAt.toUtc().toIso8601String(),
    'updated_at': post.updatedAt.toUtc().toIso8601String(),
  };

  PostSnapshot? _snapshotFromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final fetchedAt = DateTime.tryParse(json['fetched_at']?.toString() ?? '');
    if (rawItems is! List || fetchedAt == null) return null;
    final items = <PostModel>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final post = _postFromJson(Map<String, dynamic>.from(raw));
      if (post != null) items.add(post);
    }
    return PostSnapshot(
      items: List<PostModel>.unmodifiable(items),
      hasMore: json['has_more'] == true,
      fetchedAt: fetchedAt,
    );
  }

  PostModel? _postFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    final userId = json['user_id']?.toString() ?? '';
    final createdAt = DateTime.tryParse(json['created_at']?.toString() ?? '');
    if (id.isEmpty || userId.isEmpty || createdAt == null) return null;
    final rawImages = json['image_ids'];
    final imageIds = rawImages is List
        ? rawImages
              .map((item) => item.toString())
              .where((id) => id.isNotEmpty)
              .toList()
        : <String>[];
    final updatedAt =
        DateTime.tryParse(json['updated_at']?.toString() ?? '') ?? createdAt;
    return PostModel(
      id: id,
      userId: userId,
      userName: json['user_name']?.toString() ?? '',
      userPhotoId: _nullableString(json['user_photo_id']),
      caption: _nullableString(json['caption']),
      imageIds: imageIds,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  String? _nullableString(Object? value) {
    final text = value?.toString();
    return text == null || text.isEmpty ? null : text;
  }

  void clearUser(String ownerId) {
    _memory.removeWhere((key, _) => key.$1 == ownerId);
    _pending.removeWhere((key, _) => key.$1 == ownerId);
    _mutationRevisions.removeWhere((key, _) => key.$1 == ownerId);
    _needsReconciliation.removeWhere((key) => key.$1 == ownerId);
  }

  void clear() {
    _memory.clear();
    _pending.clear();
    _mutationRevisions.clear();
    _needsReconciliation.clear();
  }
}
