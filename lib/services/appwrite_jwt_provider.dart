import 'dart:async';
import 'dart:convert';

import 'package:appwrite/appwrite.dart';

import 'app_session.dart';
import 'appwrite_config.dart';

class AppwriteJwtSession {
  const AppwriteJwtSession({
    required this.userId,
    required this.epoch,
    required this.online,
  });

  final String? userId;
  final int epoch;
  final bool online;
}

/// Shares one short-lived Appwrite JWT across authenticated backend features.
///
/// Appwrite JWTs expire after 15 minutes. Keeping the token only in memory and
/// refreshing shortly before its `exp` avoids repeatedly hitting the Create
/// JWT endpoint while still invalidating immediately when the app session
/// changes.
class AppwriteJwtProvider {
  AppwriteJwtProvider({
    Future<String> Function()? loader,
    AppwriteJwtSession Function()? sessionProvider,
    DateTime Function()? now,
    this.refreshSkew = const Duration(minutes: 1),
  }) : _loader = loader ?? _createAppwriteJwt,
       _sessionProvider = sessionProvider ?? _currentSession,
       _now = now ?? DateTime.now;

  static final AppwriteJwtProvider _shared = AppwriteJwtProvider();
  static AppwriteJwtProvider? instanceForTesting;
  static AppwriteJwtProvider get instance => instanceForTesting ?? _shared;

  final Future<String> Function() _loader;
  final AppwriteJwtSession Function() _sessionProvider;
  final DateTime Function() _now;
  final Duration refreshSkew;

  String? _token;
  String? _ownerId;
  int? _sessionEpoch;
  DateTime? _expiresAt;
  Future<String>? _pending;

  static AppwriteJwtSession _currentSession() {
    final session = AppSession.instance;
    return AppwriteJwtSession(
      userId: session.userId,
      epoch: session.epoch,
      online: session.mode == SessionMode.online,
    );
  }

  static Future<String> _createAppwriteJwt() async {
    final result = await Account(AppwriteConfig.getClient()).createJWT();
    return result.jwt;
  }

  Future<String> getJwt() {
    final session = _sessionProvider();
    final ownerId = session.userId?.trim() ?? '';
    if (!session.online || ownerId.isEmpty) {
      _clear();
      return Future<String>.error(
        StateError('appwrite_authenticated_session_required'),
      );
    }
    if (_ownerId != ownerId || _sessionEpoch != session.epoch) {
      _clear();
      _ownerId = ownerId;
      _sessionEpoch = session.epoch;
    }

    final token = _token;
    final expiresAt = _expiresAt;
    final refreshAt = _now().toUtc().add(refreshSkew);
    if (token != null &&
        token.isNotEmpty &&
        expiresAt != null &&
        expiresAt.isAfter(refreshAt)) {
      return Future<String>.value(token);
    }
    final pending = _pending;
    if (pending != null) return pending;

    late final Future<String> operation;
    operation = _load(session, ownerId).whenComplete(() {
      if (identical(_pending, operation)) _pending = null;
    });
    _pending = operation;
    return operation;
  }

  Future<String> _load(AppwriteJwtSession session, String ownerId) async {
    final token = (await _loader()).trim();
    if (token.isEmpty) throw StateError('appwrite_jwt_empty');

    final current = _sessionProvider();
    if (!current.online ||
        current.userId?.trim() != ownerId ||
        current.epoch != session.epoch) {
      throw StateError('appwrite_session_changed');
    }

    final now = _now().toUtc();
    final expiresAt =
        _expiration(token) ?? now.add(const Duration(minutes: 10));
    if (!expiresAt.isAfter(now.add(refreshSkew))) {
      throw StateError('appwrite_jwt_expired');
    }
    _token = token;
    _expiresAt = expiresAt;
    return token;
  }

  static DateTime? _expiration(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final raw = payload is Map ? payload['exp'] : null;
      final seconds = raw is num ? raw.toInt() : int.tryParse('$raw');
      if (seconds == null || seconds <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(
        seconds * Duration.millisecondsPerSecond,
        isUtc: true,
      );
    } catch (_) {
      return null;
    }
  }

  void _clear() {
    _token = null;
    _ownerId = null;
    _sessionEpoch = null;
    _expiresAt = null;
    _pending = null;
  }
}
