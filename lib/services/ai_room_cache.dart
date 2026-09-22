import 'cache/app_cache.dart';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Serializable snapshot of one AI room list entry.
class CachedAiRoom {
  final String roomId;
  final String title;
  final String localTitlePreview;
  final bool needsTitle;
  final bool isLegacy;
  final double updatedAt;
  final double latestMessage;
  final bool isNew;
  final int unreadCount;
  final String roomKind;
  final bool isPinned;
  final bool canRename;
  final bool canDelete;
  final int pendingActionCount;
  final int waitingOtherCount;
  final String assessmentState;
  final String assessmentKind;
  final int? assessmentRevision;

  const CachedAiRoom({
    required this.roomId,
    required this.title,
    this.localTitlePreview = '',
    required this.needsTitle,
    required this.isLegacy,
    required this.updatedAt,
    required this.latestMessage,
    this.isNew = false,
    this.unreadCount = 0,
    this.roomKind = 'conversation',
    this.isPinned = false,
    this.canRename = true,
    this.canDelete = true,
    this.pendingActionCount = 0,
    this.waitingOtherCount = 0,
    this.assessmentState = '',
    this.assessmentKind = '',
    this.assessmentRevision,
  });

  factory CachedAiRoom.fromApi(Map<String, dynamic> room) {
    return CachedAiRoom(
      roomId: room['room_id']?.toString() ?? '',
      title: room['title']?.toString() ?? '',
      localTitlePreview: room['local_title_preview']?.toString() ?? '',
      needsTitle: room['needs_title'] == true,
      isLegacy: room['is_legacy'] == true,
      updatedAt: _doubleFrom(room['updated_at']),
      latestMessage: _doubleFrom(room['latest_message']),
      isNew: room['is_new'] == true,
      unreadCount: _intFrom(room['unread_count']),
      roomKind: room['room_kind']?.toString() ?? 'conversation',
      isPinned: room['is_pinned'] == true,
      canRename: room['can_rename'] != false,
      canDelete: room['can_delete'] != false,
      pendingActionCount: _intFrom(
        room['pending_action_count'] ?? room['pending_count'],
      ),
      waitingOtherCount: _intFrom(room['waiting_other_count']),
      assessmentState: room['assessment_state']?.toString() ?? '',
      assessmentKind: room['assessment_kind']?.toString() ?? '',
      assessmentRevision: _nullableInt(room['assessment_revision']),
    );
  }

  Map<String, dynamic> toApiJson() => <String, dynamic>{
    'room_id': roomId,
    'title': title,
    if (localTitlePreview.isNotEmpty) 'local_title_preview': localTitlePreview,
    'needs_title': needsTitle,
    'is_legacy': isLegacy,
    'updated_at': updatedAt,
    'latest_message': latestMessage,
    'is_new': isNew,
    'unread_count': unreadCount,
    'room_kind': roomKind,
    'is_pinned': isPinned,
    'can_rename': canRename,
    'can_delete': canDelete,
    'pending_action_count': pendingActionCount,
    'waiting_other_count': waitingOtherCount,
    'assessment_state': assessmentState,
    'assessment_kind': assessmentKind,
    'assessment_revision': assessmentRevision,
  };

  static CachedAiRoom? fromJson(dynamic json) {
    if (json is! Map) return null;
    return CachedAiRoom(
      roomId: json['room_id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      localTitlePreview: json['local_title_preview']?.toString() ?? '',
      needsTitle: json['needs_title'] == true,
      isLegacy: json['is_legacy'] == true,
      updatedAt: _doubleFrom(json['updated_at']),
      latestMessage: _doubleFrom(json['latest_message']),
      isNew: json['is_new'] == true,
      unreadCount: _intFrom(json['unread_count']),
      roomKind: json['room_kind']?.toString() ?? 'conversation',
      isPinned: json['is_pinned'] == true,
      canRename: json['can_rename'] != false,
      canDelete: json['can_delete'] != false,
      pendingActionCount: _intFrom(
        json['pending_action_count'] ?? json['pending_count'],
      ),
      waitingOtherCount: _intFrom(json['waiting_other_count']),
      assessmentState: json['assessment_state']?.toString() ?? '',
      assessmentKind: json['assessment_kind']?.toString() ?? '',
      assessmentRevision: _nullableInt(json['assessment_revision']),
    );
  }

  static double _doubleFrom(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  static int? _nullableInt(dynamic value) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '');
  }

  static int _intFrom(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

/// Persists the AI room list so opening the room sheet can render instantly
/// from cache while the network refresh lands in the background.
///
/// Data is stored per user so switching accounts never leaks rooms. The
/// The snapshot stores room metadata plus an optional short local title preview.
/// A preview never replaces the canonical title or changes needs_title.
class AiRoomCacheService {
  static const String _keyPrefix = 'ai_rooms_cache_v1';

  String _key(String userId) => '$_keyPrefix:$userId';

  String get _currentUserIdKey => '$_keyPrefix:current_user';

  /// The last logged-in user id, persisted so the cached room list can be
  /// located without any network call.
  Future<String?> loadUserId() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_currentUserIdKey);
    return (id == null || id.isEmpty) ? null : id;
  }

  Future<void> saveUserId(String userId) async {
    if (!AppCache.instance.isCurrent(
      userId,
      AppCache.instance.generation(userId),
    )) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_currentUserIdKey, userId);
  }

  /// Loads the cached room list for [userId], or null when nothing is cached.
  Future<List<CachedAiRoom>?> load(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(userId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final rooms = decoded
          .map(CachedAiRoom.fromJson)
          .whereType<CachedAiRoom>()
          .toList();
      return rooms.isEmpty ? null : rooms;
    } catch (_) {
      return null;
    }
  }

  /// Saves [rooms] for [userId] as the newest snapshot.
  Future<void> save(String userId, List<Map<String, dynamic>> rooms) async {
    if (!AppCache.instance.isCurrent(
      userId,
      AppCache.instance.generation(userId),
    )) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(userId),
      jsonEncode(
        rooms.map((room) => CachedAiRoom.fromApi(room).toApiJson()).toList(),
      ),
    );
  }

  /// Clears the cached room list for [userId] (e.g. after a logout).
  Future<void> clear(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(userId));
  }
}
