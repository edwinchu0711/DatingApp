import 'app_session.dart';
import 'cache/app_cache.dart';

/// Display data only. Restoring this snapshot never authorizes a match action.
class MatchingHomeCache {
  final AppCache? _providedCache;
  MatchingHomeCache({AppCache? cache}) : _providedCache = cache;
  AppCache get _cache => _providedCache ?? AppCache.instance;

  Future<Map<String, dynamic>?> load(String owner) async {
    final cache = _cache;
    final epoch = AppSession.instance.epoch;
    final ticket = cache.generation(owner);
    if (AppSession.instance.userId != owner ||
        !cache.isCurrent(owner, ticket)) {
      return null;
    }
    final snapshot = await cache.load(owner, 'matching_home', 'display');
    if (AppSession.instance.userId != owner ||
        AppSession.instance.epoch != epoch ||
        !cache.isCurrent(owner, ticket)) {
      return null;
    }
    return snapshot?['schema'] == 1 ? snapshot : null;
  }

  Future<void> save(
    String owner,
    Map<String, dynamic> snapshot, {
    required int sessionEpoch,
    required int ticket,
  }) {
    final cache = _cache;
    if (AppSession.instance.userId != owner ||
        AppSession.instance.epoch != sessionEpoch ||
        !cache.isCurrent(owner, ticket)) {
      return Future.value();
    }
    return cache.save(owner, 'matching_home', 'display', {
      ...snapshot,
      'schema': 1,
      'saved_at': DateTime.now().toIso8601String(),
    }, ticket: ticket);
  }
}
