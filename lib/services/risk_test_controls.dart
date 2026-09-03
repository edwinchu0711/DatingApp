import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Frontend-only cooldown controls for the two seeded E2E accounts.
///
/// The two built-in IDs are non-production seed accounts. Additional IDs still
/// require the explicit build flag and allowlist. Skips are persisted locally
/// only until the backend cooldown's expected expiry; backend state is never
/// modified. A newer backend cooldown always supersedes an older local skip.
class RiskTestControls {
  static const bool enabled = bool.fromEnvironment(
    'RISK_TEST_MODE',
    defaultValue: false,
  );
  static const String _allowedUserIdsRaw = String.fromEnvironment(
    'RISK_TEST_USER_IDS',
    defaultValue: '',
  );

  static final Set<String> _allowedUserIds = _parseAllowedIds(
    _allowedUserIdsRaw,
  );
  static const Set<String> _builtInTestUserIds = <String>{
    'seed_user_01',
    'seed_user_04',
  };
  static final Map<String, int> _skippedUntilByKey = <String, int>{};

  static Set<String> _parseAllowedIds(String raw) {
    return raw
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet();
  }

  static String _key(String userId, String conversationId) =>
      'risk_cooldown_skip_v1:$userId:$conversationId';

  static bool canSkipFor(String userId) {
    final normalized = userId.trim();
    return _builtInTestUserIds.contains(normalized) ||
        (enabled && _allowedUserIds.contains(normalized));
  }

  static Future<bool> skipCooldown({
    required String userId,
    required String conversationId,
    required int remainingSeconds,
    DateTime? now,
  }) async {
    if (!canSkipFor(userId) ||
        conversationId.isEmpty ||
        remainingSeconds <= 0) {
      return false;
    }
    final key = _key(userId, conversationId);
    final current = now ?? DateTime.now();
    final skippedUntil = current
        .add(Duration(seconds: remainingSeconds))
        .millisecondsSinceEpoch;
    _skippedUntilByKey[key] = skippedUntil;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setInt(key, skippedUntil);
    } catch (error) {
      debugPrint('Failed to persist cooldown test override: $error');
    }
    return true;
  }

  static Future<bool> isCooldownSkipped({
    required String userId,
    required String conversationId,
    required int remainingSeconds,
    DateTime? now,
  }) async {
    if (!canSkipFor(userId)) return false;
    final key = _key(userId, conversationId);
    final currentMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    if (remainingSeconds <= 0) {
      await _removeOverride(key);
      return false;
    }

    var skippedUntil = _skippedUntilByKey[key];
    if (skippedUntil == null) {
      try {
        final preferences = await SharedPreferences.getInstance();
        skippedUntil = preferences.getInt(key);
        if (skippedUntil != null) {
          _skippedUntilByKey[key] = skippedUntil;
        }
      } catch (error) {
        debugPrint('Failed to read cooldown test override: $error');
      }
    }
    if (skippedUntil == null || skippedUntil <= currentMs) {
      await _removeOverride(key);
      return false;
    }

    final serverCooldownUntil = currentMs + (remainingSeconds * 1000);
    const toleranceMs = 5000;
    if (serverCooldownUntil > skippedUntil + toleranceMs) {
      // The backend issued a distinct, later cooldown after this override.
      await _removeOverride(key);
      return false;
    }
    return true;
  }

  static Future<void> _removeOverride(String key) async {
    _skippedUntilByKey.remove(key);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(key);
    } catch (error) {
      debugPrint('Failed to remove cooldown test override: $error');
    }
  }

  @visibleForTesting
  static Set<String> parseAllowedIdsForTesting(String raw) =>
      _parseAllowedIds(raw);

  @visibleForTesting
  static void clearSessionOverridesForTesting() => _skippedUntilByKey.clear();
}
