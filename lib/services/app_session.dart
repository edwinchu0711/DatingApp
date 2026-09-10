import 'package:appwrite/models.dart' as models;
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'cache/app_cache.dart';
import 'cache/cache_store.dart';

enum SessionMode { checking, online, offline, signedOut }

class AppSession extends ChangeNotifier {
  static final instance = AppSession();
  SessionMode mode = SessionMode.signedOut;
  Map<String, dynamic>? user;
  bool profileReady = false;
  bool explicitlySignedOut = false;
  int epoch = 0;
  String? get userId => user?['\$id']?.toString();
  bool get readOnly => userId != null && mode != SessionMode.online;
  bool get offline => mode == SessionMode.offline;
  final ValueNotifier<int> calendarRevision = ValueNotifier(0);
  Future<void>? _restoring;
  AppSession() {
    cacheInvalidations.listen((id) {
      AppCache.instance.revokeMemory(id);
      if (userId == id) {
        epoch++;
        user = null;
        profileReady = false;
        mode = SessionMode.signedOut;
        notifyListeners();
      }
    });
  }
  Future<void> restore() => _restoring ??= () async {
    final saved = await AppCache.instance.readJson('session:v1');
    if (saved?['user'] is Map) {
      try {
        user = models.User.fromMap(
          Map<String, dynamic>.from(saved!['user']),
        ).toMap();
      } catch (_) {
        return;
      }
      profileReady = saved['profile_ready'] == true;
      mode = SessionMode.checking;
      AppCache.instance.allow(userId!);
      await AppCache.instance.load(userId!, 'image-index', 'all');
      notifyListeners();
    }
  }();
  Future<void> verified(Map<String, dynamic> value, {bool? hasProfile}) async {
    explicitlySignedOut = false;
    user = value;
    profileReady = hasProfile ?? profileReady;
    mode = SessionMode.online;
    AppCache.instance.allow(userId!);
    final ticket = epoch;
    final encoded = Uint8List.fromList(
      utf8.encode(jsonEncode({'user': user, 'profile_ready': profileReady})),
    );
    notifyListeners();
    await AppCache.instance.serial(() async {
      if (ticket == epoch && user != null) {
        await AppCache.instance.store.write('session:v1', encoded);
      }
    });
  }

  void connectionFailed(Object error) {
    if (userId == null) return;
    if (mode != SessionMode.offline) {
      mode = SessionMode.offline;
      notifyListeners();
    }
  }

  void requireWrite() {
    if (readOnly) throw StateError('目前為離線唯讀，請恢復連線後再試。');
  }

  Future<void> signOut() async {
    final id = userId;
    epoch++;
    explicitlySignedOut = true;
    user = null;
    profileReady = false;
    mode = SessionMode.signedOut;
    notifyListeners();
    if (id != null) broadcastCacheClear(id);
    final clearing = id == null
        ? Future<void>.value()
        : AppCache.instance.clearUser(id);
    // Queue before awaiting cleanup: a later login must be written after this
    // removal, never erased by delayed logout work.
    final removal = AppCache.instance.serial(
      () => AppCache.instance.store.remove('session:v1'),
    );
    await Future.wait([clearing, removal]);
  }
}

/// Tracks transport failures, never interprets an HTTP business error as offline.
class SessionHttpClient extends http.BaseClient {
  final http.Client _inner;
  bool _closed = false;
  SessionHttpClient([http.Client? inner]) : _inner = inner ?? http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final epoch = AppSession.instance.epoch;
    if (request.method != 'GET' && request.method != 'HEAD') {
      AppSession.instance.requireWrite();
    }
    try {
      return await _inner.send(request);
    } on http.ClientException catch (e) {
      if (!_closed && epoch == AppSession.instance.epoch) {
        AppSession.instance.connectionFailed(e);
      }
      rethrow;
    } on TimeoutException catch (e) {
      if (!_closed && epoch == AppSession.instance.epoch) {
        AppSession.instance.connectionFailed(e);
      }
      rethrow;
    }
  }

  @override
  void close() {
    _closed = true;
    _inner.close();
  }
}
