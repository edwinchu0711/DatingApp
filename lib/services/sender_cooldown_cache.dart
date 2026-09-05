import 'cache/app_cache.dart';

class SenderCooldownCache {
  final AppCache cache;

  SenderCooldownCache({AppCache? cache}) : cache = cache ?? AppCache.instance;

  int peekRemaining(String userId, String conversationId, {DateTime? now}) {
    final saved = cache.peek(userId, 'sender-cooldown', conversationId);
    final until = DateTime.tryParse(saved?['until']?.toString() ?? '')?.toUtc();
    if (until == null) return 0;
    return _secondsRemaining(until, (now ?? DateTime.now()).toUtc());
  }

  Future<DateTime?> loadUntil(String userId, String conversationId) async {
    final saved = await cache.load(userId, 'sender-cooldown', conversationId);
    return DateTime.tryParse(saved?['until']?.toString() ?? '')?.toUtc();
  }

  Future<int> remaining(
    String userId,
    String conversationId, {
    DateTime? now,
  }) async {
    final until = await loadUntil(userId, conversationId);
    if (until == null) return 0;
    final value = _secondsRemaining(until, (now ?? DateTime.now()).toUtc());
    if (value == 0) {
      await clear(userId, conversationId);
    }
    return value;
  }

  Future<void> remember(
    String userId,
    String conversationId,
    int seconds, {
    DateTime? now,
  }) async {
    if (seconds <= 0) {
      await clear(userId, conversationId);
      return;
    }
    final base = (now ?? DateTime.now()).toUtc();
    await cache.save(userId, 'sender-cooldown', conversationId, {
      'until': base.add(Duration(seconds: seconds)).toIso8601String(),
      'saved_at': base.toIso8601String(),
    });
  }

  Future<int> mergeServerRemaining(
    String userId,
    String conversationId,
    int serverSeconds, {
    DateTime? now,
  }) async {
    final base = (now ?? DateTime.now()).toUtc();
    final localUntil = await loadUntil(userId, conversationId);
    final serverUntil = serverSeconds > 0
        ? base.add(Duration(seconds: serverSeconds))
        : null;
    DateTime? effectiveUntil = localUntil;
    if (serverUntil != null &&
        (effectiveUntil == null || serverUntil.isAfter(effectiveUntil))) {
      effectiveUntil = serverUntil;
    }
    if (effectiveUntil == null || !effectiveUntil.isAfter(base)) {
      await clear(userId, conversationId);
      return 0;
    }
    await cache.save(userId, 'sender-cooldown', conversationId, {
      'until': effectiveUntil.toIso8601String(),
      'saved_at': base.toIso8601String(),
    });
    return _secondsRemaining(effectiveUntil, base);
  }

  Future<void> clear(String userId, String conversationId) {
    return cache.remove(userId, 'sender-cooldown', conversationId);
  }

  static int _secondsRemaining(DateTime until, DateTime now) {
    final milliseconds = until.difference(now).inMilliseconds;
    return milliseconds <= 0 ? 0 : (milliseconds + 999) ~/ 1000;
  }
}
