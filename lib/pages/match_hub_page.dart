import '../services/app_voice/app_voice_surface.dart';
import 'package:dating_app/theme/app_typography.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_session.dart';
import '../services/app_voice/app_voice_conversation_updates.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_scope.dart';
import '../services/app_voice/app_voice_visible_choice_registry.dart';
import '../services/auth_service.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/match_hub_cards.dart';
import '../services/visible_refresh_controller.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/decline_reason_dialog.dart';
import '../widgets/match_hub_invitation_card.dart';
import 'chat_room_page.dart';
import 'match_chat_page.dart';

String matchHubRoomId(String userId) => 'ai_room::$userId::match_hub';

/// Invitation inbox. Saved room messages only provide card references.
/// Ordinary conversation and its composer never render on this surface.
class MatchHubPage extends StatefulWidget {
  final String? userId;
  final String? initialFocusMatchId;
  final String? initialFocusNamespace;
  final AyueV3ApiService? api;
  final DateTime Function()? now;

  const MatchHubPage({
    super.key,
    this.userId,
    this.initialFocusMatchId,
    this.initialFocusNamespace,
    this.api,
    this.now,
  });

  @override
  State<MatchHubPage> createState() => _MatchHubPageState();
}

class _MatchHubPageState extends State<MatchHubPage>
    with WidgetsBindingObserver
    implements AppVoicePageScope {
  late final AyueV3ApiService _api = widget.api ?? AyueV3ApiService();
  final int _sessionEpoch = AppSession.instance.epoch;
  final Map<String, GlobalKey> _cardKeys = {};
  final Map<String, Map<String, dynamic>> _resolvedCards = {};
  final Set<String> _busy = {};
  List<Map<String, dynamic>> _cards = [];
  String? _userId;
  String _hubRoomId = '';
  bool _loading = true;
  bool _refreshing = false;
  bool _offline = false;
  bool _historyExpanded = false;
  bool _focusHandled = false;
  bool _historyRefreshing = false;
  String _lastLiveSignature = '';
  DateTime? _lastHistoryRefresh;
  String? _historyError;
  final Set<String> _expandedCurrentCards = {};
  String _searchStatus = 'idle';
  Map<String, dynamic> _dailyQuota = const {};
  String? _error;
  late final VisibleRefreshController _poll;
  bool _appResumed = true;
  bool _otherInvitationsExpanded = false;
  final Set<String> _unverifiedIds = {};
  final Map<String, Future<void>> _stateReads = {};
  final Map<String, DateTime> _stateRetryAfter = {};
  DateTime? _historyRetryAfter;
  String? _focusError;
  final ScrollController _scroll = ScrollController();
  StreamSubscription<AppVoiceConversationUpdate>? _voiceUpdateSubscription;
  final Map<String, Object> _voiceChoiceOwners = <String, Object>{};

  @override
  AppVoicePageContext get voiceContext =>
      const AppVoicePageContext(scope: 'match_hub');

  DateTime _now() => widget.now?.call() ?? DateTime.now();

  String get _cacheKey => 'match_hub_snapshot_v1:${_userId ?? ''}';
  bool get _currentSession =>
      mounted && AppSession.instance.epoch == _sessionEpoch;

  @override
  void initState() {
    super.initState();
    AppVoiceScopeRegistry.instance.register(this);
    _voiceUpdateSubscription = AppVoiceConversationUpdates.instance.stream
        .listen(_handleVoiceUpdate);
    WidgetsBinding.instance.addObserver(this);
    AppSession.instance.addListener(_sessionChanged);
    _poll = VisibleRefreshController(
      interval: const Duration(seconds: 3),
      onRefresh: _refresh,
    );
    unawaited(_load());
  }

  void _handleVoiceUpdate(AppVoiceConversationUpdate update) {
    if (!mounted ||
        update.surface != AppVoiceConversationSurface.matchHub ||
        update.userId != _userId) {
      return;
    }
    unawaited(_refresh(includeHistory: true));
  }

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    return const AppVoiceActionResult.failure('牽線操作會由語音助理的安全執行器處理。');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncVisibility();
  }

  void _syncVisibility() {
    _poll.setVisible(
      _appResumed &&
          _currentSession &&
          ModalRoute.of(context)?.isCurrent != false,
    );
  }

  void _sessionChanged() {
    if (!mounted) return;
    if (!_currentSession) {
      _poll.setVisible(false);
      setState(() {
        _cards = [];
        _loading = false;
        _offline = true;
        _error = '帳號已切換，請重新開啟邀請專區。';
      });
    } else {
      setState(() {});
      if (!AppSession.instance.readOnly) unawaited(_refresh());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    if (mounted) _syncVisibility();
  }

  Future<void> _load() async {
    final user = widget.userId == null
        ? await AuthService().getCurrentUser()
        : null;
    final id = widget.userId ?? user?.$id ?? AppSession.instance.userId;
    if (!_currentSession) return;
    if (id == null || id.trim().isEmpty) {
      setState(() {
        _loading = false;
        _error = '需要先登入，才能查看邀請。';
      });
      return;
    }
    _userId = id;
    _hubRoomId = matchHubRoomId(id);
    await _loadCache();
    final focus = widget.initialFocusMatchId?.trim() ?? '';
    if (focus.isNotEmpty) unawaited(_readCardState(focus, focused: true));
    await _refresh(includeHistory: true);
  }

  Future<void> _loadCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['cards'] is! List || !_currentSession) {
        return;
      }
      final cards = (decoded['cards'] as List).whereType<Map>().map(
        (value) => Map<String, dynamic>.from(value),
      );
      setState(() {
        _cards = mergeHubCards(cards, []);
        _unverifiedIds.addAll(
          _cards.where(isCurrentHubInvitation).map(hubMatchId),
        );
        _offline = AppSession.instance.offline;
        _loading = false;
        _historyError = null;
        _searchStatus = '${decoded['search_status'] ?? 'idle'}';
        _dailyQuota = decoded['daily_quota'] is Map
            ? Map<String, dynamic>.from(decoded['daily_quota'] as Map)
            : const {};
      });
    } catch (_) {
      // A damaged cache is replaced by the next canonical read.
    }
  }

  Future<void> _refresh({bool includeHistory = false}) async {
    final userId = _userId;
    if (userId == null || !_currentSession || _refreshing) return;
    _refreshing = true;
    try {
      final status = await _api.getMatchStatus(userId);
      if (!_currentSession) return;
      final hubUnsupported =
          status.matchHubV1Enabled == false ||
          (status.matchHubV1Enabled == null && status.hubRoomId.isEmpty);
      if (hubUnsupported) {
        setState(() {
          _cards = [];
          _loading = false;
          _offline = true;
          _searchStatus = 'idle';
          _error = '目前服務尚未提供邀請專區，請稍後再試。';
        });
        return;
      }
      _hubRoomId = status.hubRoomId;
      _searchStatus = status.search.status;
      _dailyQuota = status.dailyQuota;
      final live = <String, Map<String, dynamic>>{
        for (final card in status.hubCards)
          if (hubMatchId(card).isNotEmpty && _focusNamespaceMatches(card))
            hubMatchId(card): card,
      };
      final liveSignature = live.values
          .map(
            (card) =>
                '${hubMatchId(card)}:${hubStatus(card)}:${hubRevision(card)}:${card['updated_at'] ?? ''}',
          )
          .join('|');
      final statusChanged = liveSignature != _lastLiveSignature;
      _lastLiveSignature = liveSignature;
      final missingIds = _cards
          .where(isCurrentHubInvitation)
          .map(hubMatchId)
          .where((id) => !live.containsKey(id))
          .toSet();
      _unverifiedIds.addAll(missingIds);
      _unverifiedIds.removeAll(live.keys);
      final visibleCards = mergeHubCards(_cards, [
        ...live.values,
        ..._resolvedCards.values,
      ]);
      if (!_currentSession) return;
      setState(() {
        _cards = visibleCards;
        _loading = false;
        _offline = false;
        _error = null;
      });
      _seedExpandedCards();
      _focusCardIfNeeded();
      unawaited(_saveCache(visibleCards));
      for (final id in _unverifiedIds.toList()) {
        unawaited(_readCardState(id));
      }
      final focus = widget.initialFocusMatchId?.trim() ?? '';
      if (focus.isNotEmpty &&
          !_cards.any((card) => hubMatchId(card) == focus)) {
        unawaited(_readCardState(focus, focused: true));
      }
      if (includeHistory ||
          statusChanged ||
          _lastHistoryRefresh == null ||
          _historyError != null) {
        unawaited(
          _refreshHistory(
            userId,
            _hubRoomId,
            force: includeHistory || statusChanged,
          ),
        );
      }
    } catch (_) {
      if (!_currentSession) return;
      setState(() {
        _loading = false;
        _offline = true;
        _error = _cards.isEmpty ? '目前無法讀取邀請，請再試一次。' : '更新失敗，暫時顯示上次的邀請。';
      });
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _saveCache(List<Map<String, dynamic>> cards) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_currentSession) return;
      await prefs.setString(
        _cacheKey,
        jsonEncode({
          'cards': cards,
          'search_status': _searchStatus,
          'daily_quota': _dailyQuota,
          'saved_at': _now().millisecondsSinceEpoch / 1000,
        }),
      );
    } catch (_) {
      // Cache is an offline convenience and never blocks the live inbox.
    }
  }

  Future<Map<String, dynamic>> _canonicalCard(String id) async {
    try {
      final state = await _api
          .getMatchState(userId: _userId!, matchId: id)
          .timeout(const Duration(seconds: 15));
      final projected = <String, dynamic>{...state, 'match_id': id};
      if (state['status'] != null) {
        projected['canonical_status'] = state['status'];
      }
      if (!isCurrentHubInvitation(projected) &&
          !isTerminalHubInvitation(projected)) {
        throw const FormatException('Missing canonical proposal state');
      }
      if (id == widget.initialFocusMatchId &&
          widget.initialFocusNamespace?.isNotEmpty == true &&
          projected['proposal_namespace'] != widget.initialFocusNamespace) {
        throw const AyueV3ApiException('這張邀請的類型不符，請重新開啟。', statusCode: 404);
      }
      return projected;
    } on AyueV3ApiException catch (error) {
      if (error.statusCode != 403 && error.statusCode != 404) rethrow;
      return {
        'match_id': id,
        'canonical_status': 'unavailable',
        'stage': 'unavailable',
      };
    }
  }

  bool _focusNamespaceMatches(Map<String, dynamic> card) =>
      hubMatchId(card) != widget.initialFocusMatchId ||
      widget.initialFocusNamespace?.isNotEmpty != true ||
      card['proposal_namespace'] == widget.initialFocusNamespace;

  Future<void> _readCardState(String id, {bool focused = false}) {
    if (_stateReads.containsKey(id)) return _stateReads[id]!;
    final retry = _stateRetryAfter[id];
    if (!_currentSession ||
        _userId == null ||
        (retry != null && _now().isBefore(retry))) {
      return Future.value();
    }
    final future = () async {
      try {
        final state = await _canonicalCard(id);
        if (!_currentSession) return;
        setState(() {
          _unverifiedIds.remove(id);
          // Do not retain cached private text after access is revoked.
          if (hubStatus(state) == 'unavailable') {
            _cards.removeWhere((card) => hubMatchId(card) == id);
            _resolvedCards.remove(id);
          }
          _cards = mergeHubCards(_cards, [state]);
          if (focused) _focusError = null;
        });
        _stateRetryAfter.remove(id);
        _seedExpandedCards();
        _focusCardIfNeeded();
        unawaited(_saveCache(_cards));
      } catch (_) {
        _stateRetryAfter[id] = _now().add(const Duration(seconds: 30));
        if (_currentSession && focused) {
          setState(() => _focusError = '這張邀請目前無法讀取，請稍後重新整理。');
        }
      } finally {
        _stateReads.remove(id);
      }
    }();
    _stateReads[id] = future;
    return future;
  }

  Future<void> _refreshHistory(
    String userId,
    String roomId, {
    bool force = false,
  }) async {
    if (_historyRefreshing || !_currentSession) return;
    final now = _now();
    if (_historyRetryAfter != null && now.isBefore(_historyRetryAfter!)) return;
    if (!force &&
        _lastHistoryRefresh != null &&
        _historyError == null &&
        now.difference(_lastHistoryRefresh!) < const Duration(seconds: 30)) {
      return;
    }
    _historyRefreshing = true;
    _lastHistoryRefresh = now;
    try {
      final history = await _api
          .getAiRoomMessages(userId: userId, aiRoomId: roomId, limit: 80)
          .timeout(const Duration(seconds: 30));
      if (!_currentSession || roomId != _hubRoomId) return;
      final references = hubHistoryCards(history['messages']);
      var failed = false;
      for (var start = 0; start < references.length; start += 4) {
        await Future.wait(
          references.skip(start).take(4).map((reference) async {
            final id = hubMatchId(reference);
            if (_cards.any(
                  (card) =>
                      hubMatchId(card) == id && isCurrentHubInvitation(card),
                ) &&
                !_unverifiedIds.contains(id)) {
              return;
            }
            try {
              final state = await _canonicalCard(id);
              if (!_currentSession) return;
              final card = hubStatus(state) == 'unavailable'
                  ? state
                  : <String, dynamic>{...reference, ...state};
              setState(() {
                if (hubStatus(card) == 'unavailable') {
                  _cards.removeWhere((item) => hubMatchId(item) == id);
                  _resolvedCards.remove(id);
                }
                // Merge with the latest live read, never the pre-await snapshot.
                _cards = mergeHubCards(_cards, [
                  card,
                  ..._resolvedCards.values,
                ]);
              });
            } catch (_) {
              failed = true;
            }
          }),
        );
      }
      if (!_currentSession) return;
      setState(() => _historyError = failed ? '部分歷史邀請無法載入，30 秒後可重試。' : null);
      _historyRetryAfter = failed
          ? _now().add(const Duration(seconds: 30))
          : null;
      _seedExpandedCards();
      _focusCardIfNeeded();
      unawaited(_saveCache(_cards));
    } catch (_) {
      _historyRetryAfter = _now().add(const Duration(seconds: 30));
      if (_currentSession) {
        setState(() => _historyError = '歷史邀請目前無法載入，30 秒後可重試。');
      }
    } finally {
      _historyRefreshing = false;
    }
  }

  void _seedExpandedCards() {
    final currentIds = _cards
        .where(isCurrentHubInvitation)
        .map(hubMatchId)
        .where((id) => id.isNotEmpty)
        .toSet();
    _expandedCurrentCards.removeWhere((id) => !currentIds.contains(id));
    if (widget.initialFocusMatchId?.isNotEmpty == true) return;
    if (_expandedCurrentCards.isEmpty && currentIds.isNotEmpty) {
      final first = _cards.firstWhere(
        (card) => isCurrentHubInvitation(card) && canReplyToHubInvitation(card),
        orElse: () => _cards.firstWhere(isCurrentHubInvitation),
      );
      final id = hubMatchId(first);
      if (id.isNotEmpty) _expandedCurrentCards.add(id);
    }
  }

  void _focusCardIfNeeded() {
    if (_focusHandled) return;
    final id = widget.initialFocusMatchId?.trim() ?? '';
    final matches = _cards.where((card) => hubMatchId(card) == id);
    if (id.isEmpty || matches.isEmpty) return;
    _focusHandled = true;
    _expandedCurrentCards.add(id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _cardKeys[id]?.currentContext;
      if (target != null) {
        unawaited(Scrollable.ensureVisible(target, alignment: 0.1));
      }
    });
  }

  Future<void> _decide(
    Map<String, dynamic> card,
    String action, {
    bool voiceActivation = false,
  }) async {
    final userId = _userId;
    final id = hubMatchId(card);
    if (userId == null ||
        id.isEmpty ||
        _busy.contains(id) ||
        _unverifiedIds.contains(id) ||
        !_currentSession ||
        _offline ||
        AppSession.instance.readOnly) {
      return;
    }
    setState(() => _busy.add(id));
    try {
      List<String> explicitReasons = const [];
      if (action == 'decline' && !voiceActivation) {
        final reasons = await showDeclineReasonDialog(
          context,
          reasons: AyueMatchProposalProjection.declineReasons(card),
        );
        if (reasons == null || !_currentSession) return;
        explicitReasons = reasons;
      }
      final result = await _api.decideMatch(
        userId: userId,
        matchId: id,
        action: action,
        expectedStatus: hubStatus(card),
        expectedRevision: hubRevision(card),
        proposalNamespace: card['proposal_namespace']?.toString(),
        explicitReasons: explicitReasons,
      );
      if (!_currentSession) return;
      if (result.status == 'success') {
        final nextStatus = result.newStatus.isEmpty
            ? (action == 'accept' ? 'pending' : 'declined')
            : result.newStatus;
        final next = <String, dynamic>{
          ...card,
          'canonical_status': nextStatus,
          'status': nextStatus,
          'proposal_revision': result.revision ?? hubRevision(card) + 1,
          'decision_action': action,
          'stage': nextStatus == 'pending' ? 'waiting_other' : 'completed',
          'updated_at': _now().millisecondsSinceEpoch / 1000,
          if (result.chatReused) 'chat_reused': true,
        };
        setState(() {
          _resolvedCards[id] = next;
          _cards = mergeHubCards(_cards, [next]);
          if (!isCurrentHubInvitation(next)) _historyExpanded = true;
        });
      } else {
        _showSnack('邀請狀態已更新，請查看最新結果。');
      }
      await _refresh();
    } on AyueV3ApiException catch (error) {
      if (_currentSession) {
        _showSnack(error.message);
        if (error.isStaleMatchDecision) {
          _unverifiedIds.add(id);
          _stateRetryAfter.remove(id);
          await _readCardState(id);
          await _refresh();
        }
      }
    } catch (_) {
      if (_currentSession) _showSnack('回覆沒有送出，請再試一次。');
    } finally {
      if (_currentSession) setState(() => _busy.remove(id));
    }
  }

  Future<void> _openAcceptedChat(Map<String, dynamic> card) async {
    final userId = _userId;
    if (userId == null || _offline || _busy.contains(hubMatchId(card))) return;
    try {
      final state = await _api.getMatchState(
        userId: userId,
        matchId: hubMatchId(card),
      );
      final otherId = '${state['other_id'] ?? ''}';
      if (!mounted || !_currentSession) return;
      if (state['status'] != 'accepted' || otherId.isEmpty) {
        _showSnack('目前沒有可開啟的共同聊天室。');
        await _refresh();
        return;
      }
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ChatRoomPage(
            currentUserId: userId,
            otherUserId: otherId,
            otherUserName: '${state['counterparty_nickname'] ?? ''}',
          ),
        ),
      );
      await _refresh();
    } catch (_) {
      if (_currentSession) _showSnack('聊天室資訊暫時無法取得，請再試一次。');
    }
  }

  Future<void> _openSourceRoom(Map<String, dynamic> card) async {
    final id = '${card['source_room_id'] ?? ''}'.trim();
    if (id.isEmpty || id == _hubRoomId) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => MatchChatPage(aiRoomId: id)),
    );
    await _refresh();
  }

  void _showSnack(String message) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildCard(
    BuildContext context,
    Map<String, dynamic> card, {
    bool compact = false,
  }) {
    final id = hubMatchId(card);
    final source = '${card['source_room_id'] ?? ''}'.trim();
    return Padding(
      key: _cardKeys.putIfAbsent(id, GlobalKey.new),
      padding: const EdgeInsets.only(bottom: 16),
      child: AppVoiceTargetMarker(
        targetKey: id,
        child: MatchHubInvitationCard(
          card: card,
          compact: compact,
          busy: _busy.contains(id),
          refreshing: _unverifiedIds.contains(id),
          readOnly: _offline || AppSession.instance.readOnly,
          focused: id == widget.initialFocusMatchId,
          onDecision: (action) => _decide(card, action),
          onOpenChat: () => _openAcceptedChat(card),
          onOpenSource: source.isEmpty || source == _hubRoomId
              ? null
              : () => _openSourceRoom(card),
          onExpand: () => setState(() => _expandedCurrentCards.add(id)),
        ),
      ),
    );
  }

  bool _isVoiceCardVisible(String id) {
    final cardContext = _cardKeys[id]?.currentContext;
    if (cardContext == null) return false;
    final box = cardContext.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.overlaps(Offset.zero & MediaQuery.sizeOf(cardContext));
  }

  void _syncVoiceChoiceRegistrations() {
    if (!mounted) return;
    final replyable = <String, Map<String, dynamic>>{
      for (final card in _cards)
        if (canReplyToHubInvitation(card) && hubMatchId(card).isNotEmpty)
          hubMatchId(card): card,
    };
    for (final entry in _voiceChoiceOwners.entries.toList()) {
      if (!replyable.containsKey(entry.key)) {
        AppVoiceVisibleChoiceRegistry.instance.unregister(entry.value);
        _voiceChoiceOwners.remove(entry.key);
      }
    }
    for (final entry in replyable.entries) {
      final id = entry.key;
      final card = entry.value;
      final owner = _voiceChoiceOwners.putIfAbsent(id, Object.new);
      AppVoiceVisibleChoiceRegistry.instance.register(
        owner,
        choiceId: '$id:${hubRevision(card)}',
        isCurrentRoute: () =>
            mounted && (ModalRoute.of(context)?.isCurrent ?? true),
        isVisible: () => _isVoiceCardVisible(id),
        isAvailable: () {
          final current = _cards.where((item) => hubMatchId(item) == id);
          return mounted &&
              current.length == 1 &&
              !_busy.contains(id) &&
              !_unverifiedIds.contains(id) &&
              !_offline &&
              !AppSession.instance.readOnly &&
              canReplyToHubInvitation(current.single);
        },
        onSelected: (_, action) async {
          final current = _cards
              .where((item) => hubMatchId(item) == id)
              .toList(growable: false);
          if (current.length != 1) throw StateError('match_invitation_stale');
          await _decide(
            current.single,
            action == 'confirm' ? 'accept' : 'decline',
            voiceActivation: true,
          );
        },
      );
    }
  }

  Widget _notice(BuildContext context, String text, {VoidCallback? onRetry}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: TextStyle(color: DreamyColors.textSubColor(context)),
            ),
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: const Text('重新載入')),
          ],
        ),
      );

  Map<String, dynamic> _voiceScreenContent(List<Map<String, dynamic>> cards) {
    return <String, dynamic>{
      'kind': 'match_invitations',
      'content_permission': 'match_read',
      'title': '阿月牽線',
      'item_count': cards.length,
      'truncated': _cards.length > cards.length,
      'items': [
        for (final card in cards)
          <String, dynamic>{
            'title': AyueMatchProposalProjection.nicknameOf(card).isNotEmpty
                ? AyueMatchProposalProjection.nicknameOf(card)
                : hubInvitationTopic(card).isNotEmpty
                ? hubInvitationTopic(card)
                : '牽線邀請',
            'summary': AyueMatchProposalProjection.sourceSummaryOf(card),
            'status': hubStatus(card),
            'stage': card['stage']?.toString() ?? '',
          },
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncVoiceChoiceRegistrations();
    });
    final focus = widget.initialFocusMatchId?.trim() ?? '';
    final focusedCards = _cards
        .where((card) => hubMatchId(card) == focus)
        .toList();
    final focusedCard = focusedCards.isEmpty ? null : focusedCards.first;
    final current = _cards.where(isCurrentHubInvitation).toList();
    final history = _cards
        .where(
          (card) => isTerminalHubInvitation(card) && hubMatchId(card) != focus,
        )
        .toList();
    final unknown = _cards
        .where(
          (card) =>
              !isCurrentHubInvitation(card) &&
              !isTerminalHubInvitation(card) &&
              hubMatchId(card) != focus,
        )
        .toList();
    final primary = focus.isNotEmpty
        ? focusedCard
        : current.isEmpty
        ? null
        : current.first;
    final other = current
        .where((card) => hubMatchId(card) != hubMatchId(primary ?? {}))
        .toList();
    final pending = current.where(canReplyToHubInvitation).length;
    final waiting = current.length - pending;
    final activeQuota = _dailyQuota['active'];
    final activeRemaining = activeQuota is Map
        ? int.tryParse('${activeQuota['remaining'] ?? ''}')
        : null;
    final isSearching = const {
      'queued',
      'running',
      'searching',
    }.contains(_searchStatus);
    final retryHistory =
        _historyRetryAfter == null || !_now().isBefore(_historyRetryAfter!);
    final visibleCards = <Map<String, dynamic>>[
      ?primary,
      if (_otherInvitationsExpanded) ...other,
      ...unknown,
      if (_historyExpanded) ...history,
    ];
    return AppVoiceSurface(
      ownerId: _userId ?? '',
      scope: 'match_hub',
      ready: !_loading && !_offline && !AppSession.instance.readOnly,
      actions: const ['match.query', 'ayue.public_query', 'ui.target.select'],
      targets: [
        for (final card in visibleCards)
          AppVoiceTarget(
            key: hubMatchId(card),
            localId: hubMatchId(card),
            namespace: AyueMatchProposalProjection.namespaceOf(card) ?? '',
            revision: hubRevision(card),
            kind: 'match_invitation',
            label: AyueMatchProposalProjection.nicknameOf(card).isEmpty
                ? '牽線邀請'
                : AyueMatchProposalProjection.nicknameOf(card),
            attributes: {'status': hubStatus(card)},
            actions: [
              'ui.target.select',
              if (!_busy.contains(hubMatchId(card)) &&
                  !_unverifiedIds.contains(hubMatchId(card)) &&
                  isCurrentHubInvitation(card))
                'ayue.public_query',
            ],
          ),
      ],
      screenContent: _voiceScreenContent(visibleCards),
      child: Scaffold(
        extendBodyBehindAppBar: true,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          title: const Text('阿月牽線'),
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          actions: [
            IconButton(
              tooltip: '重新整理邀請',
              onPressed: _loading ? null : () => _refresh(includeHistory: true),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SizedBox.expand(
          key: const ValueKey('match-hub-background'),
          child: DreamyBackground(
            child: SafeArea(
              child: _loading && _cards.isEmpty
                  ? const Center(
                      child: CircularProgressIndicator(
                        semanticsLabel: '正在整理邀請',
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) => RefreshIndicator(
                        onRefresh: () => _refresh(includeHistory: true),
                        child: SingleChildScrollView(
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 680,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    20,
                                    16,
                                    32,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        '認識新朋友，或找個活動伴',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        '待你回覆 $pending · 等待對方 $waiting',
                                        style: TextStyle(
                                          color: DreamyColors.textSubColor(
                                            context,
                                          ),
                                        ),
                                      ),
                                      if (activeRemaining != null) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          '今天還能主動找 $activeRemaining 位，收到邀請不會佔用次數',
                                          style: TextStyle(
                                            color: DreamyColors.textSubColor(
                                              context,
                                            ),
                                            fontSize: AppFontSize.small,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 20),
                                      if (_offline)
                                        _notice(context, '離線瀏覽，連線後才能回覆'),
                                      if (_error != null)
                                        _notice(
                                          context,
                                          _error!,
                                          onRetry: _refresh,
                                        ),
                                      if (isSearching)
                                        _notice(context, '阿月正在找合適的人，找到後會顯示在這裡'),
                                      if (_searchStatus == 'quota_exceeded')
                                        _notice(
                                          context,
                                          '今天的主動牽線次數已用完（最多 3 次），明天會恢復。',
                                        ),
                                      if (focus.isNotEmpty &&
                                          focusedCard == null)
                                        _notice(
                                          context,
                                          _focusError ?? '正在讀取剛剛對話提到的邀請…',
                                          onRetry: _focusError == null
                                              ? null
                                              : _refresh,
                                        ),
                                      if (primary != null) ...[
                                        Text(
                                          focus.isNotEmpty ? '這張邀請' : '目前邀請',
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                        ),
                                        const SizedBox(height: 12),
                                        _buildCard(context, primary),
                                      ],
                                      if (other.isNotEmpty) ...[
                                        TextButton(
                                          onPressed: () => setState(
                                            () => _otherInvitationsExpanded =
                                                !_otherInvitationsExpanded,
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  '其他邀請（${other.length}）',
                                                ),
                                              ),
                                              Icon(
                                                _otherInvitationsExpanded
                                                    ? Icons.expand_less
                                                    : Icons.expand_more,
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (_otherInvitationsExpanded)
                                          ...other.map(
                                            (card) => _buildCard(
                                              context,
                                              card,
                                              compact: !_expandedCurrentCards
                                                  .contains(hubMatchId(card)),
                                            ),
                                          ),
                                      ],
                                      if (current.isEmpty &&
                                          focus.isEmpty &&
                                          !isSearching &&
                                          _error == null)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 40,
                                          ),
                                          child: Column(
                                            children: [
                                              Icon(
                                                Icons.mark_email_read_outlined,
                                                size: 44,
                                                color: DreamyColors.brand(
                                                  context,
                                                ),
                                              ),
                                              const SizedBox(height: 16),
                                              Text(
                                                '目前沒有待回覆的邀請',
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.titleMedium,
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                '有適合的人選或活動邀請時，阿月會整理在這裡。',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  color:
                                                      DreamyColors.textSubColor(
                                                        context,
                                                      ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ...unknown.map(
                                        (card) => _buildCard(context, card),
                                      ),
                                      if (_historyError != null)
                                        _notice(
                                          context,
                                          _historyError!,
                                          onRetry: retryHistory
                                              ? () => _refresh(
                                                  includeHistory: true,
                                                )
                                              : null,
                                        ),
                                      if (history.isNotEmpty) ...[
                                        const SizedBox(height: 12),
                                        const Divider(),
                                        TextButton(
                                          onPressed: () => setState(
                                            () => _historyExpanded =
                                                !_historyExpanded,
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  '歷史邀請（${history.length}）',
                                                ),
                                              ),
                                              Icon(
                                                _historyExpanded
                                                    ? Icons.expand_less
                                                    : Icons.expand_more,
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (_historyExpanded)
                                          ...history.map(
                                            (card) => _buildCard(context, card),
                                          ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    for (final owner in _voiceChoiceOwners.values) {
      AppVoiceVisibleChoiceRegistry.instance.unregister(owner);
    }
    _voiceChoiceOwners.clear();
    AppVoiceScopeRegistry.instance.unregister(this);
    unawaited(_voiceUpdateSubscription?.cancel());
    _poll.dispose();
    _scroll.dispose();
    AppSession.instance.removeListener(_sessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    if (widget.api == null) _api.dispose();
    super.dispose();
  }
}
