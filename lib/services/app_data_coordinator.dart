import 'dart:async';

import 'package:appwrite/models.dart' as models;

import '../models/post_model.dart';
import 'app_session.dart';
import 'appwrite_config.dart';
import 'auth_service.dart';
import 'calendar_repository.dart';
import 'cache/app_cache.dart';
import 'contact_cache_repository.dart';
import 'image_cache_repository.dart';
import 'matchmaking_api_service.dart';
import 'post_cache_repository.dart';
import 'post_service.dart';
import 'ayue_v3_api_service.dart';
import 'notification_api_service.dart';
import 'push_notification_service.dart';

enum AppDataKind { profile, contacts, settings, posts, calendar, aiRooms }

class AppDataUpdate {
  const AppDataUpdate({
    required this.kind,
    required this.ownerId,
    required this.sessionEpoch,
    this.subjectId,
  });

  final AppDataKind kind;
  final String ownerId;
  final int sessionEpoch;
  final String? subjectId;
}

class SettingsSnapshot {
  const SettingsSnapshot({
    required this.analysis,
    required this.notificationPreferences,
    required this.pushHealth,
    required this.fetchedAt,
  });

  final MatchingAnalysis analysis;
  final NotificationPreferences notificationPreferences;
  final PushHealth pushHealth;
  final DateTime fetchedAt;

  SettingsSnapshot copyWith({
    MatchingAnalysis? analysis,
    NotificationPreferences? notificationPreferences,
    PushHealth? pushHealth,
    DateTime? fetchedAt,
  }) => SettingsSnapshot(
    analysis: analysis ?? this.analysis,
    notificationPreferences:
        notificationPreferences ?? this.notificationPreferences,
    pushHealth: pushHealth ?? this.pushHealth,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );
}

class WarmupReport {
  WarmupReport({required this.ownerId, required this.sessionEpoch});

  final String ownerId;
  final int sessionEpoch;
  final Set<String> completed = <String>{};
  final Map<String, Object> failures = <String, Object>{};
}

class _Timed<T> {
  const _Timed(this.value, this.fetchedAt);

  final T value;
  final DateTime fetchedAt;
}

/// The account-scoped read coordinator used by the main tabs and startup
/// warmup. It deliberately sits above the existing API services so pages can
/// keep their dependency-injected test doubles while production calls share
/// one cache and one in-flight operation per feature.
class AppDataCoordinator {
  static final AppDataCoordinator instance = AppDataCoordinator();

  AppDataCoordinator({
    AuthService? authService,
    MatchmakingApiService? matchmakingService,
    AyueV3ApiService? ayueService,
    PushNotificationService? pushService,
    ContactCacheRepository? contacts,
    PostService? posts,
    CalendarRepository? calendar,
  }) : _providedAuthService = authService,
       _providedMatchmakingService = matchmakingService,
       _providedAyueService = ayueService,
       _providedPushService = pushService,
       _contacts = contacts ?? ContactCacheRepository.instance,
       _providedPostService = posts,
       _calendar = calendar ?? CalendarRepository.instance {
    _observedUserId = AppSession.instance.userId;
    _observedSessionEpoch = AppSession.instance.epoch;
    AppSession.instance.addListener(_handleSessionChanged);
    _profileSubscription = AuthService.profileUpdates.listen((update) {
      _updates.add(
        AppDataUpdate(
          kind: AppDataKind.profile,
          ownerId: update.owner,
          sessionEpoch: update.epoch,
          subjectId: update.userId,
        ),
      );
    });
    _contactSubscription = _contacts.updates.listen((update) {
      _updates.add(
        AppDataUpdate(
          kind: AppDataKind.contacts,
          ownerId: update.ownerId,
          sessionEpoch: AppSession.instance.epoch,
        ),
      );
    });
    _postSubscription = PostCacheRepository.instance.updates.listen((update) {
      _updates.add(
        AppDataUpdate(
          kind: AppDataKind.posts,
          ownerId: update.ownerId,
          sessionEpoch: AppSession.instance.epoch,
          subjectId: update.subjectId,
        ),
      );
    });
    _calendarSubscription = _calendar.updates.listen((update) {
      _updates.add(
        AppDataUpdate(
          kind: AppDataKind.calendar,
          ownerId: update.ownerId,
          sessionEpoch: AppSession.instance.epoch,
        ),
      );
    });
  }

  static const ttl = Duration(minutes: 5);
  static const resumeCooldown = Duration(minutes: 1);

  final AuthService? _providedAuthService;
  final MatchmakingApiService? _providedMatchmakingService;
  final AyueV3ApiService? _providedAyueService;
  final PushNotificationService? _providedPushService;
  final ContactCacheRepository _contacts;
  final PostService? _providedPostService;
  final CalendarRepository _calendar;

  AuthService? _createdAuthService;
  MatchmakingApiService? _createdMatchmakingService;
  AyueV3ApiService? _createdAyueService;
  PostService? _createdPostService;

  AuthService get _authService =>
      _providedAuthService ?? (_createdAuthService ??= AuthService());
  MatchmakingApiService get _matchmakingService =>
      _providedMatchmakingService ??
      (_createdMatchmakingService ??= MatchmakingApiService());
  AyueV3ApiService get _ayueService =>
      _providedAyueService ?? (_createdAyueService ??= AyueV3ApiService());
  PushNotificationService get _pushService =>
      _providedPushService ?? PushNotificationService.instance;
  PostService get _postService =>
      _providedPostService ?? (_createdPostService ??= PostService());

  final Map<(String, int, int), _Timed<MatchingAnalysis>> _analysis = {};
  final Map<(String, int, int), Future<MatchingAnalysis>> _analysisPending = {};
  final Map<(String, int, int), _Timed<List<MatchInvitation>>> _notifications =
      {};
  final Map<(String, int, int), Future<List<MatchInvitation>>>
  _notificationsPending = {};
  final Map<(String, int, int), _Timed<List<Map<String, dynamic>>>> _aiRooms =
      {};
  final Map<(String, int, int), Future<List<Map<String, dynamic>>>>
  _aiRoomsPending = {};
  final Map<(String, int, int), _Timed<SettingsSnapshot>> _settings = {};
  final Map<(String, int, int), Future<SettingsSnapshot>> _settingsPending = {};
  final Map<(String, int, int), Future<WarmupReport>> _warmups = {};
  final Map<(String, int, int), DateTime> _lastWarmupAt = {};
  String? _observedUserId;
  late int _observedSessionEpoch;
  final StreamController<AppDataUpdate> _updates =
      StreamController<AppDataUpdate>.broadcast();

  late final StreamSubscription<dynamic> _profileSubscription;
  late final StreamSubscription<dynamic> _contactSubscription;
  late final StreamSubscription<dynamic> _postSubscription;
  late final StreamSubscription<dynamic> _calendarSubscription;

  Stream<AppDataUpdate> get updates => _updates.stream;

  void _handleSessionChanged() {
    final nextUserId = AppSession.instance.userId;
    final previousUserId = _observedUserId;
    final nextEpoch = AppSession.instance.epoch;
    if (nextUserId == previousUserId && nextEpoch == _observedSessionEpoch) {
      return;
    }
    _observedUserId = nextUserId;
    _observedSessionEpoch = nextEpoch;
    if (previousUserId != null) clearUser(previousUserId);
  }

  Future<MatchingAnalysis> loadAnalysis(
    String userId, {
    required Future<MatchingAnalysis> Function() fetch,
    bool forceRefresh = false,
  }) async {
    final key = _key(userId);
    final cached = _analysis[key];
    if (cached != null && AppSession.instance.readOnly) return cached.value;
    if (cached != null && !forceRefresh) {
      if (DateTime.now().difference(cached.fetchedAt) <= ttl) {
        return cached.value;
      }
      unawaited(
        _refreshAnalysis(
          userId,
          fetch,
        ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return cached.value;
    }
    if (AppSession.instance.readOnly && cached == null) {
      throw StateError('配對分析尚未快取');
    }
    return _refreshAnalysis(userId, fetch);
  }

  void rememberAnalysis(String userId, MatchingAnalysis analysis) {
    if (!_belongsToCurrentSession(userId)) return;
    final key = _key(userId);
    _analysis[key] = _Timed(analysis, DateTime.now());
    final settings = _settings[key];
    if (settings != null) {
      _settings[key] = _Timed(
        settings.value.copyWith(analysis: analysis),
        settings.fetchedAt,
      );
    }
    _updates.add(
      AppDataUpdate(
        kind: AppDataKind.settings,
        ownerId: userId,
        sessionEpoch: AppSession.instance.epoch,
      ),
    );
  }

  Future<SettingsSnapshot> loadSettings(
    String userId, {
    required Future<MatchingAnalysis> Function() fetchAnalysis,
    required Future<NotificationPreferences> Function() fetchPreferences,
    required Future<PushHealth> Function() fetchPushHealth,
    bool forceRefresh = false,
  }) async {
    final key = _key(userId);
    final cached = _settings[key];
    if (cached != null && AppSession.instance.readOnly) return cached.value;
    if (cached != null && !forceRefresh) {
      if (DateTime.now().difference(cached.fetchedAt) <= ttl) {
        return cached.value;
      }
      unawaited(
        _refreshSettings(
          userId,
          fetchAnalysis: fetchAnalysis,
          fetchPreferences: fetchPreferences,
          fetchPushHealth: fetchPushHealth,
          forceRefresh: true,
        ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return cached.value;
    }
    if (AppSession.instance.readOnly && cached == null) {
      throw StateError('設定資料尚未快取');
    }
    return _refreshSettings(
      userId,
      fetchAnalysis: fetchAnalysis,
      fetchPreferences: fetchPreferences,
      fetchPushHealth: fetchPushHealth,
      forceRefresh: forceRefresh,
    );
  }

  SettingsSnapshot? settingsFor(String userId) =>
      _settings[_key(userId)]?.value;

  MatchingAnalysis? analysisFor(String userId) =>
      _analysis[_key(userId)]?.value;

  List<MatchInvitation>? notificationsFor(String userId) =>
      _notifications[_key(userId)]?.value;

  List<Map<String, dynamic>>? aiRoomsFor(String userId) =>
      _aiRooms[_key(userId)]?.value;

  Future<ContactsSnapshot> loadContacts(
    String userId, {
    required Future<List<MatchContact>> Function() fetch,
    bool forceRefresh = false,
  }) => _contacts.load(userId, fetch: fetch, forceRefresh: forceRefresh);

  Future<PostsPage> loadPosts(
    String userId, {
    int limit = 12,
    int offset = 0,
    bool forceRefresh = false,
  }) => _postService.listPosts(
    userId: userId,
    limit: limit,
    offset: offset,
    forceRefresh: forceRefresh,
  );

  Future<CalendarSnapshot> loadCalendar(
    String userId, {
    bool forceRefresh = false,
    bool forceGoogle = false,
    bool includeGoogle = true,
  }) => _calendar.load(
    userId,
    forceRefresh: forceRefresh,
    forceGoogle: forceGoogle,
    includeGoogle: includeGoogle,
  );

  Future<List<MatchInvitation>> loadNotifications(
    String userId, {
    required Future<List<MatchInvitation>> Function() fetch,
    bool forceRefresh = false,
  }) async {
    final key = _key(userId);
    final cached = _notifications[key];
    if (cached != null && AppSession.instance.readOnly) return cached.value;
    if (cached != null && !forceRefresh) {
      if (DateTime.now().difference(cached.fetchedAt) <= ttl) {
        return cached.value;
      }
      unawaited(
        _refreshNotifications(
          userId,
          fetch,
        ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return cached.value;
    }
    if (AppSession.instance.readOnly && cached == null) {
      throw StateError('邀請通知尚未快取');
    }
    return _refreshNotifications(userId, fetch);
  }

  Future<List<Map<String, dynamic>>> loadAiRooms(
    String userId, {
    required Future<List<Map<String, dynamic>>> Function() fetch,
    bool forceRefresh = false,
  }) async {
    final key = _key(userId);
    final cached = _aiRooms[key];
    if (cached != null && AppSession.instance.readOnly) return cached.value;
    if (cached != null && !forceRefresh) {
      if (DateTime.now().difference(cached.fetchedAt) <= ttl) {
        return cached.value;
      }
      unawaited(
        _refreshAiRooms(
          userId,
          fetch,
        ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return cached.value;
    }
    if (AppSession.instance.readOnly && cached == null) {
      throw StateError('阿月房間清單尚未快取');
    }
    return _refreshAiRooms(userId, fetch);
  }

  Future<WarmupReport> warmUp({
    required String userId,
    required int sessionEpoch,
  }) {
    final key = _key(userId);
    if (key.$2 != sessionEpoch) {
      return Future.error(StateError('Session changed'));
    }
    final existing = _warmups[key];
    if (existing != null) return existing;

    final operation = _runWarmup(userId, sessionEpoch);
    _warmups[key] = operation;
    return operation.whenComplete(() {
      if (identical(_warmups[key], operation)) {
        _warmups.remove(key);
        _lastWarmupAt[key] = DateTime.now();
      }
    });
  }

  Future<void> refreshIfStale(String userId, int sessionEpoch) async {
    final key = _key(userId);
    final last = _lastWarmupAt[key];
    if (last != null && DateTime.now().difference(last) < resumeCooldown) {
      return;
    }
    await warmUp(userId: userId, sessionEpoch: sessionEpoch);
  }

  Future<MatchingAnalysis> _refreshAnalysis(
    String userId,
    Future<MatchingAnalysis> Function() fetch,
  ) {
    final key = _key(userId);
    final existing = _analysisPending[key];
    if (existing != null) return existing;
    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(userId);
    final operation = () async {
      final value = await fetch();
      _ensureCurrent(userId, epoch, generation);
      _analysis[key] = _Timed(value, DateTime.now());
      _updates.add(
        AppDataUpdate(
          kind: AppDataKind.settings,
          ownerId: userId,
          sessionEpoch: epoch,
        ),
      );
      return value;
    }();
    _analysisPending[key] = operation;
    return operation.whenComplete(() {
      if (identical(_analysisPending[key], operation)) {
        _analysisPending.remove(key);
      }
    });
  }

  Future<SettingsSnapshot> _refreshSettings(
    String userId, {
    required Future<MatchingAnalysis> Function() fetchAnalysis,
    required Future<NotificationPreferences> Function() fetchPreferences,
    required Future<PushHealth> Function() fetchPushHealth,
    required bool forceRefresh,
  }) {
    final key = _key(userId);
    final existing = _settingsPending[key];
    if (existing != null) return existing;
    final operation = () async {
      final analysis = await loadAnalysis(
        userId,
        fetch: fetchAnalysis,
        forceRefresh: forceRefresh,
      );
      final previous = _settings[key]?.value;
      final preferences = await fetchPreferences().catchError(
        (_) =>
            previous?.notificationPreferences ??
            const NotificationPreferences(),
      );
      final health = await fetchPushHealth().catchError(
        (_) =>
            previous?.pushHealth ??
            const PushHealth(PushHealthStatus.permissionRequired, '尚未開啟通知'),
      );
      _ensureCurrent(
        userId,
        AppSession.instance.epoch,
        AppCache.instance.generation(userId),
      );
      final snapshot = SettingsSnapshot(
        analysis: analysis,
        notificationPreferences: preferences,
        pushHealth: health,
        fetchedAt: DateTime.now(),
      );
      _settings[key] = _Timed(snapshot, snapshot.fetchedAt);
      _updates.add(
        AppDataUpdate(
          kind: AppDataKind.settings,
          ownerId: userId,
          sessionEpoch: AppSession.instance.epoch,
        ),
      );
      return snapshot;
    }();
    _settingsPending[key] = operation;
    return operation.whenComplete(() {
      if (identical(_settingsPending[key], operation)) {
        _settingsPending.remove(key);
      }
    });
  }

  Future<List<MatchInvitation>> _refreshNotifications(
    String userId,
    Future<List<MatchInvitation>> Function() fetch,
  ) {
    final key = _key(userId);
    final existing = _notificationsPending[key];
    if (existing != null) return existing;
    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(userId);
    final operation = () async {
      final value = List<MatchInvitation>.unmodifiable(await fetch());
      _ensureCurrent(userId, epoch, generation);
      _notifications[key] = _Timed(value, DateTime.now());
      _updates.add(
        AppDataUpdate(
          kind: AppDataKind.settings,
          ownerId: userId,
          sessionEpoch: epoch,
        ),
      );
      return value;
    }();
    _notificationsPending[key] = operation;
    return operation.whenComplete(() {
      if (identical(_notificationsPending[key], operation)) {
        _notificationsPending.remove(key);
      }
    });
  }

  Future<List<Map<String, dynamic>>> _refreshAiRooms(
    String userId,
    Future<List<Map<String, dynamic>>> Function() fetch,
  ) {
    final key = _key(userId);
    final existing = _aiRoomsPending[key];
    if (existing != null) return existing;
    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(userId);
    final operation = () async {
      final value = List<Map<String, dynamic>>.unmodifiable(
        (await fetch()).map((item) => Map<String, dynamic>.from(item)),
      );
      _ensureCurrent(userId, epoch, generation);
      _aiRooms[key] = _Timed(value, DateTime.now());
      _updates.add(
        AppDataUpdate(
          kind: AppDataKind.aiRooms,
          ownerId: userId,
          sessionEpoch: epoch,
        ),
      );
      return value;
    }();
    _aiRoomsPending[key] = operation;
    return operation.whenComplete(() {
      if (identical(_aiRoomsPending[key], operation)) {
        _aiRoomsPending.remove(key);
      }
    });
  }

  Future<WarmupReport> _runWarmup(String userId, int sessionEpoch) async {
    final report = WarmupReport(ownerId: userId, sessionEpoch: sessionEpoch);
    models.Document? profile;
    ContactsSnapshot? contacts;
    PostsPage? posts;
    CalendarSnapshot? calendar;

    final tasks = <Future<void> Function()>[
      () => _runFeature(
        report,
        'profile',
        () async => profile = await _authService.getUserProfile(userId),
      ),
      () => _runFeature(
        report,
        'contacts',
        () async => contacts = await loadContacts(
          userId,
          fetch: () => _matchmakingService.getContacts(userId),
        ),
      ),
      () => _runFeature(report, 'settings', () async {
        await loadSettings(
          userId,
          fetchAnalysis: () => _matchmakingService.getMatchingAnalysis(userId),
          fetchPreferences: () => _pushService.loadPreferences(notify: false),
          fetchPushHealth: () async {
            await _pushService.refreshHealth();
            return _pushService.health;
          },
        );
      }),
      () => _runFeature(
        report,
        'posts',
        () async => posts = await loadPosts(userId),
      ),
      () => _runFeature(report, 'calendar', () async {
        calendar = await loadCalendar(userId, includeGoogle: false);
      }),
      () => _runFeature(report, 'aiRooms', () async {
        await loadAiRooms(
          userId,
          fetch: () => _ayueService.listAiRooms(userId),
        );
      }),
    ];
    // CalendarRepository deliberately starts its personal-events and access
    // reads in parallel. Keep only three feature groups active here so the
    // two calendar requests still leave the app-wide warmup below four
    // concurrent network operations.
    await _runBounded(tasks, maxConcurrent: 3);
    if (!_belongsToCurrentSession(userId) ||
        AppSession.instance.epoch != sessionEpoch) {
      return report;
    }

    final contactIds = contacts?.userContacts
        .take(8)
        .map((contact) => contact.id)
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    await _runBounded([
      if (contactIds != null && contactIds.isNotEmpty)
        () => _prefetchContactProfiles(contactIds),
      if (calendar != null)
        () async {
          try {
            await _calendar.refreshGoogleIfNeeded(userId);
          } catch (_) {
            // Google Calendar is optional; a failed sync must not fail the
            // rest of the authenticated app warmup.
          }
        },
      if (profile != null || posts != null)
        () => _prefetchImages(profile, posts),
    ], maxConcurrent: 1);
    return report;
  }

  Future<void> _runFeature(
    WarmupReport report,
    String name,
    Future<void> Function() operation,
  ) async {
    try {
      await operation();
      report.completed.add(name);
    } catch (error) {
      report.failures[name] = error;
    }
  }

  Future<void> _prefetchContactProfiles(List<String> userIds) async {
    var next = 0;
    Future<void> worker() async {
      while (next < userIds.length) {
        final id = userIds[next++];
        try {
          await _authService.getUserProfile(id);
        } catch (_) {
          // ChatListPage retains its name/photo fallback for an unavailable
          // contact profile.
        }
      }
    }

    final workers = userIds.length.clamp(0, 4).toInt();
    await Future.wait(List.generate(workers, (_) => worker()));
  }

  Future<void> _prefetchImages(
    models.Document? profile,
    PostsPage? posts,
  ) async {
    final ids = <String>{};
    final profileId = profile?.data['photo_id']?.toString().trim() ?? '';
    if (profileId.isNotEmpty) ids.add(profileId);
    for (final post in (posts?.items ?? const <PostModel>[]).take(4)) {
      if (post.imageIds.isNotEmpty && post.imageIds.first.isNotEmpty) {
        ids.add('${AppwriteConfig.postsBucketId}:${post.imageIds.first}');
      }
    }
    final values = ids.toList(growable: false);
    var next = 0;
    Future<void> worker() async {
      while (next < values.length) {
        final id = values[next++];
        try {
          final separator = id.indexOf(':');
          final bucket = separator > 0
              ? id.substring(0, separator)
              : AppwriteConfig.bucketId;
          final fileId = separator > 0 ? id.substring(separator + 1) : id;
          await ImageCacheRepository.instance.load(
            ImageCacheRepository.instance.resource(fileId, bucket: bucket),
          );
        } catch (_) {
          // Visible widgets will retry through the authoritative image cache.
        }
      }
    }

    final workers = values.length.clamp(0, 2).toInt();
    await Future.wait(List.generate(workers, (_) => worker()));
  }

  Future<void> _runBounded(
    List<Future<void> Function()> tasks, {
    required int maxConcurrent,
  }) async {
    if (tasks.isEmpty) return;
    var next = 0;
    Future<void> worker() async {
      while (next < tasks.length) {
        final task = tasks[next++];
        await task();
      }
    }

    final workers = tasks.length.clamp(0, maxConcurrent).toInt();
    await Future.wait(List.generate(workers, (_) => worker()));
  }

  (String, int, int) _key(String userId) =>
      (userId, AppSession.instance.epoch, AppCache.instance.generation(userId));

  bool _belongsToCurrentSession(String userId) =>
      AppSession.instance.userId == userId;

  void _ensureCurrent(String userId, int epoch, int generation) {
    if (AppSession.instance.epoch != epoch ||
        AppSession.instance.userId != userId ||
        !AppCache.instance.isCurrent(userId, generation)) {
      throw StateError('Account changed');
    }
  }

  void clearUser(String userId) {
    _analysis.removeWhere((key, _) => key.$1 == userId);
    _analysisPending.removeWhere((key, _) => key.$1 == userId);
    _notifications.removeWhere((key, _) => key.$1 == userId);
    _notificationsPending.removeWhere((key, _) => key.$1 == userId);
    _aiRooms.removeWhere((key, _) => key.$1 == userId);
    _aiRoomsPending.removeWhere((key, _) => key.$1 == userId);
    _settings.removeWhere((key, _) => key.$1 == userId);
    _settingsPending.removeWhere((key, _) => key.$1 == userId);
    _warmups.removeWhere((key, _) => key.$1 == userId);
    _lastWarmupAt.removeWhere((key, _) => key.$1 == userId);
    _contacts.clearUser(userId);
    _calendar.clearUser(userId);
    PostCacheRepository.instance.clearUser(userId);
  }

  void dispose() {
    AppSession.instance.removeListener(_handleSessionChanged);
    _profileSubscription.cancel();
    _contactSubscription.cancel();
    _postSubscription.cancel();
    _calendarSubscription.cancel();
    _updates.close();
  }
}
