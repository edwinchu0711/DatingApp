import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_interaction.dart';
import '../services/app_voice/app_voice_surface.dart';
import 'package:dating_app/theme/app_typography.dart';
import '../navigation/app_page_route.dart';
import '../services/chat_image_prefetcher.dart';
import '../services/pair_history_controller.dart';
import '../services/pair_script/pair_script_history.dart';
import '../services/pair_script/pair_script_preferences.dart';
import '../services/visible_refresh_controller.dart';
import '../widgets/chat_composer_input.dart';
import '../services/app_session.dart';
import '../services/auth_service.dart';
import '../services/cache/room_cache_mixin.dart';
import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:appwrite/appwrite.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../services/chat_image_cache.dart';
import '../services/chat_list_cache.dart';
import '../services/chat_service.dart';
import '../services/chat_draft_repository.dart';
import '../services/voice_operational_status.dart';
import '../services/voice_message_attempts.dart';
import '../services/image_optimization_service.dart';
import '../services/matchmaking_api_service.dart';
import '../services/notification_api_service.dart';
import '../services/push_notification_service.dart';
import '../services/receiver_intervention_tracker.dart';
import '../services/receiver_feedback_cache.dart';
import '../services/risk_test_controls.dart';
import '../services/sender_cooldown_cache.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/chat_gif_content.dart';
import '../widgets/chat_image_content.dart';
import '../widgets/chat_image_picker_sheet.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/event_proposal_details.dart';
import '../widgets/intervention_widgets.dart';
import '../widgets/profile_aware_avatar.dart';
import '../widgets/report_user_sheet.dart';
import '../widgets/relationship_date_coordination_card.dart';
import 'ayue_calendar_page.dart';
import 'mediator_private_chat_page.dart';
import 'pair_script_page.dart';
import 'public_profile_page.dart';

const String kBlockedNoticeReceiverText = '系統已攔截一則可能讓你不適的訊息。';
const String kBlockedNoticeSenderText = '你的訊息因安全考量未送出。';
const String kBlockedNoticeUnknownText = '系統已攔截一則未送出的訊息。';

String blockedNoticeTextFor(ChatMessage message) {
  switch (message.blockedNoticePerspective) {
    case BlockedNoticePerspective.sender:
      return kBlockedNoticeSenderText;
    case BlockedNoticePerspective.receiver:
      return kBlockedNoticeReceiverText;
    case BlockedNoticePerspective.unknown:
      return kBlockedNoticeUnknownText;
  }
}

/// A shared-room system event, deliberately detached from either person's
/// avatar or speech-bubble alignment.
class BlockedSystemNotice extends StatelessWidget {
  final ChatMessage message;

  const BlockedSystemNotice({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final textColor = DreamyColors.textSubColor(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Center(
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.94,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: DreamyColors.surface2(context).withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: DreamyColors.textPrimaryColor(
                context,
              ).withValues(alpha: 0.1),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shield_outlined, size: 14, color: textColor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  blockedNoticeTextFor(message),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontSize: AppFontSize.small,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChatRoomPage extends StatefulWidget {
  final String currentUserId;
  final String otherUserId;
  final String otherUserName;
  final String? otherUserPhotoId;
  final int mediatorUnreadCount;
  final ChatService? chatService;
  final MatchmakingApiService? matchmakingService;
  final VoiceStatusApi? statusApi;
  final DateTime Function()? now;

  const ChatRoomPage({
    super.key,
    required this.currentUserId,
    required this.otherUserId,
    required this.otherUserName,
    this.otherUserPhotoId,
    this.mediatorUnreadCount = 0,
    this.chatService,
    this.matchmakingService,
    this.statusApi,
    this.now,
  });

  @override
  State<ChatRoomPage> createState() => _ChatRoomPageState();
}

class _ChatRoomPageState extends State<ChatRoomPage>
    with RoomCacheMixin<ChatRoomPage>, WidgetsBindingObserver {
  late final ChatService _chatService = widget.chatService ?? ChatService();
  late final MatchmakingApiService _matchmakingService =
      widget.matchmakingService ?? MatchmakingApiService();
  late final AuthService? _profileAuthService =
      widget.chatService == null && widget.matchmakingService == null
      ? AuthService()
      : null;
  late final PairHistoryController _history = PairHistoryController(
    service: _chatService,
    owner: widget.currentUserId,
    contact: widget.otherUserId,
  );
  late final ChatImagePrefetcher _imagePrefetcher = ChatImagePrefetcher(
    prefetch: (id) => ChatImageCacheService().prefetch(id),
  );
  late final VisibleRefreshController _historyPoll;
  late final VisibleRefreshController _unreadPoll;
  final int _sessionEpoch = AppSession.instance.epoch;
  bool _roomCacheReady = false;
  bool _appResumed = true;
  bool _loadingOlder = false;
  String? _olderError;
  bool _unreadInFlight = false;
  int _unreadFailures = 0;
  DateTime? _unreadRetryAfter;
  DateTime _now() => widget.now?.call() ?? DateTime.now();
  bool get _currentSession =>
      mounted &&
      AppSession.instance.epoch == _sessionEpoch &&
      AppSession.instance.userId == widget.currentUserId;

  final TextEditingController _messageController = TextEditingController();
  late final ChatDraftRepository _drafts = ChatDraftRepository();
  late final int _draftTicket = _drafts.cache.generation(widget.currentUserId);
  final Map<String, ManualChatAttempt> _manualAttempts = {};
  final Set<String> _checkingDelivery = {};
  bool _draftReady = false;
  bool _manualPreparing = false;
  String? _editingAttemptId;
  Timer? _draftTimer;
  String? _historyError;
  final ScrollController _scrollController = ScrollController();
  final FocusNode _messageFocusNode = FocusNode();
  List<ChatMessage> _messages = [];
  bool _isLoading = true;
  bool _userScrolledAway = false;
  bool _hasMediatorUnread = false;
  bool _isSendingImage = false;
  bool _isBlockingUser = false;
  bool _notificationsEnabled = true;
  bool _isUpdatingNotifications = false;
  bool _showImagePicker = false;
  RealtimeSubscription? _realtimeSubscription;
  ChatMessage? _receiverCardTarget;
  final ReceiverInterventionTracker _receiverInterventions =
      ReceiverInterventionTracker();
  final ReceiverFeedbackCache _receiverFeedbackCache = ReceiverFeedbackCache();

  String? _noticeMessage;
  bool _isNoticeError = false;
  Timer? _noticeTimer;

  // 寄件方介入狀態（指令驅動）
  InterventionDirective? _senderBannerDirective;
  final SenderCooldownController _senderCooldown = SenderCooldownController();
  final SenderCooldownCache _senderCooldownCache = SenderCooldownCache();
  bool _cooldownCacheReady = false;
  ChatSendOutcome? _lastVoiceOutcome;

  static const Duration _pairScriptHoldDuration = Duration(seconds: 3);
  static const Duration _pairScriptReplyDelay = Duration(seconds: 3);
  static const Duration _pairScriptWarningDelay = Duration(seconds: 3);

  Timer? _pairScriptHoldTimer;
  bool _pairScriptPageOpen = false;
  bool _pairScriptReplyInFlight = false;
  final Set<String> _pairScriptRevealIds = <String>{};
  PairScriptRoomState _pairScriptState = const PairScriptRoomState();
  InterventionDirective? _pairScriptBannerDirective;
  final SenderCooldownController _pairScriptCooldown =
      SenderCooldownController();
  DateTime? _pairScriptBlockedUntil;

  // 收件方介入狀態（指令驅動）
  // 初次載入只建立歷史基線；停留期間才顯示新收到的 receiver directive。
  // 同段對話、同 action 的前端節流：display_throttle_seconds 內不重複顯示同級介入。
  // 後端已做節流（suppressed），這裡作為降級保護，防止 cache 重放或 suppressed 漏網。
  final Map<String, DateTime> _lastInterventionShownAt = {};

  void _showInlineNotice(String message, {bool isError = false}) {
    _noticeTimer?.cancel();
    setState(() {
      _noticeMessage = message;
      _isNoticeError = isError;
    });
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() {
          _noticeMessage = null;
        });
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppSession.instance.addListener(_syncVisibility);
    _appResumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _startPolling();
    _startMediatorUnreadPolling();
    unawaited(_activatePairChat());
    unawaited(_loadNotificationPreference());
    _hasMediatorUnread = widget.mediatorUnreadCount > 0;
    _pairScriptCooldown.addListener(_handlePairScriptCooldownChanged);
    unawaited(_loadPairScriptState());
    _scrollController.addListener(_onScrollChanged);
    _messageController.addListener(_queueDraftSave);
    _openCachedConversation();
    final cachedCooldown = _senderCooldownCache.peekRemaining(
      widget.currentUserId,
      _conversationId,
    );
    if (cachedCooldown > 0) {
      _senderCooldown.start(cachedCooldown);
      _cooldownCacheReady = true;
    }
    unawaited(_restoreCachedCooldownThenSync());
    unawaited(_restoreManualDraft());
  }

  Future<void> _restoreManualDraft() async {
    final snapshot = await _drafts.load(
      widget.currentUserId,
      widget.otherUserId,
    );
    if (!_currentSession) return;
    setState(() {
      _manualAttempts.addEntries(
        snapshot.attempts.map((a) => MapEntry(a.id, a)),
      );
      _draftReady = true;
      if (_messageController.text.isEmpty) {
        _messageController.text = snapshot.text.isNotEmpty
            ? snapshot.text
            : snapshot.attempts.isEmpty
            ? ''
            : snapshot.attempts.last.text;
        _editingAttemptId = snapshot.attempts.lastOrNull?.id;
      }
    });
    if (snapshot.attempts.isEmpty) await _restoreVoiceDraft();
  }

  void _queueDraftSave() {
    if (!_draftReady || !_currentSession) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 200), _saveDraft);
  }

  Future<void> _saveDraft() {
    _draftTimer?.cancel();
    if (!_draftReady || AppSession.instance.epoch != _sessionEpoch) {
      return Future.value();
    }
    return _drafts.save(
      widget.currentUserId,
      widget.otherUserId,
      ChatDraftSnapshot(
        text: _messageController.text,
        attempts: _manualAttempts.values.toList(),
      ),
      ticket: _draftTicket,
    );
  }

  Future<void> _restoreVoiceDraft() async {
    final draft = await VoiceMessageAttempts.instance.last(
      widget.currentUserId,
      widget.otherUserId,
    );
    if (!mounted ||
        !_currentSession ||
        _messageController.text.isNotEmpty ||
        draft['state'] == 'delivered') {
      return;
    }
    final text = draft['text']?.toString() ?? '';
    if (text.isNotEmpty) _messageController.text = text;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _syncVisibility();
  }

  void _syncVisibility() {
    if (!mounted) return;
    final visible =
        _currentSession &&
        _roomCacheReady &&
        _appResumed &&
        !AppSession.instance.readOnly &&
        ModalRoute.of(context)?.isCurrent != false;
    _historyPoll.setVisible(visible);
    _unreadPoll.setVisible(visible);
    _imagePrefetcher.setVisible(visible);
  }

  @override
  Map<String, dynamic>? exportRoomSnapshot() => _isLoading
      ? null
      : {
          'messages': _messages.reversed
              .where(
                (m) =>
                    !m.isPending &&
                    !m.isFailed &&
                    m.metadata['pair_script'] != true,
              )
              .map(
                (m) => <String, dynamic>{
                  'message_id': m.id,
                  'sender_id': m.senderId,
                  'room_id': m.roomId,
                  'content': m.content,
                  'timestamp': m.timestamp.millisecondsSinceEpoch / 1000,
                  'message_type': m.messageType,
                  'metadata': m.metadata,
                  'risk_level': m.riskLevel,
                },
              )
              .toList(),
        };
  @override
  void applyRoomSnapshot(Map<String, dynamic> snapshot) {
    final snapshotMessages = (snapshot['messages'] as List? ?? [])
        .whereType<Map>()
        .map(
          (m) => ChatMessage.fromApiJson(
            Map<String, dynamic>.from(m),
            currentUserId: widget.currentUserId,
            contactId: widget.otherUserId,
          ),
        )
        .toList()
        .reversed
        .toList();
    _messages = _mergePairScriptMessagesInto(snapshotMessages);
    _isLoading = false;
    // Cached history is display-only. Only the first authoritative server
    // response may establish the safety-card baseline; otherwise a stale room
    // snapshot makes old interventions look newly arrived on the first poll.
  }

  @override
  Future<void> refreshCachedRoom() => _loadMessages();
  Future<void> _openCachedConversation() async {
    final localState = await _receiverFeedbackCache.loadState(
      widget.currentUserId,
      _conversationId,
    );
    _receiverInterventions.markSeenAll(localState.feedbackByMessage.keys);
    _receiverInterventions.restoreLastPromptedAt(localState.lastPromptedAt);
    await bindRoomCache(widget.currentUserId, 'pair:$_conversationId');
    if (!_currentSession) return;
    _roomCacheReady = true;
    if (AppSession.instance.readOnly) setState(() => _isLoading = false);
    _syncVisibility();
  }

  String get _conversationId =>
      _chatService.getRoomId(widget.currentUserId, widget.otherUserId);

  bool get _isPairScriptRoom => widget.otherUserId == kPairScriptTargetUserId;

  bool get _pairScriptActive =>
      _isPairScriptRoom &&
      _pairScriptState.hasScript &&
      !_pairScriptState.isFinished;

  bool get _pairScriptComposeEnabled => roomActionsEnabled || _pairScriptActive;

  String get _pairRoomKey => PairScriptPreferences.roomKey(
    userId: widget.currentUserId,
    otherUserId: widget.otherUserId,
  );

  Future<void> _activatePairChat() {
    return PushNotificationService.instance.activateChat(
      userId: widget.currentUserId,
      surface: NotificationSurface.pair,
      conversationId: _conversationId,
      otherUserId: widget.otherUserId,
    );
  }

  Future<void> _loadNotificationPreference() async {
    final preferences = await PushNotificationService.instance
        .loadPreferences();
    if (!context.mounted) return;
    setState(() {
      _notificationsEnabled = preferences.enabledFor(
        NotificationSurface.pair,
        targetId: widget.otherUserId,
      );
    });
    await _activatePairChat();
  }

  Future<void> _toggleNotifications() async {
    if (_isUpdatingNotifications) return;
    setState(() => _isUpdatingNotifications = true);
    try {
      final next = !_notificationsEnabled;
      final preferences = await PushNotificationService.instance.setPreference(
        scope: 'peer',
        enabled: next,
        targetId: widget.otherUserId,
      );
      if (!mounted) return;
      setState(() {
        _notificationsEnabled = preferences.enabledFor(
          NotificationSurface.pair,
          targetId: widget.otherUserId,
        );
      });
      _showInlineNotice(next ? '已開啟這位使用者的通知。' : '已關閉這位使用者的通知。');
    } catch (e) {
      if (mounted) _showInlineNotice('通知設定更新失敗，請稍後再試。', isError: true);
    } finally {
      if (mounted) setState(() => _isUpdatingNotifications = false);
    }
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final current = _scrollController.offset;
    if (_history.hasMore &&
        !_loadingOlder &&
        _olderError == null &&
        current >= _scrollController.position.maxScrollExtent - 160) {
      unawaited(_loadOlderMessages());
    }
    if (current > 40) {
      _userScrolledAway = true;
    } else if (_userScrolledAway && current < 10) {
      _userScrolledAway = false;
    }
  }

  ChatMessage? _nextReceiverCandidate() {
    return _receiverInterventions.ingest(
      _messages,
      otherUserId: widget.otherUserId,
    );
  }

  Future<void> _syncReceiverFeedbackState(List<ChatMessage> messages) async {
    final candidateIds = <String>{
      for (final message in messages)
        if (message.triggeredByMsgId.isNotEmpty &&
            message.receiverDirective != null &&
            !message.receiverDirective!.suppressed &&
            message.receiverDirective!.action != 'show_ambient_icon' &&
            !_receiverInterventions.hasSeen(message.triggeredByMsgId))
          message.triggeredByMsgId,
    };
    if (candidateIds.isEmpty) return;
    try {
      final statuses = await _chatService.getReceiverFeedbackStatuses(
        currentUserId: widget.currentUserId,
        contactId: widget.otherUserId,
        triggeredByMessageIds: candidateIds,
      );
      _receiverInterventions.markSeenAll(statuses.keys);
      await _receiverFeedbackCache.merge(
        widget.currentUserId,
        _conversationId,
        statuses,
      );
    } catch (error) {
      // Feedback reconciliation must not block genuinely new safety guidance.
      debugPrint('Failed to sync receiver feedback state: $error');
    }
  }

  bool _passesReceiverThrottle(InterventionDirective directive) {
    final window = directive.displayThrottleSeconds;
    if (window <= 0) return true;
    final lastShown = _lastInterventionShownAt[directive.action];
    return lastShown == null ||
        DateTime.now().difference(lastShown).inSeconds >= window;
  }

  void _dismissReceiverCard() {
    final target = _receiverCardTarget;
    if (target != null) {
      _receiverInterventions.markSeen(target.triggeredByMsgId);
    }
    setState(() {
      _receiverCardTarget = null;
    });
  }

  Future<void> _submitReceiverFeedback(String choice) async {
    final target = _receiverCardTarget;
    if (target == null) return;
    final interventionId = target.triggeredByMsgId;
    try {
      await _chatService.submitFeedback(
        triggeredByMsgId: interventionId,
        role: 'receiver',
        feedback: choice,
      );
      _receiverInterventions.markSeen(interventionId);
      await _receiverFeedbackCache.merge(
        widget.currentUserId,
        _conversationId,
        <String, String>{interventionId: choice},
      );
    } catch (e) {
      debugPrint('Failed to submit feedback: $e');
      if (mounted) {
        _showInlineNotice('回覆送出失敗，請稍後再試。', isError: true);
      }
      rethrow;
    }
  }

  Future<void> _submitReceiverReport(String text) async {
    final target = _receiverCardTarget;
    if (target == null || text.trim().isEmpty) return;
    try {
      await _chatService.submitReceiverReport(
        triggeredByMsgId: target.triggeredByMsgId,
        receiverId: widget.currentUserId,
        reportText: text,
      );
      _receiverInterventions.markSeen(target.triggeredByMsgId);
      _showInlineNotice('已收到你的回饋，謝謝你讓我們更安全。');
    } catch (e) {
      debugPrint('Failed to submit report: $e');
      _showInlineNotice('送出失敗，請稍後再試。', isError: true);
      // 讓卡片知道這次沒送出去：ReceiverSafetyCard 依此保留卡片與已輸入的文字。
      rethrow;
    }
  }

  Future<void> _restoreCachedCooldownThenSync() async {
    final cached = await _senderCooldownCache.remaining(
      widget.currentUserId,
      _conversationId,
    );
    if (!mounted) return;
    setState(() => _cooldownCacheReady = true);
    if (cached > 0) {
      if (_showImagePicker) setState(() => _showImagePicker = false);
      _senderCooldown.start(cached);
    }
    await _loadRiskState();
  }

  Future<void> _loadRiskState() async {
    try {
      final conversationId = _chatService.getRoomId(
        widget.currentUserId,
        widget.otherUserId,
      );
      final snapshot = await _chatService.getRiskState(
        conversationId: conversationId,
        userId: widget.currentUserId,
      );
      if (!mounted) return;
      if (!snapshot.known) return;
      final skippedForTesting = await RiskTestControls.isCooldownSkipped(
        userId: widget.currentUserId,
        conversationId: conversationId,
        remainingSeconds: snapshot.remainingCooldown,
      );
      if (!mounted) return;
      if (skippedForTesting) {
        await _senderCooldownCache.clear(widget.currentUserId, conversationId);
        _senderCooldown.stop();
        return;
      }
      if (snapshot.cooldown != null) {
        // Versioned authority replaces old device-clock estimates, including
        // an explicit clear. Unknown snapshots returned above never unlock.
        final seconds = snapshot.cooldown!.remainingSeconds;
        await _senderCooldownCache.remember(
          widget.currentUserId,
          conversationId,
          seconds,
        );
        if (!mounted) return;
        if (_showImagePicker && seconds > 0) {
          setState(() => _showImagePicker = false);
        }
        _senderCooldown.start(seconds);
        return;
      }
      final effective = await _senderCooldownCache.mergeServerRemaining(
        widget.currentUserId,
        conversationId,
        snapshot.remainingCooldown,
      );
      if (!mounted) return;
      if (_showImagePicker && effective > 0) {
        setState(() => _showImagePicker = false);
      }
      _senderCooldown.start(effective);
    } catch (e) {
      debugPrint('Failed to restore risk state: $e');
    }
  }

  void _handlePairScriptCooldownChanged() {
    if (!_isPairScriptRoom) return;
    if (_pairScriptCooldown.isCooling || _pairScriptBlockedUntil == null) {
      return;
    }
    _pairScriptBlockedUntil = null;
    unawaited(PairScriptPreferences.instance.clearBlockedUntil(_pairRoomKey));
    if (mounted) setState(() {});
  }

  Future<void> _loadPairScriptState() async {
    if (!_isPairScriptRoom) return;
    final preferences = PairScriptPreferences.instance;
    await preferences.load();
    await PairScriptHistory.instance.load();
    if (!mounted || !_currentSession) return;
    final state = preferences.stateFor(_pairRoomKey);
    final remaining = state.remainingBlockSeconds;
    if (remaining > 0) {
      _pairScriptBlockedUntil = state.blockedUntil;
      _pairScriptCooldown.start(remaining);
    } else {
      _pairScriptBlockedUntil = null;
      if (state.blockedUntil != null) {
        await preferences.clearBlockedUntil(_pairRoomKey);
      }
      _pairScriptCooldown.stop();
    }
    if (!mounted) return;
    setState(() {
      _pairScriptState = state;
      if (!state.enabled || !state.hasScript || state.isFinished) {
        _pairScriptBannerDirective = null;
      }
      _messages = _mergePairScriptMessagesInto(_messages);
    });
  }

  List<ChatMessage> _mergePairScriptMessagesInto(List<ChatMessage> base) {
    if (!_isPairScriptRoom) return base;
    final pending = _pairScriptReplyInFlight
        ? <String, ChatMessage>{
            for (final message in _messages)
              if (message.metadata['pair_script'] == true) message.id: message,
          }
        : const <String, ChatMessage>{};
    final merged = <String, ChatMessage>{
      for (final message in base)
        if (message.metadata['pair_script'] != true) message.id: message,
    };
    for (final record in PairScriptHistory.instance.recordsFor(_pairRoomKey)) {
      final sentAt = DateTime.fromMillisecondsSinceEpoch(
        (record.timestamp * 1000).round(),
      );
      final userMessage = ChatMessage(
        id: 'pair-script:${record.id}:me',
        senderId: widget.currentUserId,
        receiverId: widget.otherUserId,
        roomId: _conversationId,
        content: record.userText,
        timestamp: sentAt,
        metadata: <String, dynamic>{
          'pair_script': true,
          'step_index': record.stepIndex,
        },
      );
      merged[userMessage.id] = userMessage;
      if (record.replyText.trim().isNotEmpty) {
        final replyMessage = ChatMessage(
          id: 'pair-script:${record.id}:reply',
          senderId: widget.otherUserId,
          receiverId: widget.currentUserId,
          roomId: _conversationId,
          content: record.replyText,
          timestamp: sentAt.add(const Duration(milliseconds: 1)),
          metadata: <String, dynamic>{
            'pair_script': true,
            'step_index': record.stepIndex,
          },
        );
        merged[replyMessage.id] = replyMessage;
      }
    }
    for (final message in pending.values) {
      merged[message.id] = message;
    }
    final result = merged.values.toList();
    result.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return result;
  }

  void _startPairScriptHold() {
    if (!_isPairScriptRoom) return;
    _pairScriptHoldTimer?.cancel();
    _pairScriptHoldTimer = Timer(_pairScriptHoldDuration, () {
      _pairScriptHoldTimer = null;
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      unawaited(_openPairScriptPage());
    });
  }

  void _cancelPairScriptHold() {
    _pairScriptHoldTimer?.cancel();
    _pairScriptHoldTimer = null;
  }

  Future<void> _openPairScriptPage() async {
    if (_pairScriptPageOpen || !_isPairScriptRoom) return;
    _pairScriptPageOpen = true;
    try {
      final cleared = await Navigator.of(context).push<bool>(
        _dreamRoute<bool>(
          PairScriptPage(
            currentUserId: widget.currentUserId,
            otherUserId: widget.otherUserId,
            otherUserName: widget.otherUserName,
            roomId: _conversationId,
            clearServerHistory: () => _chatService.clearMessages(
              currentUserId: widget.currentUserId,
              contactId: widget.otherUserId,
            ),
          ),
        ),
      );
      if (!mounted) return;
      if (cleared == true) {
        setState(() => _messages = <ChatMessage>[]);
      }
      await _loadPairScriptState();
      if (!AppSession.instance.readOnly) unawaited(_loadMessages());
    } finally {
      _pairScriptPageOpen = false;
    }
  }

  Future<bool?> _trySendPairScriptMessage({required String text}) async {
    if (!_currentSession ||
        !_isPairScriptRoom ||
        !_pairScriptState.enabled ||
        _pairScriptState.isFinished) {
      return null;
    }
    if (!_draftReady) return false;
    if (_pairScriptReplyInFlight) return false;
    if (_pairScriptCooldown.isCooling) {
      _showInlineNotice('冷卻中，請稍後再送出。');
      return false;
    }
    final step = _pairScriptState.nextStep;
    if (step == null) return null;
    final content = text.trim();
    if (content.isEmpty) return false;
    if (_messageController.text.trim() == content) _messageController.clear();
    await _saveDraft();
    final recordId =
        '${DateTime.now().microsecondsSinceEpoch}-${_pairScriptState.progress}';
    final timestamp = _now().millisecondsSinceEpoch / 1000;
    final sentAt = DateTime.fromMillisecondsSinceEpoch(
      (timestamp * 1000).round(),
    );
    final userMessage = ChatMessage(
      id: 'pair-script:$recordId:me',
      senderId: widget.currentUserId,
      receiverId: widget.otherUserId,
      roomId: _conversationId,
      content: content,
      timestamp: sentAt,
      metadata: <String, dynamic>{
        'pair_script': true,
        'step_index': _pairScriptState.progress,
      },
    );
    setState(() {
      _pairScriptBannerDirective = null;
      _pairScriptReplyInFlight = true;
      _pairScriptRevealIds.add(userMessage.id);
      _messages.removeWhere((message) => message.id == userMessage.id);
      _messages.insert(0, userMessage);
      _messages.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      _userScrolledAway = false;
    });
    _scrollToBottomIfNear();
    try {
      final hasReply = step.hasReply;
      if (hasReply) {
        await Future<void>.delayed(_pairScriptReplyDelay);
        if (!mounted || !_currentSession) return false;
      }
      final replyMessage = hasReply
          ? ChatMessage(
              id: 'pair-script:$recordId:reply',
              senderId: widget.otherUserId,
              receiverId: widget.currentUserId,
              roomId: _conversationId,
              content: step.replyText,
              timestamp: sentAt.add(const Duration(milliseconds: 1)),
              metadata: <String, dynamic>{
                'pair_script': true,
                'step_index': _pairScriptState.progress,
              },
            )
          : null;
      if (!mounted || !_currentSession) return false;
      await PairScriptHistory.instance.append(
        PairScriptHistoryRecord(
          id: recordId,
          userText: content,
          replyText: step.replyText,
          warningLevel: step.warningLevel,
          warningText: step.warningText,
          blockSeconds: step.effectiveBlockSeconds,
          blockText: step.blockText,
          stepIndex: _pairScriptState.progress,
          timestamp: timestamp,
        ),
        roomKeyValue: _pairRoomKey,
      );
      await PairScriptPreferences.instance.advanceProgress(_pairRoomKey);
      final nextState = PairScriptPreferences.instance.stateFor(_pairRoomKey);
      if (!mounted) return false;
      setState(() {
        if (replyMessage != null) {
          _pairScriptRevealIds.add(replyMessage.id);
          _messages.removeWhere((message) => message.id == replyMessage.id);
          _messages.insert(0, replyMessage);
          _messages.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        }
        _pairScriptState = nextState;
      });
      _scrollToBottomIfNear();
      if (step.showsWarningBanner || step.showsBlockingModal) {
        await Future<void>.delayed(_pairScriptWarningDelay);
        if (!mounted || !_currentSession) return false;
      }
      await _presentPairScriptEvent(step);
      return true;
    } catch (error) {
      debugPrint('Pair script send failed: $error');
      if (mounted) {
        setState(() {
          _messages.removeWhere((message) => message.id == userMessage.id);
        });
        _showInlineNotice('腳本訊息失敗，請再試一次。', isError: true);
      }
      return false;
    } finally {
      if (mounted && _pairScriptReplyInFlight) {
        setState(() => _pairScriptReplyInFlight = false);
      }
    }
  }

  Future<void> _presentPairScriptEvent(PairScriptStep step) async {
    if (!mounted) return;
    if (step.showsWarningBanner) {
      final directive = InterventionDirective(
        action: 'show_reflection_banner',
        body: step.effectiveWarningText,
        primaryRiskType: 'any',
        mascot: 'warning_sign',
        targetUserId: widget.currentUserId,
      );
      setState(() => _pairScriptBannerDirective = directive);
      if (step.effectiveBlockSeconds > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    if (!mounted) return;
    if (step.warningLevel == PairScriptWarningLevel.restricted) {
      await _showPairScriptBlockingModal(
        action: 'show_modal_warning',
        title: kPairScriptRestrictedTitle,
        body: step.effectiveWarningText,
        mascot: 'danger',
        seconds: kPairScriptDefaultBlockSeconds,
      );
      return;
    }
    if (step.effectiveBlockSeconds > 0) {
      await _showPairScriptBlockingModal(
        action: 'block_message',
        title: kPairScriptBlockedTitle,
        body: step.effectiveBlockText,
        mascot: null,
        seconds: step.effectiveBlockSeconds,
      );
    }
  }

  Future<void> _showPairScriptBlockingModal({
    required String action,
    required String title,
    required String body,
    required String? mascot,
    required int seconds,
  }) async {
    if (!mounted) return;
    if (_showImagePicker) setState(() => _showImagePicker = false);
    final blockedUntil = _now().add(Duration(seconds: seconds));
    _pairScriptBlockedUntil = blockedUntil;
    _pairScriptCooldown.start(seconds);
    await PairScriptPreferences.instance.setBlockedUntil(
      _pairRoomKey,
      blockedUntil,
    );
    if (!mounted) return;
    final directive = InterventionDirective(
      action: action,
      title: title,
      body: body,
      primaryRiskType: 'any',
      mascot: mascot,
      cooldownSeconds: seconds,
      requireAcknowledgment: true,
      allowReportText: true,
      targetUserId: widget.currentUserId,
    );
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SenderInterventionModal(
        directive: directive,
        onSubmitAppeal: (_) async {},
      ),
    );
  }

  Future<void> _handleReceiverAction(InterventionActionOption option) async {
    switch (option.action) {
      case 'dismiss':
        _dismissReceiverCard();
        return;
      case 'leave_conversation':
        _dismissReceiverCard();
        if (mounted) Navigator.of(context).pop();
        return;
      case 'block_user':
        await _blockOtherUser(source: 'intervention');
        return;
      case 'report_user':
        await _reportOtherUser(
          triggeredByMsgId: _receiverCardTarget?.triggeredByMsgId,
        );
        return;
    }
  }

  Future<void> _blockOtherUser({String source = 'manual'}) async {
    if (_isBlockingUser) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('封鎖這位使用者？'),
        content: const Text('封鎖後雙方都無法傳送訊息，對方也不會出現在聯絡人與新配對中。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('確認封鎖'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isBlockingUser = true);
    try {
      await _chatService.blockUser(
        blockerId: widget.currentUserId,
        blockedId: widget.otherUserId,
        conversationId: _chatService.getRoomId(
          widget.currentUserId,
          widget.otherUserId,
        ),
        source: source,
      );
      try {
        await ChatListCacheService().removeContact(
          widget.currentUserId,
          widget.otherUserId,
        );
      } catch (cacheError) {
        // The server block is authoritative. A cache cleanup failure must not
        // make the UI claim that the already-applied block failed.
        debugPrint('Failed to remove blocked contact from cache: $cacheError');
      }
      if (!mounted) return;
      setState(() {
        _messages = <ChatMessage>[];
        _receiverCardTarget = null;
      });
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('Failed to block user: $e');
      if (mounted) {
        setState(() => _isBlockingUser = false);
        _showInlineNotice('目前無法完成封鎖，請稍後再試。', isError: true);
      }
    }
  }

  Future<void> _reportOtherUser({String? triggeredByMsgId}) async {
    final draft = await showUserReportSheet(context);
    if (draft == null || !mounted) return;
    try {
      await _chatService.reportUser(
        reporterId: widget.currentUserId,
        reportedId: widget.otherUserId,
        conversationId: _chatService.getRoomId(
          widget.currentUserId,
          widget.otherUserId,
        ),
        reasonCategory: draft.reasonCategory,
        detailText: draft.detailText,
        triggeredByMsgId: triggeredByMsgId,
      );
      if (!mounted) return;
      if (triggeredByMsgId != null && triggeredByMsgId.isNotEmpty) {
        _receiverInterventions.markSeen(triggeredByMsgId);
        setState(() => _receiverCardTarget = null);
      }
      _showInlineNotice('檢舉已送出，將交由人工審核。');
    } catch (e) {
      debugPrint('Failed to report user: $e');
      if (mounted) {
        _showInlineNotice('檢舉送出失敗，請稍後再試。', isError: true);
      }
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _userScrolledAway = true;
    }
    return false;
  }

  void _scrollToBottomIfNear() {
    if (!_scrollController.hasClients) return;
    if (_userScrolledAway) return;
    final current = _scrollController.offset;
    if (current < 200) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  bool _historyInFlight = false;
  Future<void> _loadMessages() async {
    if (_historyInFlight ||
        !_currentSession ||
        !_roomCacheReady ||
        !_historyPoll.isVisible ||
        AppSession.instance.readOnly) {
      return;
    }
    _historyInFlight = true;
    final restoreScroll = preserveChatScroll(_scrollController, reverse: true);
    try {
      final messages = await _history.refresh();
      if (!_currentSession) return;
      final push = PushNotificationService.instance;
      if (push.isExactChatActive(NotificationSurface.pair, _conversationId)) {
        unawaited(
          push.markRead(
            userId: widget.currentUserId,
            surface: NotificationSurface.pair,
            conversationId: _conversationId,
          ),
        );
      }
      if (!roomActionsEnabled) setState(markRoomSynced);
      final serverReconciled = reconcileChatMessages(_messages, messages);
      final firstLiveHistory = !_receiverInterventions.historySeeded;
      if (firstLiveHistory) {
        _receiverInterventions.ingest(
          serverReconciled,
          otherUserId: widget.otherUserId,
        );
      }
      final reconciled = _mergePairScriptMessagesInto(serverReconciled);
      final changed =
          _isLoading ||
          _historyError != null ||
          !_sameMessages(_messages, reconciled);
      if (!changed) return;
      final previousById = {
        for (final message in _messages) message.id: message,
      };
      final dateChanged =
          !firstLiveHistory &&
          reconciled.any((message) {
            if (message.messageType != 'mediator_card' ||
                message.metadata['coordination_id'] == null) {
              return false;
            }
            final previous = previousById[message.id];
            return previous == null || !_sameMessages([previous], [message]);
          });
      unawaited(_prefetchRemoteImages(serverReconciled));
      setState(() {
        _messages = reconciled;
        _isLoading = false;
        _historyError = null;
      });
      await _syncReceiverFeedbackState(serverReconciled);
      if (!mounted) return;
      final candidate = firstLiveHistory ? null : _nextReceiverCandidate();
      if (candidate != null) {
        final d = candidate.receiverDirective!;
        if (_passesReceiverThrottle(d)) {
          _receiverInterventions.markPrompted(candidate);
          setState(() {
            _receiverCardTarget = candidate;
            _lastInterventionShownAt[d.action] = DateTime.now();
          });
          unawaited(
            _receiverFeedbackCache.markPromptShown(
              widget.currentUserId,
              _conversationId,
              candidate.timestamp,
            ),
          );
        }
      }
      if (dateChanged) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;
          _userScrolledAway = false;
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        });
      } else {
        restoreScroll();
        _scrollToBottomIfNear();
      }
    } catch (e) {
      debugPrint('Error loading messages: $e');
      if (_currentSession) {
        setState(() {
          _isLoading = false;
          _historyError = _messages.isEmpty
              ? '目前無法讀取對話，請再試一次。'
              : '更新失敗，暫時顯示上次的對話。';
        });
      }
    } finally {
      _historyInFlight = false;
    }
  }

  Future<void> _loadOlderMessages() async {
    if (_historyInFlight ||
        !_currentSession ||
        !_historyPoll.isVisible ||
        !_history.hasMore) {
      return;
    }
    _historyInFlight = true;
    setState(() {
      _loadingOlder = true;
      _olderError = null;
    });
    final previousIds = _messages.map((m) => m.id).toSet();
    try {
      final messages = await _history.loadOlder();
      if (!_currentSession) return;
      // Older pages are historical context, never fresh safety interventions.
      _receiverInterventions.markSeenAll(
        messages
            .where((m) => !previousIds.contains(m.id))
            .map((m) => m.triggeredByMsgId),
      );
      setState(() {
        _messages = _mergePairScriptMessagesInto(
          reconcileChatMessages(_messages, messages),
        );
      });
      // A reversed list appends older rows at its far end: its pixel offset
      // stays unchanged. No jump by maxScrollExtent (that would skip history).
    } catch (_) {
      if (_currentSession) setState(() => _olderError = '較早的訊息讀取失敗');
    } finally {
      _historyInFlight = false;
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _prefetchRemoteImages(List<ChatMessage> messages) async {
    _imagePrefetcher.schedule(
      messages
          .map((message) => message.media?.appwriteFileId)
          .whereType<String>()
          .where((id) => id.isNotEmpty)
          .take(12),
    );
  }

  void _startPolling() {
    _historyPoll = VisibleRefreshController(
      interval: const Duration(seconds: 3),
      onRefresh: _loadMessages,
    );
  }

  void _startMediatorUnreadPolling() {
    _unreadPoll = VisibleRefreshController(
      interval: const Duration(seconds: 5),
      onRefresh: _refreshMediatorUnread,
    );
  }

  Future<void> _refreshMediatorUnread() async {
    if (_unreadInFlight ||
        !_currentSession ||
        !_unreadPoll.isVisible ||
        (_unreadRetryAfter != null && _now().isBefore(_unreadRetryAfter!))) {
      return;
    }
    _unreadInFlight = true;
    try {
      final unreadCount = await _matchmakingService.getMediatorUnreadCount(
        widget.currentUserId,
        widget.otherUserId,
      );
      if (!_currentSession) return;
      _unreadFailures = 0;
      _unreadRetryAfter = null;
      final hasUnread = unreadCount > 0;
      if (hasUnread != _hasMediatorUnread) {
        setState(() => _hasMediatorUnread = hasUnread);
      }
    } catch (error) {
      _unreadFailures = (_unreadFailures + 1).clamp(1, 4);
      _unreadRetryAfter = _now().add(
        Duration(seconds: (5 * (1 << _unreadFailures)).clamp(10, 60)),
      );
      debugPrint('Failed to refresh mediator unread: $error');
    } finally {
      _unreadInFlight = false;
    }
  }

  Widget _buildOlderHistoryControl() => Center(
    child: _loadingOlder
        ? const Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        : TextButton(
            onPressed: _loadOlderMessages,
            child: Text(_olderError == null ? '載入較早的訊息' : '$_olderError，重試'),
          ),
  );

  String _normalizeVoiceContact(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？、「」『』]'), '');

  Future<AppVoiceActionResult> _executeVoiceAction(
    AppVoiceAction action,
    AppVoiceTarget? target,
  ) async {
    final recipientName = widget.otherUserName;
    if (action.intent != 'chat.request_send') {
      return const AppVoiceActionResult.failure(
        '目前聊天室不支援這個語音操作。',
        errorCode: 'unsupported',
      );
    }
    if (target != null && target.localId != widget.otherUserId) {
      return const AppVoiceActionResult.failure(
        '聊天對象已變更，訊息沒有送出。',
        errorCode: 'stale_target',
      );
    }
    final spokenName = action.arguments['contact_name']?.toString() ?? '';
    final spokenTarget = _normalizeVoiceContact(spokenName);
    final currentTarget = _normalizeVoiceContact(widget.otherUserName);
    if (spokenTarget.isNotEmpty &&
        spokenTarget != currentTarget &&
        !spokenTarget.contains(currentTarget) &&
        !currentTarget.contains(spokenTarget)) {
      return AppVoiceActionResult.failure(
        '目前是與 ${widget.otherUserName} 的聊天室，訊息沒有送出。',
        errorCode: 'stale_target',
      );
    }
    final content = action.arguments['message']?.toString().trim() ?? '';
    if (content.isEmpty) {
      return const AppVoiceActionResult.failure('要傳送的訊息是空的。');
    }

    final interaction = AppVoiceInteractionController.instance;
    if (interaction.animationsEnabled) {
      await interaction.waitForAnchor('voice.chat.composer');
      final typed = await interaction.typeRegisteredText(
        const <String>['voice.chat.composer'],
        content,
        tapFirst: true,
      );
      if (!typed) {
        _messageController.value = TextEditingValue(
          text: content,
          selection: TextSelection.collapsed(offset: content.length),
        );
      }
    } else {
      _messageController.value = TextEditingValue(
        text: content,
        selection: TextSelection.collapsed(offset: content.length),
      );
    }
    await interaction.animateTap(anchorIds: const <String>['voice.chat.send']);
    if (!mounted) {
      return const AppVoiceActionResult.failure('聊天室已關閉，訊息沒有送出。');
    }
    _lastVoiceOutcome = null;
    final sent = await _sendMessage(voice: true);
    if (sent && mounted && ModalRoute.of(context)?.isCurrent != false) {
      interaction.clearRegisteredText(const <String>['voice.chat.composer']);
    }
    final outcome = _lastVoiceOutcome;
    if (outcome != null) {
      return AppVoiceActionResult(
        outcome.sent,
        '$recipientName：${outcome.message}',
        errorCode: outcome.errorCode,
        data: outcome.data,
      );
    }
    return sent
        ? AppVoiceActionResult.success('訊息已傳送給${widget.otherUserName}。')
        : const AppVoiceActionResult.failure(
            '訊息因安全檢查或網路問題沒有送出。',
            errorCode: 'send_failed',
          );
  }

  Future<bool> _sendManualMessage({ManualChatAttempt? retry}) async {
    if (!_draftReady || _manualPreparing) return false;
    final text = retry?.text ?? _messageController.text.trim();
    if (text.isEmpty) return false;
    if (retry == null) {
      final scriptResult = await _trySendPairScriptMessage(text: text);
      if (scriptResult != null) return scriptResult;
    } else if (_pairScriptActive) {
      return false;
    }
    if (_pairScriptCooldown.isCooling) return false;
    if (!roomActionsEnabled || _senderCooldown.isCooling) return false;
    final previous = _manualAttempts.values
        .where((a) => a.text == text)
        .lastOrNull;
    if (previous?.delivery == ManualChatDelivery.unknown) {
      await _confirmManualDelivery(previous!);
      return false;
    }
    if (previous?.delivery == ManualChatDelivery.sending) return false;
    if (previous?.delivery == ManualChatDelivery.blocked) {
      _showInlineNotice('這段內容未通過安全檢查，請調整文字後再送出。', isError: true);
      return false;
    }
    setState(() => _manualPreparing = true);
    try {
      // Preserve the existing receipt reconciliation for a voice draft that the
      // user chooses to send with the keyboard.
      final voiceDraft = await VoiceMessageAttempts.instance.last(
        widget.currentUserId,
        widget.otherUserId,
      );
      if (!_currentSession) return false;
      if (voiceDraft['state'] == 'unknown' && voiceDraft['text'] == text) {
        if (_messageController.text.trim() != text) return false;
        return _sendMessage(voice: true);
      }
      final local = ChatMessage.local(
        senderId: widget.currentUserId,
        receiverId: widget.otherUserId,
        roomId: _conversationId,
        content: text,
        id: previous?.id,
      ).copyWith(isPending: true);
      final attempt = ManualChatAttempt(
        id: local.id,
        text: text,
        createdAt: previous?.createdAt ?? local.timestamp,
        delivery: ManualChatDelivery.sending,
      );
      setState(() {
        final edited = _manualAttempts[_editingAttemptId];
        if (edited != null &&
            edited.text != text &&
            edited.delivery != ManualChatDelivery.unknown &&
            edited.delivery != ManualChatDelivery.sending) {
          _manualAttempts.remove(edited.id);
          _messages.removeWhere((m) => m.id == edited.id);
        }
        _editingAttemptId = null;
        _manualAttempts[attempt.id] = attempt;
        _messages.removeWhere((m) => m.id == attempt.id);
        _messages.insert(0, local);
        _userScrolledAway = false;
      });
      if (_messageController.text.trim() == text) _messageController.clear();
      await _saveDraft();
      if (!_currentSession) return false;
      _scrollToBottomIfNear();
      try {
        final result = await _chatService.sendMessage(
          senderId: widget.currentUserId,
          receiverId: widget.otherUserId,
          content: text,
          clientMessageId: attempt.id,
        );
        if (!_currentSession) return !result.isFailed;
        final directive = result.senderReceipt?.senderDirective;
        if (result.isFailed) {
          final blocked =
              result.riskLevel != 'unavailable' ||
              result.riskDelivery == 'blocked';
          _retainManualAttempt(
            attempt,
            blocked ? ManualChatDelivery.blocked : ManualChatDelivery.notSent,
          );
          if (blocked) unawaited(_loadMessages());
          if (directive != null && !directive.suppressed) {
            await _presentSenderDirective(directive, result.triggeredByMsgId);
          }
          return false;
        }
        setState(() {
          _manualAttempts.remove(attempt.id);
          final index = _messages.indexWhere((m) => m.id == attempt.id);
          if (index >= 0) {
            _messages[index] = result.copyWith(
              isPending: false,
              isFailed: false,
            );
          }
        });
        await _saveDraft();
        if (directive != null && !directive.suppressed && mounted) {
          await _presentSenderDirective(directive, result.triggeredByMsgId);
        }
        return true;
      } catch (error) {
        if (!_currentSession) return false;
        final definite =
            error is ChatServiceException &&
            (error.statusCode == 403 ||
                const {
                  'risk_cooldown',
                  'risk_unavailable',
                  'contact_unavailable',
                  'agent_quota_exhausted',
                  'agent_quota_unavailable',
                }.contains(error.code));
        final blocked =
            error is ChatServiceException && error.code == 'risk_blocked';
        _retainManualAttempt(
          attempt,
          blocked
              ? ManualChatDelivery.blocked
              : definite
              ? ManualChatDelivery.notSent
              : ManualChatDelivery.unknown,
        );
        return false;
      }
    } finally {
      _manualPreparing = false;
      if (mounted) setState(() {});
    }
  }

  void _retainManualAttempt(
    ManualChatAttempt attempt,
    ManualChatDelivery delivery,
  ) {
    setState(() {
      _manualAttempts[attempt.id] = attempt.withDelivery(delivery);
      final index = _messages.indexWhere((m) => m.id == attempt.id);
      if (index >= 0) {
        if (delivery == ManualChatDelivery.blocked) {
          _messages.removeAt(index);
        } else {
          _messages[index] = _messages[index].copyWith(
            isPending: false,
            isFailed: true,
          );
        }
      }
    });
    if (_messageController.text.isEmpty) {
      _messageController.text = attempt.text;
      _editingAttemptId = attempt.id;
    }
    unawaited(_saveDraft());
  }

  Future<void> _confirmManualDelivery(ManualChatAttempt attempt) async {
    if (!_currentSession || !_checkingDelivery.add(attempt.id)) return;
    setState(() {});
    try {
      final response = await (widget.statusApi ?? VoiceStatusApi.instance).chat(
        widget.otherUserId,
        attemptId: attempt.id,
      );
      if (!_currentSession) return;
      final delivery = statusMap(
        statusMap(response['data'])['delivery'],
      )['state'];
      if (delivery == 'delivered') {
        setState(() {
          _manualAttempts.remove(attempt.id);
          final index = _messages.indexWhere((m) => m.id == attempt.id);
          if (index >= 0) {
            _messages[index] = _messages[index].copyWith(
              isFailed: false,
              isPending: false,
            );
          }
        });
        if (_messageController.text.trim() == attempt.text) {
          _messageController.clear();
        }
        await _saveDraft();
        if (!_currentSession) return;
        _showInlineNotice('已確認訊息送出，沒有重複傳送。');
        unawaited(_loadMessages());
      } else if (delivery == 'blocked' || delivery == 'not_sent') {
        _retainManualAttempt(
          attempt,
          delivery == 'blocked'
              ? ManualChatDelivery.blocked
              : ManualChatDelivery.notSent,
        );
        if (delivery == 'blocked') unawaited(_loadMessages());
      } else {
        _showInlineNotice('尚無法確認是否送出，文字已保留，沒有重新傳送。', isError: true);
      }
    } finally {
      _checkingDelivery.remove(attempt.id);
      if (mounted) setState(() {});
    }
  }

  Widget _buildAttemptActions(ManualChatAttempt attempt) {
    final sending = attempt.delivery == ManualChatDelivery.sending;
    final checking = _checkingDelivery.contains(attempt.id);
    final label = switch (attempt.delivery) {
      ManualChatDelivery.sending => '傳送中…',
      ManualChatDelivery.unknown => '尚未確認是否送出，文字已保留',
      ManualChatDelivery.notSent => '尚未送出，文字已保留',
      ManualChatDelivery.blocked => '內容未通過安全檢查，請編輯後再送',
    };
    return Column(
      key: ValueKey('manual-attempt-${attempt.id}'),
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppFontSize.small,
              color: DreamyColors.textSubColor(context),
            ),
          ),
        ),
        if (!sending)
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: attempt.text));
                  if (mounted) _showInlineNotice('已複製文字。');
                },
                child: const Text('複製'),
              ),
              TextButton(
                onPressed: () {
                  if (_messageController.text.isNotEmpty &&
                      _messageController.text.trim() != attempt.text) {
                    _showInlineNotice('輸入框已有草稿，請先保留目前的文字，再編輯這則訊息。');
                    return;
                  }
                  _messageController.value = TextEditingValue(
                    text: attempt.text,
                    selection: TextSelection.collapsed(
                      offset: attempt.text.length,
                    ),
                  );
                  _editingAttemptId = attempt.id;
                  _messageFocusNode.requestFocus();
                },
                child: const Text('編輯'),
              ),
              if (attempt.delivery == ManualChatDelivery.notSent)
                TextButton(
                  onPressed: !roomActionsEnabled || _senderCooldown.isCooling
                      ? null
                      : () => _sendManualMessage(retry: attempt),
                  child: const Text('重新傳送'),
                ),
              if (attempt.delivery == ManualChatDelivery.unknown)
                TextButton(
                  onPressed: checking
                      ? null
                      : () => _confirmManualDelivery(attempt),
                  child: Text(checking ? '確認中…' : '確認傳送狀態'),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildRestoredAttempts() {
    final attempts = _manualAttempts.values.where(
      (a) =>
          a.delivery != ManualChatDelivery.sending &&
          !_messages.any((m) => m.id == a.id),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 180),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final attempt in attempts)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    attempt.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  _buildAttemptActions(attempt),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryError() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            _historyError!,
            key: const ValueKey('chat-history-error'),
          ),
        ),
        TextButton(
          onPressed: _historyInFlight ? null : _loadMessages,
          child: const Text('重試'),
        ),
      ],
    ),
  );

  Future<bool> _sendMessage({bool voice = false}) async {
    if (!voice) return _sendManualMessage();
    final text = _messageController.text.trim();
    if (text.isEmpty) return false;
    final scriptResult = await _trySendPairScriptMessage(text: text);
    if (scriptResult != null) return scriptResult;
    if (_pairScriptCooldown.isCooling) return false;
    if (!roomActionsEnabled || _senderCooldown.isCooling) return false;
    final sender = widget.currentUserId;
    final recipient = widget.otherUserId;
    // Clear before the first await, preserving the original double-tap guard.
    _messageController.clear();

    final localMsg = ChatMessage.local(
      senderId: widget.currentUserId,
      receiverId: widget.otherUserId,
      roomId: _chatService.getRoomId(widget.currentUserId, widget.otherUserId),
      content: text,
    ).copyWith(isPending: true);

    setState(() {
      _messages.insert(0, localMsg);
      _userScrolledAway = false;
    });
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }

    try {
      final prior = await VoiceMessageAttempts.instance.last(sender, recipient);
      if (!mounted ||
          !_currentSession ||
          widget.currentUserId != sender ||
          widget.otherUserId != recipient) {
        return false;
      }
      // A manual retry of an uncertain voice draft also reconciles its receipt.
      voice = voice || (prior['state'] == 'unknown' && prior['text'] == text);
      final voiceResult = voice
          ? await _chatService.sendVoiceMessage(
              senderId: widget.currentUserId,
              receiverId: widget.otherUserId,
              content: text,
            )
          : null;
      if (voiceResult != null) {
        _lastVoiceOutcome = voiceResult.outcome;
        if (!mounted ||
            !_currentSession ||
            widget.otherUserId != recipient ||
            ModalRoute.of(context)?.isCurrent == false) {
          return voiceResult.outcome.sent;
        }
        if (voiceResult.message == null) {
          if (mounted) {
            setState(() => _messages.removeWhere((m) => m.id == localMsg.id));
            if (!voiceResult.outcome.sent && _messageController.text.isEmpty) {
              _messageController.text = text;
            }
            _showInlineNotice(
              voiceResult.outcome.message,
              isError: !voiceResult.outcome.sent,
            );
            if (voiceResult.outcome.cooldown.active) {
              _senderCooldown.start(
                voiceResult.outcome.cooldown.remainingSeconds,
              );
            }
            if (voiceResult.outcome.sent) unawaited(_loadMessages());
          }
          return voiceResult.outcome.sent;
        }
      }
      final result =
          voiceResult?.message ??
          await _chatService.sendMessage(
            senderId: widget.currentUserId,
            receiverId: widget.otherUserId,
            content: text,
            clientMessageId: localMsg.id,
          );

      if (!mounted) return !result.isFailed;
      final receipt = result.senderReceipt;
      final senderDirective = receipt?.senderDirective;

      if (result.isFailed) {
        if (voice && _messageController.text.isEmpty) {
          _messageController.text = text;
        }
        final idx = _messages.indexWhere((m) => m.id == localMsg.id);
        final wasBlocked =
            result.riskLevel == 'blocked' || result.riskDelivery == 'blocked';
        if (idx >= 0 && wasBlocked) {
          setState(() => _messages.removeAt(idx));
          unawaited(_loadMessages());
        } else if (idx >= 0) {
          setState(() {
            _messages[idx] = _messages[idx].copyWith(
              isPending: false,
              isFailed: true,
              riskLevel: result.riskLevel,
              riskDelivery: result.riskDelivery,
            );
          });
        }
        if (senderDirective != null && !senderDirective.suppressed) {
          final presentation = _presentSenderDirective(
            senderDirective,
            result.triggeredByMsgId,
          );
          if (voice) {
            unawaited(presentation);
          } else {
            await presentation;
          }
          return false;
        }
        _showInlineNotice(
          result.riskLevel == 'unavailable' ? '安全檢查暫時無法完成，訊息未送出' : '訊息因安全考量未送出',
          isError: true,
        );
        return false;
      }

      final idx = _messages.indexWhere((m) => m.id == localMsg.id);
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            isPending: false,
            riskLevel: result.riskLevel,
            riskDelivery: result.riskDelivery,
          );
        });
      }
      if (senderDirective != null && !senderDirective.suppressed) {
        final presentation = _presentSenderDirective(
          senderDirective,
          result.triggeredByMsgId,
        );
        if (voice) {
          unawaited(presentation);
        } else {
          await presentation;
        }
      }
      return true;
    } catch (e) {
      debugPrint('Failed to send: $e');
      if (!mounted) return false;
      if (voice && _messageController.text.isEmpty) {
        _messageController.text = text;
      }
      final idx = _messages.indexWhere((m) => m.id == localMsg.id);
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            isPending: false,
            isFailed: true,
          );
        });
      }
      _handleSendException(e, localMsg.id, contentLabel: '訊息');
      return false;
    }
  }

  Future<void> _presentSenderDirective(
    InterventionDirective directive,
    String triggeredByMsgId,
  ) async {
    switch (directive.action) {
      case 'show_reflection_banner':
        setState(() => _senderBannerDirective = directive);
        break;
      case 'show_modal_warning':
      case 'block_message':
        final conversationId = _chatService.getRoomId(
          widget.currentUserId,
          widget.otherUserId,
        );
        final skippedForTesting = await RiskTestControls.isCooldownSkipped(
          userId: widget.currentUserId,
          conversationId: conversationId,
          remainingSeconds: directive.cooldownSeconds,
        );
        if (!mounted) return;
        if (directive.cooldownSeconds > 0 && !skippedForTesting) {
          if (_showImagePicker) setState(() => _showImagePicker = false);
          _senderCooldown.start(directive.cooldownSeconds);
          unawaited(
            _senderCooldownCache.remember(
              widget.currentUserId,
              conversationId,
              directive.cooldownSeconds,
            ),
          );
        }
        await showDialog<void>(
          context: context,
          barrierDismissible: !directive.requireAcknowledgment,
          builder: (_) => SenderInterventionModal(
            directive: directive,
            onSubmitAppeal: (text) => _chatService.submitAppeal(
              triggeredByMsgId: triggeredByMsgId,
              senderId: widget.currentUserId,
              appealText: text,
            ),
          ),
        );
        break;
      default:
        break;
    }
  }

  Future<void> _skipCooldownForTesting() async {
    final conversationId = _chatService.getRoomId(
      widget.currentUserId,
      widget.otherUserId,
    );
    final remainingSeconds = _senderCooldown.remainingSeconds;
    if (!RiskTestControls.canSkipFor(widget.currentUserId) ||
        remainingSeconds <= 0) {
      return;
    }

    // Give immediate visual feedback. On Web, SharedPreferences persistence can
    // take long enough that awaiting it first makes the first tap look ignored.
    _senderCooldown.stop();
    unawaited(_senderCooldownCache.clear(widget.currentUserId, conversationId));
    _showInlineNotice('測試帳號：已解除本機冷卻。');

    final skipped = await RiskTestControls.skipCooldown(
      userId: widget.currentUserId,
      conversationId: conversationId,
      remainingSeconds: remainingSeconds,
    );
    if (!mounted) return;
    if (!skipped) {
      _senderCooldown.start(remainingSeconds);
      _showInlineNotice('無法解除本機冷卻，請再試一次。', isError: true);
      return;
    }

    // A risk-state request that was already in flight can finish after the
    // optimistic stop above. Re-apply the persisted override so that stale
    // response cannot make the same cooldown appear to start again.
    _senderCooldown.stop();
  }

  void _toggleImagePicker() {
    if (_pairScriptActive || _pairScriptCooldown.isCooling) {
      _showInlineNotice('腳本模式或冷卻期間無法傳送圖片。');
      return;
    }
    if (!roomActionsEnabled || _isSendingImage) return;
    if (kIsWeb) {
      // Browser file inputs must be opened during the original click gesture.
      // Mounting the inline picker first defers ImagePicker to initState and
      // browsers reject that delayed request as lacking user activation.
      FocusScope.of(context).unfocus();
      unawaited(_pickWebImage());
      return;
    }
    if (!_showImagePicker) {
      FocusScope.of(context).unfocus();
    }
    setState(() {
      _showImagePicker = !_showImagePicker;
    });
  }

  Future<void> _pickWebImage() async {
    try {
      final picked = await ChatImagePickerSheet.pick(context);
      if (picked != null && mounted) {
        await _onImagePickedFromInline(picked);
      }
    } catch (error) {
      debugPrint('Web image pick error: $error');
      if (mounted) {
        _showInlineNotice('目前無法開啟圖片，請稍後再試。', isError: true);
      }
    }
  }

  Future<void> _onImagePickedFromInline(XFile picked) async {
    setState(() {
      _showImagePicker = false;
    });
    await _uploadAndSendImage(picked);
  }

  Future<void> _uploadAndSendImage(XFile picked) async {
    if (_pairScriptActive || _pairScriptCooldown.isCooling) return;
    if (!roomActionsEnabled || _isSendingImage || _senderCooldown.isCooling) {
      return;
    }
    setState(() => _isSendingImage = true);
    ChatMessage? localMsg;
    try {
      final bytes = await picked.readAsBytes();
      if (!mounted) return;

      final pendingMessage = ChatMessage.image(
        senderId: widget.currentUserId,
        receiverId: widget.otherUserId,
        roomId: _chatService.getRoomId(
          widget.currentUserId,
          widget.otherUserId,
        ),
        fileId: '',
        localPath: picked.path,
      ).copyWith(isPending: true);
      localMsg = pendingMessage;

      setState(() {
        _messages.insert(0, pendingMessage);
        _userScrolledAway = false;
      });
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );

      final fileId = await _chatService.uploadChatImage(
        bytes,
        filename: picked.name.isNotEmpty
            ? picked.name
            : 'chat_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      if (!mounted) return;
      final result = await _chatService.sendMessage(
        senderId: widget.currentUserId,
        receiverId: widget.otherUserId,
        content: '',
        clientMessageId: pendingMessage.id,
        fileId: fileId,
      );
      if (!mounted) return;
      final idx = _messages.indexWhere((m) => m.id == pendingMessage.id);
      final senderDirective = result.senderReceipt?.senderDirective;
      if (result.isFailed) {
        if (idx >= 0) {
          setState(() {
            _messages[idx] = _messages[idx].copyWith(
              isPending: false,
              isFailed: true,
              riskLevel: result.riskLevel,
              riskDelivery: result.riskDelivery,
            );
          });
        }
        if (senderDirective != null && !senderDirective.suppressed) {
          await _presentSenderDirective(
            senderDirective,
            result.triggeredByMsgId,
          );
          return;
        }
        _showInlineNotice('圖片因安全考量未送出', isError: true);
        return;
      }
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(isPending: false);
        });
      }
      if (senderDirective != null && !senderDirective.suppressed) {
        await _presentSenderDirective(senderDirective, result.triggeredByMsgId);
      }
    } catch (e) {
      debugPrint('Failed to send image: $e');
      if (!mounted) return;
      final localId = localMsg?.id;
      final idx = localId == null
          ? -1
          : _messages.indexWhere((m) => m.id == localId);
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            isPending: false,
            isFailed: true,
          );
        });
      }
      _handleSendException(e, localId, contentLabel: '圖片');
    } finally {
      if (mounted) setState(() => _isSendingImage = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDrift = DreamyColors.isEtherealDrift(context);
    final topPadding = MediaQuery.of(context).padding.top;
    final headerContentHeight = isDrift ? 52.0 : 64.0;
    final totalHeaderHeight = topPadding + headerContentHeight;

    final headerContent = Container(
      decoration: BoxDecoration(
        color: DreamyColors.chatHeaderBackground(
          context,
        ).withValues(alpha: kIsWeb ? 0.96 : 0.88),
        border: Border(
          bottom: BorderSide(
            color: DreamyColors.chatBarBorder(context),
            width: 0.5,
          ),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: headerContentHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: _buildAppBarContent(context),
          ),
        ),
      ),
    );

    return AppVoiceSurface(
      ownerId: widget.currentUserId,
      scope: 'chat',
      ready: _currentSession && !AppSession.instance.readOnly,
      autoSelectSingle: true,
      actions: const [
        'chat.open',
        'chat.status.query',
        'chat.request_send',
        'ayue.private_query',
        'date.query',
        'date.respond',
        'date.update',
        'date.confirm',
        'ui.target.select',
      ],
      targets: [
        AppVoiceTarget(
          key: widget.otherUserId,
          kind: 'contact',
          label: widget.otherUserName,
          localId: widget.otherUserId,
          actions: const [
            'chat.open',
            'chat.status.query',
            'chat.request_send',
            'ayue.private_query',
            'date.query',
            'date.respond',
            'date.update',
            'date.confirm',
            'ui.target.select',
          ],
        ),
      ],
      screenContent: _voiceScreenContent(),
      onVoiceAction: _executeVoiceAction,
      child: Scaffold(
        backgroundColor: isDrift
            ? Colors.transparent
            : Theme.of(context).scaffoldBackgroundColor,
        extendBodyBehindAppBar: true,
        appBar: PreferredSize(
          preferredSize: Size.fromHeight(totalHeaderHeight),
          child: kIsWeb
              ? headerContent
              : ClipRRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: headerContent,
                  ),
                ),
        ),
        body: DreamyBackground(
          imageAsset: kOtterBackground2Asset,
          imageOpacity: 0.12,
          child: Column(
            children: [
              SizedBox(height: totalHeaderHeight),
              if (_receiverCardTarget?.receiverDirective != null)
                TransientReceiverSafetyCard(
                  key: ValueKey<String>(
                    'receiver-safety-${_receiverCardTarget!.triggeredByMsgId}',
                  ),
                  interventionId: _receiverCardTarget!.triggeredByMsgId,
                  directive: _receiverCardTarget!.receiverDirective!,
                  onDismiss: _dismissReceiverCard,
                  onSubmitFeedback: _submitReceiverFeedback,
                  onSubmitReport: _submitReceiverReport,
                  onAction: _handleReceiverAction,
                ),
              if (_receiverCardTarget == null) _buildAmbientSlot(),
              if (_historyError != null) _buildHistoryError(),
              Expanded(
                child: _isLoading
                    ? const Center(child: TypingIndicator(label: '正在打開聊天室'))
                    : _messages.isEmpty && _historyError != null
                    ? const SizedBox.expand()
                    : _messages.isEmpty && !_history.hasMore
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: DreamyEmptyState(
                            icon: Icons.favorite_border,
                            title: '你們剛剛對上頻率',
                            message: '不用想完美開場，說一句此刻真實的感覺就好。',
                          ),
                        ),
                      )
                    : NotificationListener<ScrollNotification>(
                        onNotification: _onScrollNotification,
                        child: ListView.builder(
                          controller: _scrollController,
                          reverse: true,
                          padding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: isDrift ? 10 : 20,
                          ),
                          itemCount:
                              _messages.length + (_history.hasMore ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index == _messages.length) {
                              return _buildOlderHistoryControl();
                            }
                            final msg = _messages[index];
                            final isMe = msg.senderId == widget.currentUserId;
                            final bool? isNextSameSender = index > 0
                                ? (_messages[index - 1].senderId ==
                                      msg.senderId)
                                : null;
                            final showDateDivider =
                                index == _messages.length - 1 ||
                                !DateUtils.isSameDay(
                                  msg.timestamp,
                                  _messages[index + 1].timestamp,
                                );
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (showDateDivider)
                                  _buildDateDivider(msg.timestamp),
                                _buildScriptMessage(
                                  msg,
                                  isMe,
                                  isNextSameSender: isNextSameSender,
                                ),
                              ],
                            );
                          },
                        ),
                      ),
              ),
              if (_noticeMessage != null) _buildInlineNotice(),
              if (_manualAttempts.values.any(
                (a) =>
                    a.delivery != ManualChatDelivery.sending &&
                    !_messages.any((m) => m.id == a.id),
              ))
                _buildRestoredAttempts(),
              _buildBottomInputArea(),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                child: _showImagePicker
                    ? Container(
                        decoration: BoxDecoration(
                          color: DreamyColors.chatInputBackground(context),
                          border: Border(
                            top: BorderSide(
                              color: DreamyColors.chatBarBorder(context),
                              width: 0.5,
                            ),
                          ),
                        ),
                        child: ChatImagePickerSheet(
                          onImagePicked: _onImagePickedFromInline,
                          onClose: () {
                            setState(() {
                              _showImagePicker = false;
                            });
                          },
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScriptMessage(
    ChatMessage message,
    bool isMe, {
    bool? isNextSameSender,
  }) {
    final bubble = _buildChatBubble(
      message,
      isMe,
      isNextSameSender: isNextSameSender,
      key: ValueKey(message.id),
    );
    if (message.metadata['pair_script'] != true) return bubble;
    return _PairScriptMessageReveal(
      key: ValueKey('pair-script-reveal-${message.id}'),
      animate: _pairScriptRevealIds.contains(message.id),
      onEnd: () => _clearPairScriptReveal(message.id),
      child: bubble,
    );
  }

  void _clearPairScriptReveal(String messageId) {
    if (!_pairScriptRevealIds.remove(messageId)) return;
    if (mounted) setState(() {});
  }

  Future<void> _openMediatorPrivateChat() async {
    if (_hasMediatorUnread) {
      setState(() => _hasMediatorUnread = false);
    }
    await PushNotificationService.instance.clearActiveChat(
      surface: NotificationSurface.pair,
      conversationId: _conversationId,
    );
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      AppPageRoute<void>(
        builder: (context) => MediatorPrivateChatPage(
          currentUserId: widget.currentUserId,
          otherUserId: widget.otherUserId,
          otherUserName: widget.otherUserName,
        ),
      ),
    );
    if (mounted) await _activatePairChat();
    await _refreshMediatorUnread();
  }

  Future<void> _navigateToOtherUserProfile(BuildContext context) async {
    await PushNotificationService.instance.clearActiveChat(
      surface: NotificationSurface.pair,
      conversationId: _conversationId,
    );
    if (!context.mounted) return;
    await Navigator.push(
      context,
      _dreamRoute(
        PublicProfilePage(
          userId: widget.otherUserId,
          userName: widget.otherUserName,
          userPhotoId: widget.otherUserPhotoId,
        ),
      ),
    );
    if (mounted) await _activatePairChat();
  }

  void _openOtherUserProfileMenu(BuildContext avatarContext) {
    final RenderBox? box = avatarContext.findRenderObject() as RenderBox?;
    final Offset targetOffset = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final Size targetSize = box?.size ?? const Size(40, 40);

    showAvatarContextMenu(
      context: avatarContext,
      targetOffset: targetOffset,
      targetSize: targetSize,
      userName: widget.otherUserName,
      onViewProfile: () =>
          unawaited(_navigateToOtherUserProfile(avatarContext)),
    );
  }

  Widget _buildAppBarContent(BuildContext context) {
    final isDrift = DreamyColors.isEtherealDrift(context);
    return Row(
      children: [
        IconButton(
          icon: Icon(
            Icons.arrow_back,
            color: DreamyColors.textPrimaryColor(context),
            size: isDrift ? 20 : 24,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _navigateToOtherUserProfile(context),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildAvatar(isDrift ? 32 : 42),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    widget.otherUserName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: DreamyColors.textPrimaryColor(context),
                      fontSize: AppFontSize.large,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        AppVoiceInteractionAnchor(
          anchorIds: const <String>['voice.chat.private_ayue'],
          child: Tooltip(
            message: '阿月悄悄話',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _openMediatorPrivateChat,
              child: SizedBox(
                width: isDrift ? 36 : 40,
                height: isDrift ? 36 : 40,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Image.asset(
                      'assets/images/講悄悄話.webp',
                      width: isDrift ? 32 : 36,
                      height: isDrift ? 32 : 36,
                      fit: BoxFit.contain,
                    ),
                    if (_hasMediatorUnread)
                      Positioned(
                        top: 0,
                        right: 0,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFFE53935),
                            border: Border.all(
                              color: DreamyColors.surface(context),
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_isPairScriptRoom)
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onLongPressDown: (_) => _startPairScriptHold(),
            onLongPressEnd: (_) => _cancelPairScriptHold(),
            onLongPressCancel: _cancelPairScriptHold,
            child: _buildRoomActionsMenu(tooltip: null),
          )
        else
          _buildRoomActionsMenu(tooltip: '聊天安全選項'),
      ],
    );
  }

  Widget _buildRoomActionsMenu({String? tooltip}) {
    return OtterActionMenu(
      tooltip: tooltip,
      icon: Icons.more_vert_rounded,
      iconColor: DreamyColors.textSubColor(context),
      iconSize: 22,
      actions: [
        OtterActionMenuAction(
          value: 'notifications',
          label: _notificationsEnabled ? '關閉通知' : '開啟通知',
          icon: _notificationsEnabled
              ? Icons.notifications_off_outlined
              : Icons.notifications_active_outlined,
          onTap: () => unawaited(_toggleNotifications()),
        ),
        OtterActionMenuAction(
          value: 'block',
          label: '封鎖',
          icon: Icons.block_rounded,
          destructive: true,
          onTap: () => unawaited(_blockOtherUser()),
        ),
        OtterActionMenuAction(
          value: 'report',
          label: '檢舉',
          icon: Icons.flag_outlined,
          onTap: () => unawaited(_reportOtherUser()),
        ),
      ],
    );
  }

  Widget _buildChatBubble(
    ChatMessage message,
    bool isMe, {
    bool? isNextSameSender,
    Key? key,
  }) {
    final eventType = message.metadata['event_type']?.toString() ?? '';
    final acceptedEvent = eventAcceptedChatCardEvent(
      messageType: message.messageType,
      metadata: message.metadata,
    );
    if (acceptedEvent != null) {
      return EventAcceptedChatCard(
        key: key,
        event: acceptedEvent,
        message: message.content,
      );
    }
    if (message.messageType == 'system' && eventType == 'blocked_notice') {
      return BlockedSystemNotice(key: key, message: message);
    }
    if (message.messageType == 'mediator_card' &&
        const {
          'date_coordination_invite',
          'date_coordination_form',
          'date_coordination_success',
          'date_coordination_cancelled',
          'date_coordination_expired',
        }.contains(eventType)) {
      final coordinationId =
          message.metadata['coordination_id']?.toString() ?? message.id;
      return RelationshipDateCoordinationCard(
        key: ValueKey('date-coordination-$coordinationId'),
        currentUserId: widget.currentUserId,
        otherUserId: widget.otherUserId,
        metadata: message.metadata,
        description: message.content,
        onChanged: _loadMessages,
        onOpenCalendar: () => Navigator.push(
          context,
          _dreamRoute(AyueCalendarPage(userId: widget.currentUserId)),
        ),
      );
    }
    final text = message.content;
    final isFailed = message.isFailed;
    final isDrift = DreamyColors.isEtherealDrift(context);
    final double bottomMargin = isNextSameSender == true
        ? (isDrift ? 4.0 : 6.0)
        : (isNextSameSender == false
              ? (isDrift ? 14.0 : 22.0)
              : (isDrift ? 6.0 : 10.0));
    final bubbleColor = isFailed
        ? DreamyColors.surface2(context).withValues(alpha: 0.6)
        : isMe
        ? DreamyColors.bubbleUser(context)
        : DreamyColors.bubbleAI(context);
    final textColor = isFailed
        ? DreamyColors.textSubColor(context)
        : isMe
        ? DreamyColors.userBubbleText(context)
        : DreamyColors.aiBubbleText(context);
    final isImage = message.media != null && message.messageType == 'image';
    final timeStr = _formatMessageTime(message.timestamp);

    final timeWidget = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Text(
        timeStr,
        style: TextStyle(
          color: DreamyColors.textSubColor(context).withValues(alpha: 0.7),
          fontSize: AppFontSize.small,
          fontWeight: FontWeight.w400,
        ),
      ),
    );

    Widget messageBody;
    if (isImage) {
      messageBody = ChatImageContent(
        media: message.media!,
        caption: text,
        textColor: textColor,
        isPending: message.isPending,
      );
    } else {
      messageBody = Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: isDrift ? 12 : 16,
          vertical: isDrift ? 7 : 12,
        ),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMe ? 18 : 4),
            bottomRight: Radius.circular(isMe ? 4 : 18),
          ),
          border: Border.all(
            color: isFailed
                ? const Color(0xFFE53935).withValues(alpha: 0.5)
                : DreamyColors.textPrimaryColor(context).withValues(
                    alpha: DreamyColors.isLight(context) ? 0.08 : 0.15,
                  ),
            width: isFailed ? 1 : 0.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isMe ? 0.04 : 0.08),
              blurRadius: isMe ? 0 : 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: message.media != null
            ? ChatGifContent(
                media: message.media!,
                caption: text,
                textColor: textColor,
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: MarkdownMessageText(
                      text: text,
                      assistant: message.senderId == 'ai_assistant',
                      color: textColor,
                      fontSize: AppFontSize.medium,
                      height: isDrift ? 1.4 : 1.5,
                      decoration: isFailed ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (isFailed) ...[
                    const SizedBox(width: 6),
                    Icon(
                      Icons.error_outline_rounded,
                      size: 14,
                      color: const Color(0xFFE53935).withValues(alpha: 0.8),
                    ),
                  ],
                ],
              ),
      );
    }

    return Padding(
      key: key,
      padding: EdgeInsets.only(bottom: bottomMargin),
      child: Row(
        mainAxisAlignment: isMe
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe) ...[
            if (isNextSameSender == true)
              SizedBox(width: (isDrift ? 32 : 40) + 8)
            else ...[
              Builder(
                builder: (avatarCtx) => GestureDetector(
                  onTap: () => _openOtherUserProfileMenu(avatarCtx),
                  onLongPress: () => _openOtherUserProfileMenu(avatarCtx),
                  child: _buildAvatar(isDrift ? 32 : 40),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ],
          if (isMe) timeWidget,
          Flexible(
            child: Column(
              crossAxisAlignment: isMe
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                messageBody,
                if (_manualAttempts[message.id] case final attempt?)
                  _buildAttemptActions(attempt),
              ],
            ),
          ),
          if (!isMe) timeWidget,
        ],
      ),
    );
  }

  String _formatMessageTime(DateTime dt) {
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Widget _buildDateDivider(DateTime timestamp) {
    final dividerColor = DreamyColors.textSubColor(
      context,
    ).withValues(alpha: 0.24);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: Row(
        children: [
          Expanded(child: Divider(color: dividerColor, height: 1)),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: DreamyColors.surface2(context).withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              _formatMessageDate(timestamp),
              style: TextStyle(
                color: DreamyColors.textSubColor(context),
                fontSize: AppFontSize.small,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(child: Divider(color: dividerColor, height: 1)),
        ],
      ),
    );
  }

  String _formatMessageDate(DateTime dt) => '${dt.year}年${dt.month}月${dt.day}日';

  Map<String, dynamic> _voiceScreenContent() {
    final readable = _messages
        .where((message) => !message.isPending && !message.isFailed)
        .toList(growable: false);
    final visible = readable.length <= 20
        ? readable
        : readable.sublist(readable.length - 20);
    return <String, dynamic>{
      'kind': 'chat_messages',
      'content_permission': 'chat_content',
      'title': widget.otherUserName,
      'item_count': readable.length,
      'truncated': readable.length > visible.length,
      'items': [
        for (final message in visible)
          <String, dynamic>{
            'role': message.senderId == widget.currentUserId
                ? 'user'
                : 'contact',
            'text': message.content.trim().isNotEmpty
                ? message.content
                : message.media == null
                ? ''
                : '[圖片訊息]',
            'timestamp': message.timestamp.toIso8601String(),
          },
      ],
    };
  }

  bool _sameMessages(List<ChatMessage> left, List<ChatMessage> right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      final a = left[i];
      final b = right[i];
      if (a.id != b.id ||
          a.timestamp != b.timestamp ||
          a.content != b.content ||
          a.isPending != b.isPending ||
          a.isFailed != b.isFailed ||
          a.riskLevel != b.riskLevel ||
          a.blockedNoticePerspective != b.blockedNoticePerspective ||
          a.messageType != b.messageType ||
          a.metadata.toString() != b.metadata.toString() ||
          a.media?.uri != b.media?.uri) {
        return false;
      }
    }
    return true;
  }

  Widget _buildAvatar(double size) {
    return ProfileAwareAvatar(
      userId: widget.otherUserId,
      fallbackPhotoId: widget.otherUserPhotoId,
      profileLoader: _profileAuthService == null
          ? null
          : (userId) => _profileAuthService.getUserProfile(userId),
      size: size,
      fallbackIcon: Icons.person,
      useOtterMascot: true,
    );
  }

  Widget _buildAmbientSlot() {
    // 收件方 observation 的環境圖示：只在節流窗外、最新一則可見 directive
    // 仍為 ambient 時才顯示。
    for (final msg in _messages) {
      if (msg.isPending || msg.isFailed) continue;
      if (msg.senderId != widget.otherUserId && msg.messageType != 'system') {
        continue;
      }
      final d = msg.receiverDirective;
      if (d == null || d.suppressed) continue;
      if (d.action != 'show_ambient_icon') return const SizedBox.shrink();
      // 前端節流降級：後端 suppressed 已擋掉大部分，這裡再擋 cache/重放。
      final window = d.displayThrottleSeconds;
      if (window > 0) {
        final shown = _lastInterventionShownAt[d.action];
        if (shown != null &&
            DateTime.now().difference(shown).inSeconds < window) {
          return const SizedBox.shrink();
        }
      }
      return AmbientSafetyIcon(directive: d);
    }
    return const SizedBox.shrink();
  }

  Widget _buildInlineNotice() {
    final message = _noticeMessage;
    if (message == null) return const SizedBox.shrink();
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: GlassCard(
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: _isNoticeError
              ? Colors.red.withValues(alpha: 0.15)
              : DreamyColors.brand(context).withValues(alpha: 0.15),
          border: Border.all(
            color: _isNoticeError
                ? Colors.red.withValues(alpha: 0.4)
                : DreamyColors.brand(context).withValues(alpha: 0.4),
            width: 1,
          ),
          child: Row(
            children: [
              Icon(
                _isNoticeError
                    ? Icons.error_outline_rounded
                    : Icons.check_circle_outline_rounded,
                size: 18,
                color: _isNoticeError
                    ? Colors.redAccent
                    : DreamyColors.brand(context),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: AppFontSize.medium,
                    fontWeight: FontWeight.w500,
                    color: DreamyColors.textPrimaryColor(context),
                  ),
                ),
              ),
              IconButton(
                tooltip: '關閉提示',
                onPressed: () {
                  _noticeTimer?.cancel();
                  setState(() => _noticeMessage = null);
                },
                icon: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: DreamyColors.textSubColor(context),
                ),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _handleSendException(
    Object error,
    String? localMessageId, {
    required String contentLabel,
  }) {
    if (error is ImageOptimizationException) {
      if (localMessageId != null) {
        setState(
          () =>
              _messages.removeWhere((message) => message.id == localMessageId),
        );
      }
      _showInlineNotice(error.message, isError: true);
      return;
    }
    final statusCode = error is ChatServiceException ? error.statusCode : null;
    if (statusCode == 403 || statusCode == 503) {
      if (localMessageId != null) {
        setState(
          () =>
              _messages.removeWhere((message) => message.id == localMessageId),
        );
      }
      _showInlineNotice(
        statusCode == 403
            ? '目前無法傳送$contentLabel。'
            : '安全服務暫時無法確認，$contentLabel未送出。',
        isError: true,
      );
      return;
    }
    _showInlineNotice('$contentLabel送出失敗，請稍後再試。', isError: true);
  }

  Widget _buildBottomInputArea() {
    final isDrift = DreamyColors.isEtherealDrift(context);
    final double radius = isDrift ? 20.0 : 28.0;
    return CustomPaint(
      foregroundPainter: TopRoundedBorderPainter(
        color: DreamyColors.chatBarBorder(context),
        radius: radius,
        strokeWidth: 1.0,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        child: Container(
          padding: EdgeInsets.fromLTRB(
            12,
            isDrift ? 6 : 10,
            12,
            isDrift ? 6 : 10,
          ),
          decoration: BoxDecoration(
            color: DreamyColors.chatInputBackground(
              context,
            ).withValues(alpha: 0.96),
            boxShadow: [
              BoxShadow(
                color: DreamyColors.isLight(context)
                    ? const Color(0x1A7D5233)
                    : Colors.black.withValues(alpha: 0.12),
                blurRadius: 12,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_pairScriptBannerDirective != null)
                  SenderReflectionBanner(
                    directive: _pairScriptBannerDirective!,
                    onDismiss: () {
                      setState(() => _pairScriptBannerDirective = null);
                    },
                  )
                else if (_senderBannerDirective != null)
                  SenderReflectionBanner(
                    directive: _senderBannerDirective!,
                    onDismiss: () {
                      setState(() => _senderBannerDirective = null);
                    },
                  ),
                ListenableBuilder(
                  listenable: Listenable.merge(<Listenable>[
                    _senderCooldown,
                    _pairScriptCooldown,
                  ]),
                  builder: (context, _) {
                    final cooling =
                        _pairScriptCooldown.isCooling ||
                        (!_pairScriptActive && _senderCooldown.isCooling);
                    final controlsLocked =
                        cooling || (!_pairScriptActive && !_cooldownCacheReady);
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (cooling)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.lock_clock_outlined,
                                  size: 14,
                                  color: DreamyColors.textSubColor(context),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  _pairScriptCooldown.isCooling
                                      ? _pairScriptCooldown.label
                                      : _senderCooldown.label,
                                  style: TextStyle(
                                    fontSize: AppFontSize.small,
                                    color: DreamyColors.textSubColor(context),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (RiskTestControls.canSkipFor(
                                      widget.currentUserId,
                                    ) &&
                                    !_pairScriptCooldown.isCooling) ...[
                                  const Spacer(),
                                  TextButton(
                                    key: const ValueKey<String>(
                                      'risk-cooldown-skip',
                                    ),
                                    onPressed: () => _skipCooldownForTesting(),
                                    child: const Text('解除冷卻'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Tooltip(
                              message: '傳送圖片',
                              child: GlowButton(
                                onPressed:
                                    _isSendingImage ||
                                        _pairScriptActive ||
                                        controlsLocked
                                    ? null
                                    : _toggleImagePicker,
                                outlined: true,
                                height: isDrift ? 38 : 48,
                                radius: isDrift ? 18 : 24,
                                padding: EdgeInsets.symmetric(
                                  horizontal: isDrift ? 10 : 14,
                                ),
                                child: Icon(
                                  _showImagePicker
                                      ? Icons.keyboard_hide_outlined
                                      : Icons.image_outlined,
                                  size: isDrift ? 18 : 24,
                                  color: _showImagePicker
                                      ? DreamyColors.brand(context)
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: AppVoiceTargetAnchor(
                                targetKey: widget.otherUserId,
                                additionalAnchorIds: const <String>[
                                  'voice.chat.composer',
                                ],
                                textController: _messageController,
                                child: ChatComposerInput(
                                  controller: _messageController,
                                  focusNode: _messageFocusNode,
                                  enabled:
                                      _pairScriptComposeEnabled &&
                                      !controlsLocked,
                                  allowReadOnlyCompose: _pairScriptActive,
                                  onTap: () {
                                    if (_showImagePicker) {
                                      setState(() {
                                        _showImagePicker = false;
                                      });
                                    }
                                  },
                                  onSubmitted: (_) => _sendMessage(),
                                  hint: cooling ? '冷卻中…' : '傳一點真實的你...',
                                  fontSize: AppFontSize.medium,
                                  contentPadding:
                                      ChatComposerInput.adaptivePadding(
                                        context,
                                        isDrift: isDrift,
                                      ),
                                  borderWidth: 2,
                                  borderColor: DreamyColors.border(context)
                                      .withValues(
                                        alpha: DreamyColors.isLight(context)
                                            ? 0.9
                                            : 1.0,
                                      ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            AppVoiceInteractionAnchor(
                              anchorIds: const <String>['voice.chat.send'],
                              child: GlowButton(
                                onPressed:
                                    !_pairScriptComposeEnabled ||
                                        controlsLocked ||
                                        _manualPreparing ||
                                        !_draftReady
                                    ? null
                                    : _sendMessage,
                                height: isDrift ? 38 : 48,
                                radius: isDrift ? 18 : 24,
                                padding: EdgeInsets.symmetric(
                                  horizontal: isDrift ? 10 : 14,
                                ),
                                child: Icon(
                                  Icons.send_rounded,
                                  size: isDrift ? 18 : 24,
                                  color: DreamyColors.brandForeground(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_saveDraft());
    _draftTimer?.cancel();
    _messageController.removeListener(_queueDraftSave);
    unawaited(
      PushNotificationService.instance.clearActiveChat(
        surface: NotificationSurface.pair,
        conversationId: _conversationId,
      ),
    );
    _noticeTimer?.cancel();
    _realtimeSubscription?.close();
    WidgetsBinding.instance.removeObserver(this);
    AppSession.instance.removeListener(_syncVisibility);
    _historyPoll.dispose();
    _unreadPoll.dispose();
    _imagePrefetcher.dispose();
    _chatService.dispose();
    _matchmakingService.dispose();
    _messageController.dispose();
    _messageFocusNode.dispose();
    _senderCooldown.dispose();
    _pairScriptHoldTimer?.cancel();
    _pairScriptCooldown.removeListener(_handlePairScriptCooldownChanged);
    _pairScriptCooldown.dispose();
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    super.dispose();
  }

  Route<T> _dreamRoute<T>(Widget page) {
    return AppPageRoute<T>(builder: (_) => page);
  }
}

class _PairScriptMessageReveal extends StatelessWidget {
  const _PairScriptMessageReveal({
    super.key,
    required this.animate,
    required this.onEnd,
    required this.child,
  });

  final bool animate;
  final VoidCallback onEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: animate ? 0 : 1, end: 1),
      duration: animate ? const Duration(milliseconds: 320) : Duration.zero,
      curve: Curves.easeOutCubic,
      onEnd: animate ? onEnd : null,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 10),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
