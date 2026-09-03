import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../app_session.dart';
import 'app_cache.dart';

/// Stores confirmed render state only. Restoring a snapshot has no side effects.
mixin RoomCacheMixin<T extends StatefulWidget> on State<T> {
  AppCache get conversationCache => AppCache.instance;
  String? _cacheUser;
  String? _cacheRoom;
  int? _cacheTicket;
  Timer? _cacheTimer;
  String? _lastSnapshot;
  bool _applyingCache = false;
  bool _roomVerified = false;
  bool _wasReadOnly = false;
  Map<String, dynamic>? exportRoomSnapshot();
  void applyRoomSnapshot(Map<String, dynamic> snapshot);
  Future<void> refreshCachedRoom();
  int? get roomCacheTicket => _cacheTicket;
  bool get roomActionsEnabled => _roomVerified && !AppSession.instance.readOnly;
  void markRoomSynced() {
    _roomVerified = true;
  }

  @override
  void initState() {
    super.initState();
    _wasReadOnly = AppSession.instance.readOnly;
    AppSession.instance.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (!mounted) return;
    final readOnly = AppSession.instance.readOnly;
    if (readOnly) _roomVerified = false;
    final reconnect =
        _wasReadOnly && !readOnly && AppSession.instance.userId == _cacheUser;
    _wasReadOnly = readOnly;
    setState(() {});
    if (reconnect) unawaited(refreshCachedRoom().catchError((Object _) {}));
  }

  Future<bool> bindRoomCache(String user, String room) async {
    if (_cacheUser == user && _cacheRoom == room) return false;
    _cacheUser = user;
    _cacheRoom = room;
    _cacheTicket = conversationCache.generation(user);
    final snapshot = await MessageCache(
      cache: conversationCache,
    ).load(user, room);
    if (!mounted ||
        snapshot == null ||
        !conversationCache.isCurrent(user, _cacheTicket!)) {
      return false;
    }
    _applyingCache = true;
    try {
      setState(() => applyRoomSnapshot(snapshot));
      return true;
    } catch (_) {
      await conversationCache.remove(user, 'messages', room);
      return false;
    } finally {
      _applyingCache = false;
    }
  }

  Future<void> forgetRoomCache() async {
    final user = _cacheUser, room = _cacheRoom;
    _cacheTimer?.cancel();
    _cacheUser = null;
    _cacheRoom = null;
    _cacheTicket = null;
    _roomVerified = false;
    if (user != null && room != null) {
      await conversationCache.remove(user, 'messages', room);
    }
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    if (_applyingCache || _cacheUser == null) return;
    _cacheTimer?.cancel();
    _cacheTimer = Timer(const Duration(milliseconds: 200), _persistRoom);
  }

  void _persistRoom() {
    final user = _cacheUser, room = _cacheRoom;
    if (user == null || room == null || _applyingCache) return;
    final snapshot = exportRoomSnapshot();
    if (snapshot == null) return;
    final messages = (snapshot['messages'] as List? ?? [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final serialized = jsonEncode(snapshot);
    if (_lastSnapshot == serialized) return;
    _lastSnapshot = serialized;
    final state = Map<String, dynamic>.from(snapshot)..remove('messages');
    unawaited(
      MessageCache(
        cache: conversationCache,
      ).save(user, room, messages, state: state, ticket: _cacheTicket),
    );
  }

  @override
  void dispose() {
    _cacheTimer?.cancel();
    _persistRoom();
    AppSession.instance.removeListener(_sessionChanged);
    super.dispose();
  }
}

/// Keep the reader's position when fresh messages are inserted at the bottom
/// of a reversed chat. Forward lists append below the reader without adjustment.
VoidCallback preserveChatScroll(
  ScrollController controller, {
  bool reverse = false,
}) {
  if (!controller.hasClients) return () {};
  final offset = controller.offset;
  final extent = controller.position.maxScrollExtent;
  if ((reverse ? offset : extent - offset) < 120) return () {};
  return () => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!controller.hasClients) return;
    final next = reverse
        ? offset + controller.position.maxScrollExtent - extent
        : offset;
    controller.jumpTo(next.clamp(0.0, controller.position.maxScrollExtent));
  });
}
