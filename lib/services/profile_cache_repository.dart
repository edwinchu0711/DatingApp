import 'dart:async';
import 'dart:collection';

import 'package:appwrite/models.dart' as models;

import 'app_session.dart';
import 'cache/app_cache.dart';
import 'image_cache_repository.dart';

class ProfileUpdate {
  final String owner;
  final int epoch;
  final String userId;
  final models.Document document;

  const ProfileUpdate(this.owner, this.epoch, this.userId, this.document);
}

class _QueuedProfileFetch {
  final ready = Completer<void>();
  bool granted = false;
  bool cancelled = false;
}

/// Account-scoped, stale-while-revalidate profiles. A disk hit can render
/// immediately; a single bounded network read refreshes all interested pages.
class ProfileCacheRepository {
  static const ttl = Duration(minutes: 5);
  final DateTime Function() now;
  final Map<(String, String), models.Document> _memory = {};
  final Map<(String, String), DateTime> _fetched = {};
  final Map<(String, String, int, int), Future<models.Document>> _pending = {};
  final Map<(String, String), int> _keyRevisions = {};
  (String, int, int)? _sessionToken;
  final Queue<_QueuedProfileFetch> _fetchWaiters = Queue();
  int _activeFetches = 0;
  final StreamController<ProfileUpdate> _updates =
      StreamController<ProfileUpdate>.broadcast();
  int _revision = 0;

  ProfileCacheRepository({DateTime Function()? now})
    : now = now ?? DateTime.now;

  Stream<ProfileUpdate> get updates => _updates.stream;

  Future<void> _acquireFetch() async {
    if (_activeFetches < 4) {
      _activeFetches++;
      return;
    }
    final waiter = _QueuedProfileFetch();
    _fetchWaiters.add(waiter);
    try {
      await waiter.ready.future.timeout(const Duration(seconds: 10));
    } on TimeoutException {
      waiter.cancelled = true;
      _fetchWaiters.remove(waiter);
      // If a permit was transferred at the timeout boundary, return it once.
      // A cancelled waiter must never occupy a slot or start a late request.
      if (waiter.granted) _releaseFetch();
      rethrow;
    }
  }

  void _releaseFetch() {
    while (_fetchWaiters.isNotEmpty) {
      final waiter = _fetchWaiters.removeFirst();
      if (waiter.cancelled) continue;
      waiter.granted = true;
      waiter.ready.complete();
      return;
    }
    _activeFetches--;
  }

  void clear() {
    _revision++;
    while (_fetchWaiters.isNotEmpty) {
      final waiter = _fetchWaiters.removeFirst();
      waiter.cancelled = true;
      waiter.ready.completeError(StateError('Account changed'));
    }
    _memory.clear();
    _fetched.clear();
    _pending.clear();
    _keyRevisions.clear();
  }

  void _bindSession(String owner) {
    final token = (
      owner,
      AppSession.instance.epoch,
      AppCache.instance.generation(owner),
    );
    if (token == _sessionToken) return;
    clear();
    _sessionToken = token;
  }

  void remember(String userId, models.Document document) {
    final owner = AppSession.instance.userId ?? userId;
    _bindSession(owner);
    final key = (owner, userId);
    // A completed local edit takes precedence over any older background read.
    _keyRevisions[key] = (_keyRevisions[key] ?? 0) + 1;
    final previousPhotoId = _photoId(_memory[key]);
    final nextPhotoId = _photoId(document);
    _memory[key] = document;
    _fetched[key] = now();
    if (previousPhotoId != null && previousPhotoId != nextPhotoId) {
      ImageCacheRepository.instance.evictMemory(
        ImageCacheRepository.instance.resource(previousPhotoId),
      );
    }
    _updates.add(
      ProfileUpdate(owner, AppSession.instance.epoch, userId, document),
    );
  }

  String? _photoId(models.Document? document) {
    final value = document?.data['photo_id']?.toString().trim() ?? '';
    return value.isEmpty ? null : value;
  }

  Future<models.Document> load(
    String userId, {
    required Future<models.Document> Function() fetch,
    bool forceRefresh = false,
  }) async {
    final session = AppSession.instance;
    final owner = session.userId ?? userId;
    _bindSession(owner);
    final epoch = session.epoch;
    final revision = _revision;
    final cache = AppCache.instance;
    final ticket = cache.generation(owner);
    final key = (owner, userId);
    final keyRevision = _keyRevisions[key] ?? 0;
    bool current() =>
        session.epoch == epoch &&
        (session.userId ?? userId) == owner &&
        _revision == revision &&
        (_keyRevisions[key] ?? 0) == keyRevision &&
        cache.isCurrent(owner, ticket);

    var saved = _memory[key];
    if (saved == null) {
      final disk = await cache.load(owner, 'profile', userId);
      if (!current()) throw StateError('Account changed');
      if (disk != null) {
        try {
          // Document.toMap nests fields under `data`; fromMap expects the
          // flat API response. Also accept snapshots from previous versions.
          final flattened = <String, dynamic>{...disk};
          final fields = flattened.remove('data');
          if (fields is Map) {
            flattened.addAll(Map<String, dynamic>.from(fields));
          }
          saved = models.Document.fromMap(flattened);
          _memory[key] = saved;
          final metadata = await cache.load(owner, 'profile-meta', userId);
          if (!current()) throw StateError('Account changed');
          _fetched[key] =
              DateTime.tryParse('${metadata?['fetched_at'] ?? ''}') ??
              DateTime(1970);
        } catch (_) {
          saved = null;
        }
      }
    }
    if (!current()) throw StateError('Account changed');
    if (session.readOnly) {
      if (saved != null) return saved;
      throw StateError('此個人資料尚未快取');
    }
    final fresh =
        saved != null &&
        now().difference(_fetched[key] ?? DateTime(1970)) < ttl;
    if (!forceRefresh && fresh) return saved;

    final requestKey = (owner, userId, epoch, keyRevision);
    final request = _pending[requestKey] ??= () async {
      await _acquireFetch();
      late Future<models.Document> rawRequest;
      try {
        if (!current()) throw StateError('Account changed');
        rawRequest = fetch();
      } catch (_) {
        // No request was started, so this permit has no remaining owner.
        _releaseFetch();
        rethrow;
      }
      // Future.timeout only stops the caller waiting; it does not cancel the
      // Appwrite request. Keep its slot until that raw request actually ends.
      // Once this wait expires, late responses never reach cache publication.
      final document = await rawRequest
          .whenComplete(_releaseFetch)
          .timeout(const Duration(seconds: 10));
      if (!current()) throw StateError('Account changed');
      final snapshot = <String, dynamic>{...document.toMap()}..remove('data');
      snapshot.addAll(document.data);
      await cache.save(owner, 'profile', userId, snapshot, ticket: ticket);
      if (!current()) throw StateError('Account changed');
      final fetched = now();
      await cache.save(owner, 'profile-meta', userId, {
        'fetched_at': fetched.toIso8601String(),
      }, ticket: ticket);
      if (!current()) throw StateError('Account changed');
      _memory[key] = document;
      _fetched[key] = fetched;
      _updates.add(ProfileUpdate(owner, epoch, userId, document));
      return document;
    }();
    // Register error handling even when returning a stale snapshot immediately.
    final result = request.whenComplete(() {
      if (identical(_pending[requestKey], request)) _pending.remove(requestKey);
    });
    if (saved != null && !forceRefresh) {
      unawaited(
        result.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return saved;
    }
    return result;
  }
}
