import '../navigation/app_page_route.dart';
import 'package:dating_app/theme/app_typography.dart';
import '../widgets/adaptive_chat_title.dart';
import '../widgets/chat_composer_input.dart';
import '../services/app_session.dart';
import '../services/app_voice/app_voice_conversation_updates.dart';
import '../services/app_voice/app_voice_interaction.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_ayue_result.dart';
import '../services/app_voice/app_voice_scope.dart';
import '../services/app_voice/app_voice_visible_choice_registry.dart';
import '../services/app_voice/ayue_voice_script_history.dart';
import '../services/app_voice/ayue_voice_script_preferences.dart';
import '../services/cache/app_cache.dart';
import '../services/cache/room_cache_mixin.dart';
import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/ai_room_repository.dart';
import '../services/ai_room_title.dart';
import '../services/agent_activity_feed.dart';
import '../services/auth_service.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/device_location_service.dart';
import '../services/event_intro_card_filter.dart';
import '../services/matchmaking_api_service.dart';
import '../services/notification_api_service.dart';
import '../services/push_notification_service.dart';
import '../services/streaming_text_pacer.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/chat_choice_controls.dart';
import '../widgets/contact_selection_card.dart';
import '../widgets/decline_reason_dialog.dart';
import '../widgets/event_proposal_details.dart';
import '../widgets/ayue_sources_surface.dart';
import 'ayue_calendar_page.dart';
import 'chat_room_page.dart';
import 'match_hub_page.dart';
import '../services/public_display_name.dart';

String composeMentionedMessageText({
  required String text,
  required Iterable<String> mentionedIds,
  required List<Map<String, dynamic>> contacts,
}) {
  final labels = <String>[];
  for (final id in mentionedIds) {
    final contact = contacts.cast<Map<String, dynamic>?>().firstWhere(
      (item) => item?['id']?.toString() == id,
      orElse: () => null,
    );
    final name = usableContactName(contact?['name'], userId: id);
    if (name != null && contact?['name_available'] != false) {
      labels.add('@$name');
    }
  }
  return labels.isEmpty ? text : '${labels.join(' ')} $text';
}

int? parseProposalRevision(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

/// Public Ayue's self-introduction belongs to normal conversation rooms.
/// Hub, proposal, and pair-chat room ids are deliberately excluded here;
/// the server repeats the same ownership/kind check for defense in depth.
@visibleForTesting
bool isPublicAyueOnboardingRoom(String? roomId) {
  final normalized = roomId?.trim() ?? '';
  if (normalized.isEmpty) return true;
  return normalized.startsWith('ai_room::') &&
      !normalized.endsWith('::match_hub') &&
      !normalized.contains('::proposal::');
}

class MatchChatPage extends StatefulWidget {
  /// Optional 阿月room id for the multi-room surface. When null the page opens
  /// the permanent legacy room (`和阿月聊聊`). Matchmaking and proactive care
  /// stay there; assessment state remains attached to whichever room started
  /// it. When set, the page renders the same UI for that conversation room.
  final String? aiRoomId;

  /// Voice-created rooms must never silently fall back to the legacy room.
  /// Otherwise a failed room load looks successful while messages are sent to
  /// the wrong conversation.
  final bool requireExactRoom;

  /// Optional card reference used when a user asks about one Hub card.
  final String? focusedMatchId;
  final String? focusedMatchNamespace;
  final int? focusedMatchRevision;
  final AuthService? authService;
  final MatchmakingApiService? matchmakingService;
  final AyueV3ApiService? ayueV3Service;
  final String? initialVoiceMessage;
  final ValueChanged<String>? onInitialVoiceReply;
  final ValueChanged<String>? onInitialVoiceError;
  final ValueChanged<AyueV3FinalResponse>? onInitialVoiceResponse;
  final bool allowVoiceDeviceLocation;

  const MatchChatPage({
    super.key,
    this.aiRoomId,
    this.requireExactRoom = false,
    this.focusedMatchId,
    this.focusedMatchNamespace,
    this.focusedMatchRevision,
    this.authService,
    this.matchmakingService,
    this.ayueV3Service,
    this.initialVoiceMessage,
    this.onInitialVoiceReply,
    this.onInitialVoiceError,
    this.onInitialVoiceResponse,
    this.allowVoiceDeviceLocation = true,
  });

  @override
  State<MatchChatPage> createState() => _MatchChatPageState();
}

class _MatchChatPageState extends State<MatchChatPage>
    with RoomCacheMixin<MatchChatPage>, WidgetsBindingObserver
    implements AppVoiceSessionRoomScope {
  late final AuthService _authService = widget.authService ?? AuthService();
  late final MatchmakingApiService _matchmakingService =
      widget.matchmakingService ?? MatchmakingApiService();
  late final AyueV3ApiService _ayueV3Service =
      widget.ayueV3Service ?? AyueV3ApiService();
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_ChatEntry> _messages = [];
  Timer? _proactiveTimer;
  Timer? _progressTimer;
  Timer? _matchStatusTimer;
  StreamSubscription<AppVoiceConversationUpdate>? _voiceUpdateSubscription;
  bool _voiceRefreshInFlight = false;
  bool _voiceRefreshPending = false;

  String? _userId;
  bool _isInitializing = true;
  bool _isSending = false;
  bool _initialVoiceMessageSent = false;
  bool _notificationsEnabled = true;
  bool _isUpdatingNotifications = false;
  bool _showProgress = false;
  AgentActivityFeed _activityFeed = AgentActivityFeed.start();
  AyueMatchSearchState? _matchSearch;
  int _proposalHydrationGeneration = 0;
  bool _proactiveCheckInFlight = false;
  bool _matchStatusRefreshInFlight = false;
  int _matchStatusFailures = 0;
  bool _isOpeningAcceptedChat = false;
  final Set<String> _pendingCardActions = {};
  final Set<String> _finishedCardActions = {};
  final Set<String> _selectedMentionIds = {};
  final GlobalKey _mentionButtonKey = GlobalKey();
  List<Map<String, dynamic>> _mentionContacts = const [];
  bool _isLoadingMentionContacts = true;
  String _assessmentState = '';
  String _assessmentKind = '';
  int? _assessmentRevision;
  bool _contextConfirmationVisible = false;
  String _recentContext = '';
  int _recentContextRevision = 0;
  int _contextPollGeneration = 0;
  String _streamingVisibleText = '';
  late final StreamingTextPacer _streamingTextPacer;
  String? _processingChoiceId;
  Completer<(AyueV3FinalResponse?, String?)>? _voiceChoiceOutcome;

  // Multi-room surface: the title of the current room and the cached room list
  // shown in the header dropdown. Only used when widget.aiRoomId is set.
  String _currentRoomTitle = '新對話';
  Map<String, dynamic> _currentRoomMetadata = const {};
  List<Map<String, dynamic>> _aiRooms = const [];
  final ValueNotifier<int> _roomMenuRevision = ValueNotifier(0);
  final int _titleSessionEpoch = AppSession.instance.epoch;
  Timer? _titleRefreshTimer;
  int _titleRefreshRemaining = 30;
  int _aiRoomListVersion = 0;
  bool _appResumed = true;
  final Map<String, DateTime> _lastTitleRecovery = {};
  final Set<String> _titleRecoveryInFlight = {};
  bool _isRoomMenuOpen = false;
  bool _isOpeningRoomMenu = false;
  int _aiRoomListEpoch = 0;
  int _aiRoomListRequest = 0;
  final Set<String> _handledProposalRooms = {};
  final AiRoomRepository _roomRepository = AiRoomRepository.instance;
  late final StreamSubscription<AiRoomsUpdate> _roomUpdates;
  Future<AyuePublicOnboardingResult?>? _publicAyueOnboardingEnsure;

  // History pagination: only the most recent page is loaded up front so the
  // chat opens at the bottom instantly; older messages load on scroll-up.
  static const int _initialMessagePageSize = 50;
  static const int _olderMessagePageSize = 30;
  bool _hasMoreHistory = false;
  bool _isLoadingHistory = false;
  double? _oldestMessageTimestamp;

  Map<String, dynamic> _voiceScreenContent() {
    final readable = _messages
        .where((message) => message.text.trim().isNotEmpty)
        .toList(growable: false);
    final visible = readable.length <= 20
        ? readable
        : readable.sublist(readable.length - 20);
    return <String, dynamic>{
      'kind': 'public_ayue_messages',
      'content_permission': 'public_ayue',
      'title': _currentRoomTitle,
      'item_count': readable.length,
      'truncated': readable.length > visible.length,
      'recommendations': voicePlaceRecommendations([
        for (final message in _messages.reversed.take(12))
          if (message.metadata['place_cards'] is List)
            ...(message.metadata['place_cards'] as List),
      ]),
      'items': [
        for (final message in visible)
          <String, dynamic>{
            'role': message.isMe ? 'user' : 'ayue',
            'text': message.text,
            if (message.timestamp > 0)
              'timestamp': DateTime.fromMillisecondsSinceEpoch(
                (message.timestamp * 1000).round(),
                isUtc: true,
              ).toIso8601String(),
          },
      ],
    };
  }

  @override
  String get voiceSessionRoomId => widget.aiRoomId?.trim() ?? '';

  @override
  bool get isDedicatedVoiceSessionRoom =>
      widget.requireExactRoom && voiceSessionRoomId.isNotEmpty;

  @override
  AppVoicePageContext get voiceContext => AppVoicePageContext(
    scope: widget.aiRoomId?.trim().isNotEmpty == true
        ? 'ayue_public_named'
        : 'ayue_public',
    screen: <String, dynamic>{
      'surface_id': widget.aiRoomId?.trim().isNotEmpty == true
          ? 'public_ayue_named'
          : 'public_ayue',
      'ready': !_isInitializing && !_isSending,
      'items': const <Map<String, dynamic>>[],
      'selected_ref': '',
      'available_actions': const [
        'match.query',
        'match.ayue_query',
        'ayue.public_query',
        'personality.explore',
      ],
      'content': _voiceScreenContent(),
    },
  );

  @override
  void initState() {
    super.initState();
    _roomUpdates = _roomRepository.updates.listen(_handleRoomListUpdate);
    WidgetsBinding.instance.addObserver(this);
    _appResumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _streamingTextPacer = StreamingTextPacer(onText: _renderStreamingText);
    _voiceUpdateSubscription = AppVoiceConversationUpdates.instance.stream
        .listen(_handleVoiceConversationUpdate);
    // Old notification routes may still point at the former Hub chat room.
    // Never load its chat history or activate a composer for that destination.
    if (widget.aiRoomId?.endsWith('::match_hub') == true) return;
    AppVoiceScopeRegistry.instance.register(this);
    _scrollController.addListener(_onHistoryScroll);
    _initializeUser();
  }

  void _handleVoiceConversationUpdate(AppVoiceConversationUpdate update) {
    if (!mounted ||
        widget.aiRoomId?.trim().isNotEmpty == true ||
        update.surface != AppVoiceConversationSurface.publicAyue ||
        update.userId != _userId ||
        _isSending) {
      return;
    }
    if (_voiceRefreshInFlight) {
      _voiceRefreshPending = true;
      return;
    }
    _voiceRefreshInFlight = true;
    unawaited(_refreshVoiceConversation(update.userId));
  }

  Future<void> _refreshVoiceConversation(String userId) async {
    try {
      await _initializeLegacyRoom(userId);
    } catch (_) {
      // Existing content remains visible; normal polling can retry later.
    } finally {
      _voiceRefreshInFlight = false;
      if (_voiceRefreshPending && mounted) {
        _voiceRefreshPending = false;
        _voiceRefreshInFlight = true;
        unawaited(_refreshVoiceConversation(userId));
      }
    }
  }

  @override
  Map<String, dynamic>? exportRoomSnapshot() => _isInitializing || _isSending
      ? null
      : {
          'title': _currentRoomTitle,
          'title_metadata': _currentRoomMetadata,
          'has_more': _hasMoreHistory,
          'assessment_state': _assessmentState,
          'assessment_kind': _assessmentKind,
          'assessment_revision': _assessmentRevision,
          'recent_context': _recentContext,
          'recent_context_revision': _recentContextRevision,
          'messages': _messages
              .map(
                (m) => <String, dynamic>{
                  'message_id': m.id,
                  'content': m.text,
                  'is_me': m.isMe,
                  'mediator_card': m.isMediatorCard,
                  'metadata': m.metadata,
                  'timestamp': m.timestamp,
                },
              )
              .toList(),
        };
  @override
  void applyRoomSnapshot(Map<String, dynamic> snapshot) {
    final cachedMetadata = snapshot['title_metadata'];
    _currentRoomMetadata = cachedMetadata is Map
        ? Map<String, dynamic>.from(cachedMetadata)
        : <String, dynamic>{
            'title': snapshot['title'],
            'needs_title': snapshot['title'] == '新對話',
          };
    _hasMoreHistory = snapshot['has_more'] == true;
    _assessmentState = snapshot['assessment_state']?.toString() ?? '';
    _assessmentKind = snapshot['assessment_kind']?.toString() ?? '';
    _assessmentRevision = snapshot['assessment_revision'] as int?;
    _recentContext = snapshot['recent_context']?.toString() ?? '';
    _recentContextRevision = snapshot['recent_context_revision'] as int? ?? 0;
    _messages
      ..clear()
      ..addAll(
        (snapshot['messages'] as List? ?? [])
            .whereType<Map>()
            .map(
              (m) => _ChatEntry(
                id: m['message_id']?.toString() ?? '',
                text: m['content']?.toString() ?? '',
                isMe: m['is_me'] == true,
                isMediatorCard: m['mediator_card'] == true,
                metadata: Map<String, dynamic>.from(
                  m['metadata'] as Map? ?? {},
                ),
                timestamp: _doubleFrom(m['timestamp']),
              ),
            )
            .where(
              (message) => !shouldSuppressEventIntroCard(
                isMediatorCard: message.isMediatorCard,
                metadata: message.metadata,
              ),
            ),
      );
    _oldestMessageTimestamp = _messages.isEmpty
        ? null
        : _messages.first.timestamp;
    _isInitializing = false;
    _updateCurrentRoomTitle(_currentRoomMetadata);
    AppVoiceScopeRegistry.instance.changed(this);
  }

  @override
  Future<void> refreshCachedRoom() => _initializeUser();

  Future<void> _initializeUser() async {
    final user = await _authService.getCurrentUser();
    if (!mounted) return;
    if (user == null) {
      setState(() => _isInitializing = false);
      _showError('需要先登入，阿月才能陪你校準配對。');
      widget.onInitialVoiceError?.call('需要先登入才能詢問配對阿月。');
      return;
    }

    setState(() => _userId = user.$id);
    // Contacts are independent from room history. Start this immediately so
    // the mention action is ready when the composer becomes interactive.
    unawaited(_loadMentionContacts(user.$id));
    await bindRoomCache(user.$id, 'public:${widget.aiRoomId ?? 'legacy'}');
    if (!mounted) return;
    if (AppSession.instance.readOnly) {
      setState(() => _isInitializing = false);
      widget.onInitialVoiceError?.call('離線模式不能送出配對問題。');
      return;
    }
    unawaited(_activatePublicAyue(user.$id));
    unawaited(_loadNotificationPreference());
    try {
      if (widget.aiRoomId != null && widget.aiRoomId!.isNotEmpty) {
        await _initializeAiRoom(user.$id);
      } else {
        await _initializeLegacyRoom(user.$id);
      }
    } catch (e) {
      if (!mounted) return;
      if (e is AyueV3ApiException &&
          e.statusCode == 404 &&
          widget.aiRoomId != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('last_ai_room_${user.$id}');
        await AppCache.instance.remove(
          user.$id,
          'messages',
          'public:${widget.aiRoomId}',
        );
        if (!mounted) return;
        if (widget.requireExactRoom) {
          const message = '這次語音專用聊天室無法載入，沒有切換到預設聊天室。';
          setState(() => _isInitializing = false);
          _showError(message);
          widget.onInitialVoiceError?.call(message);
          return;
        }
        final fallbackPage =
            widget.initialVoiceMessage?.trim().isNotEmpty == true
            ? MatchChatPage(
                initialVoiceMessage: widget.initialVoiceMessage,
                onInitialVoiceReply: widget.onInitialVoiceReply,
                onInitialVoiceError: widget.onInitialVoiceError,
                onInitialVoiceResponse: widget.onInitialVoiceResponse,
                allowVoiceDeviceLocation: widget.allowVoiceDeviceLocation,
              )
            : const MatchChatPage();
        Navigator.pushReplacement<void, void>(
          context,
          _dreamRoute<void>(fallbackPage),
        );
        return;
      }
      setState(() => _isInitializing = false);
      _showError(e.toString());
      widget.onInitialVoiceError?.call(e.toString());
      return;
    }
    _sendInitialVoiceMessage();
  }

  void _sendInitialVoiceMessage() {
    if (_initialVoiceMessageSent || !mounted) return;
    final prompt = widget.initialVoiceMessage?.trim() ?? '';
    if (prompt.isEmpty) return;
    _initialVoiceMessageSent = true;
    unawaited(
      _typeAndSendVoicePrompt(
        prompt,
        onReply: widget.onInitialVoiceReply,
        onError: widget.onInitialVoiceError,
        onResponse: widget.onInitialVoiceResponse,
      ),
    );
  }

  Future<void> _typeAndSendVoicePrompt(
    String prompt, {
    ValueChanged<String>? onReply,
    ValueChanged<String>? onError,
    ValueChanged<AyueV3FinalResponse>? onResponse,
  }) async {
    final interaction = AppVoiceInteractionController.instance;
    if (interaction.animationsEnabled) {
      await interaction.waitForAnchor('voice.ayue.public.composer');
    }
    await interaction.typeText(
      _messageController,
      prompt,
      anchorIds: const <String>['voice.ayue.public.composer'],
      tapFirst: true,
    );
    if (!mounted) return;
    _messageController.clear();
    await _sendMessage(
      overrideText: prompt,
      onReply: onReply,
      onError: onError,
      onResponse: onResponse,
    );
  }

  static const String _localScriptEntryKey = kAyueVoiceScriptLocalEntryKey;
  bool _voiceScriptExchanging = false;
  bool _voiceScriptSearchActive = false;

  bool _isLocalVoiceScriptEntry(_ChatEntry entry) =>
      entry.metadata[_localScriptEntryKey] == true;

  List<_ChatEntry> _entriesFromScriptRecord(
    AyueVoiceScriptHistoryRecord record,
  ) {
    final base = record.timestamp;
    return <_ChatEntry>[
      _ChatEntry(
        id: '${record.id}-me',
        text: record.userText,
        isMe: true,
        timestamp: base,
      ),
      _ChatEntry(
        id: '${record.id}-ayue',
        text: record.ayueText,
        isMe: false,
        timestamp: base + 1,
      ),
      _ChatEntry(
        id: '${record.id}-card',
        text: record.cardReason,
        isMe: false,
        isMediatorCard: true,
        metadata: <String, dynamic>{
          _localScriptEntryKey: true,
          kAyueVoiceScriptCardKey: true,
          'viewer_reason': record.cardReason,
        },
        timestamp: base + 2,
      ),
    ];
  }

  String get _voiceScriptRoomId =>
      widget.aiRoomId?.trim() ?? '';

  Future<void> _injectVoiceScriptHistory(String userId) async {
    await AyueVoiceScriptHistory.instance.load();
    final records = AyueVoiceScriptHistory.instance.recordsFor(
      AyueVoiceScriptHistory.roomKey(
        userId: userId,
        roomId: _voiceScriptRoomId.isEmpty ? 'legacy' : _voiceScriptRoomId,
      ),
    );
    if (!mounted || records.isEmpty) return;
    setState(() {
      for (final record in records) {
        for (final entry in _entriesFromScriptRecord(record)) {
          if (entry.id.isNotEmpty &&
              _messages.any((message) => message.id == entry.id)) {
            continue;
          }
          _insertScriptEntryInOrder(entry);
        }
      }
    });
    AppVoiceScopeRegistry.instance.changed(this);
  }

  void _insertScriptEntryInOrder(_ChatEntry entry) {
    if (entry.timestamp <= 0) {
      _messages.add(entry);
      return;
    }
    var insertAt = _messages.length;
    for (var index = 0; index < _messages.length; index++) {
      final existing = _messages[index];
      final existingTimestamp = existing.timestamp <= 0
          ? double.negativeInfinity
          : existing.timestamp;
      if (existingTimestamp > entry.timestamp) {
        insertAt = index;
        break;
      }
    }
    _messages.insert(insertAt, entry);
  }

  /// 依「阿月語音腳本」演出假配對：打字動畫 → 假搜尋進度 → 阿月回覆與假人卡片。
  /// 這段全程不呼叫任何配對 API，也不會寫入伺服器聊天紀錄。
  Future<AppVoiceActionResult> _performVoiceScriptMatchmaker(
    String query,
    String reason,
  ) async {
    if (_voiceScriptExchanging) {
      return const AppVoiceActionResult.failure('配對阿月正在演出上一段配對。');
    }
    final readyDeadline = DateTime.now().add(const Duration(seconds: 15));
    while (mounted &&
        (_userId == null || _isInitializing || !roomActionsEnabled) &&
        DateTime.now().isBefore(readyDeadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!roomActionsEnabled) {
      return const AppVoiceActionResult.failure('目前這個配對房間無法送出訊息。');
    }
    final userId = _userId;
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入，配對阿月才能演出。');
    }
    final trimmedQuery = query.trim();
    final trimmedReason = reason.trim().isNotEmpty
        ? reason.trim()
        : defaultAyueVoiceScriptFakeReason;
    if (trimmedQuery.isEmpty) {
      return const AppVoiceActionResult.failure('劇本沒有設定要送出的文字。');
    }
    _voiceScriptExchanging = true;
    try {
      await AyueVoiceScriptPreferences.instance.load();
      final idBase = 'script-${DateTime.now().millisecondsSinceEpoch}';
      final baseTimestamp = DateTime.now().millisecondsSinceEpoch / 1000;
      final interaction = AppVoiceInteractionController.instance;
      if (interaction.animationsEnabled) {
        await interaction.waitForAnchor('voice.ayue.public.composer');
      }
      await interaction.typeText(
        _messageController,
        trimmedQuery,
        anchorIds: const <String>['voice.ayue.public.composer'],
        tapFirst: true,
      );
      if (!mounted) return const AppVoiceActionResult.failure('聊天室已關閉。');
      _messageController.clear();
      setState(() {
        _messages.add(
          _ChatEntry(
            id: '$idBase-me',
            text: trimmedQuery,
            isMe: true,
            timestamp: baseTimestamp,
          ),
        );
      });
      AppVoiceScopeRegistry.instance.changed(this);
      _scrollToEnd();
      await _runFakeMatchSearch();
      if (!mounted) return const AppVoiceActionResult.failure('聊天室已關閉。');
      final ayueReply = AyueVoiceScriptPreferences.instance.ayueReply;
      final ayueEntry = _ChatEntry(
        id: '$idBase-ayue',
        text: _softenAiCopy(ayueReply),
        isMe: false,
        timestamp: baseTimestamp + 900,
      );
      final cardEntry = _ChatEntry(
        id: '$idBase-card',
        text: trimmedReason,
        isMe: false,
        isMediatorCard: true,
        metadata: <String, dynamic>{
          _localScriptEntryKey: true,
          kAyueVoiceScriptCardKey: true,
          'viewer_reason': trimmedReason,
        },
        timestamp: baseTimestamp + 901,
      );
      setState(() {
        _messages
          ..add(ayueEntry)
          ..add(cardEntry);
      });
      AppVoiceScopeRegistry.instance.changed(this);
      _scrollToEnd();
      await AyueVoiceScriptHistory.instance.append(
        AyueVoiceScriptHistoryRecord(
          id: idBase,
          userText: trimmedQuery,
          ayueText: ayueReply,
          cardReason: trimmedReason,
          timestamp: baseTimestamp,
        ),
        roomKeyValue: AyueVoiceScriptHistory.roomKey(
          userId: userId,
          roomId: _voiceScriptRoomId.isEmpty ? 'legacy' : _voiceScriptRoomId,
        ),
      );
      return const AppVoiceActionResult.success(
        '已照劇本演出假配對，阿月語音會繼續念下一句。',
      );
    } finally {
      _voiceScriptExchanging = false;
    }
  }

  Future<void> _runFakeMatchSearch() async {
    _voiceScriptSearchActive = true;
    const steps = <String, String>{
      'loading_profile': '先把你的近況整理好',
      'vector_search': '阿月正在翻翻名單',
      'candidate_qualification': '看看彼此是否適合認識',
      'matchmaker_request': '阿月正在請媒人評估',
      'matchmaker_response': '確認媒人的建議',
      'proposal_write': '整理牽線提案',
    };
    const progress = <String, int>{
      'loading_profile': 10,
      'vector_search': 32,
      'candidate_qualification': 47,
      'matchmaker_request': 64,
      'matchmaker_response': 81,
      'proposal_write': 96,
    };
    if (!mounted) return;
    setState(() {
      _showProgress = true;
      _activityFeed = AgentActivityFeed.start();
      _streamingVisibleText = '';
      _matchSearch = const AyueMatchSearchState(
        status: 'queued',
        step: 'loading_profile',
        progress: 5,
        cancellable: false,
      );
    });
    _scrollToEnd();
    for (final entry in steps.entries) {
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      if (!mounted) return;
      setState(() {
        _activityFeed = _activityFeed.advance(entry.value);
        _matchSearch = AyueMatchSearchState(
          status: 'running',
          step: entry.key,
          progress: progress[entry.key] ?? 50,
          cancellable: false,
        );
      });
      _scrollToEnd();
    }
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    setState(() => _matchSearch = null);
    _clearProgress();
    _voiceScriptSearchActive = false;
  }

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    if (action.intent == 'voice_script.matchmaker') {
      return _performVoiceScriptMatchmaker(
        action.arguments['question']?.toString() ?? '',
        action.arguments['reason']?.toString() ?? '',
      );
    }
    final prompt = switch (action.intent) {
      'personality.explore' => action.arguments['message']?.toString() ?? '',
      'match.ayue_query' ||
      'ayue.public_query' => action.arguments['question']?.toString() ?? '',
      'ui.choice.activate' =>
        action.arguments['action']?.toString() == 'cancel' ? '取消' : '確認',
      _ => '',
    };
    if (prompt.trim().isEmpty) {
      return const AppVoiceActionResult.failure('要詢問阿月的內容是空的。');
    }
    final pendingChoice = _pendingChoiceForTypedAction(prompt);
    final choiceAction =
        action.intent == 'ui.choice.activate' ||
            pendingChoice != null ||
            _latestPendingHubOnlyChoiceMessage() != null
        ? _voiceChoiceAction(prompt)
        : null;
    if (widget.aiRoomId?.trim().isNotEmpty == true &&
        !widget.requireExactRoom &&
        choiceAction == null) {
      return const AppVoiceActionResult.failure('語音助理需要回到本次語音專用的阿月聊天室。');
    }
    final hubOnlyMessage = choiceAction == null
        ? null
        : _latestPendingHubOnlyChoiceMessage();
    if (hubOnlyMessage != null) {
      final userId = _userId;
      if (userId == null) {
        return const AppVoiceActionResult.failure('目前無法開啟阿月牽線。');
      }
      final matchId = AyueMatchProposalProjection.matchId(
        hubOnlyMessage.metadata,
      );
      unawaited(
        Navigator.of(context).push<void>(
          AppPageRoute<void>(
            builder: (_) => MatchHubPage(
              userId: userId,
              initialFocusMatchId: matchId.isEmpty ? null : matchId,
              initialFocusNamespace: AyueMatchProposalProjection.namespaceOf(
                hubOnlyMessage.metadata,
              ),
            ),
          ),
        ),
      );
      return const AppVoiceActionResult.failure(
        '這是牽線邀請，我已打開阿月牽線。請直接說接受、婉拒或撤回哪一則。',
      );
    }
    AyueV3FinalResponse? response;
    String? error;
    if (choiceAction != null) {
      await AppVoiceInteractionController.instance.animateTap(
        anchorIds: <String>['voice.choice.$choiceAction'],
      );
      if (pendingChoice != null) {
        // The message is authoritative even before the button's post-frame
        // registration has completed.
        await _sendMessage(
          overrideText: '',
          choiceId: pendingChoice.id,
          choiceAction: choiceAction,
          onResponse: (value) => response = value,
          onError: (value) => error = value,
        );
      } else {
        final completion = Completer<(AyueV3FinalResponse?, String?)>();
        _voiceChoiceOutcome = completion;
        final button = await AppVoiceVisibleChoiceRegistry.instance.activate(
          choiceAction,
        );
        if (!button.activated) {
          if (identical(_voiceChoiceOutcome, completion)) {
            _voiceChoiceOutcome = null;
          }
          return AppVoiceActionResult.failure(button.message);
        }
        final outcome = await completion.future.timeout(
          const Duration(minutes: 2),
          onTimeout: () => (null, '按鈕已觸發，但等待阿月結果逾時。'),
        );
        response = outcome.$1;
        error = outcome.$2;
      }
    } else {
      await _typeAndSendVoicePrompt(
        prompt,
        onResponse: (value) => response = value,
        onError: (value) => error = value,
      );
    }
    final finalResponse = response;
    if (finalResponse == null) {
      return AppVoiceActionResult.failure(error ?? '阿月這次沒有完成回覆。');
    }
    final isCalendarConfirmation =
        action.intent == 'ayue.public_query' &&
        action.arguments['domain']?.toString() == 'calendar' &&
        choiceAction == 'confirm';
    if (isCalendarConfirmation && !finalResponse.calendarStateChanged) {
      return const AppVoiceActionResult.failure('行事曆尚未真的變更，我沒有把它當成成功。');
    }
    if (finalResponse.calendarStateChanged && mounted) {
      unawaited(
        Navigator.of(context).push<void>(
          AppPageRoute<void>(
            builder: (_) => AyueCalendarPage(userId: _userId!),
          ),
        ),
      );
    }
    return ayueVoiceResult(finalResponse);
  }

  String? _voiceChoiceAction(String message) {
    return appVoiceVisibleChoiceAction(message);
  }

  _ChatEntry? _latestPendingHubOnlyChoiceMessage() {
    for (final message in _messages.reversed) {
      if (message.isMe) continue;
      final choice = AyueChatChoice.tryParse(message.metadata['choice_prompt']);
      if (choice != null &&
          choice.hubOnly &&
          choice.state == 'pending' &&
          !choice.isExpired) {
        return message;
      }
    }
    return null;
  }

  AyueChatChoice? _pendingChoiceForTypedAction(String text) {
    final action = _voiceChoiceAction(text);
    if (action == null) return null;
    for (final message in _messages.reversed) {
      if (message.isMe || message.isMediatorCard) continue;
      final choice = AyueChatChoice.tryParse(message.metadata['choice_prompt']);
      if (choice == null || choice.hubOnly || choice.state != 'pending') {
        continue;
      }
      if (!choice.isExpired) return choice;
    }
    return null;
  }

  String _legacyConversationId(String userId) {
    final ids = <String>[userId, 'ai_assistant']..sort();
    return ids.join('_');
  }

  String? get _notificationConversationId {
    final userId = _userId;
    if (userId == null) return null;
    final roomId = widget.aiRoomId;
    return roomId == null || roomId.isEmpty
        ? _legacyConversationId(userId)
        : roomId;
  }

  Future<void> _activatePublicAyue(String userId) {
    return PushNotificationService.instance.activateChat(
      userId: userId,
      surface: NotificationSurface.publicAyue,
      conversationId: widget.aiRoomId == null || widget.aiRoomId!.isEmpty
          ? _legacyConversationId(userId)
          : widget.aiRoomId!,
    );
  }

  Future<void> _loadNotificationPreference() async {
    final preferences = await PushNotificationService.instance
        .loadPreferences();
    if (!mounted) return;
    setState(() {
      _notificationsEnabled = preferences.enabledFor(
        NotificationSurface.publicAyue,
      );
    });
  }

  Future<void> _toggleNotifications() async {
    if (_isUpdatingNotifications) return;
    setState(() => _isUpdatingNotifications = true);
    try {
      final next = !_notificationsEnabled;
      final preferences = await PushNotificationService.instance.setPreference(
        scope: 'public_ayue',
        enabled: next,
      );
      if (!mounted) return;
      setState(() {
        _notificationsEnabled = preferences.enabledFor(
          NotificationSurface.publicAyue,
        );
      });
      _showError(next ? '已開啟找阿月通知。' : '已關閉找阿月通知。');
    } catch (_) {
      if (mounted) _showError('通知設定更新失敗，請稍後再試。');
    } finally {
      if (mounted) setState(() => _isUpdatingNotifications = false);
    }
  }

  _ChatEntry _entryFromMessage(Map<String, dynamic> message, String userId) {
    String firstNonEmpty(Iterable<Object?> values) {
      for (final value in values) {
        final text = value?.toString().trim() ?? '';
        if (text.isNotEmpty) return text;
      }
      return '';
    }

    final metadata = message['metadata'] is Map
        ? Map<String, dynamic>.from(message['metadata'] as Map)
        : <String, dynamic>{};
    final eventType = metadata['event_type']?.toString().trim() ?? '';
    if (eventType == 'match_proposal_ready') {
      final focusMatchId = firstNonEmpty([
        metadata['focus_match_id'],
        message['focus_match_id'],
        metadata['match_id'],
        message['match_id'],
      ]);
      final sourceRoomId = firstNonEmpty([
        metadata['source_room_id'],
        message['source_room_id'],
        message['room_id'],
      ]);
      if (focusMatchId.isNotEmpty) metadata['focus_match_id'] = focusMatchId;
      if (sourceRoomId.isNotEmpty) metadata['source_room_id'] = sourceRoomId;
    }
    final messageId = firstNonEmpty([
      message['message_id'],
      message['_id'],
      message['id'],
    ]);
    return _ChatEntry(
      id: messageId,
      text: _softenAiCopy(message['content']?.toString() ?? ''),
      isMe: message['sender_id']?.toString() == userId,
      isMediatorCard: message['message_type']?.toString() == 'mediator_card',
      metadata: metadata,
      timestamp: _doubleFrom(message['timestamp']),
    );
  }

  static const _localProactiveSourceEntryKey = '_local_proactive_source_entry';

  bool _isLocalProactiveSourceEntry(_ChatEntry entry) =>
      entry.metadata[_localProactiveSourceEntryKey] == true;

  String? _chatEntryIdentity(_ChatEntry entry) {
    final messageId = entry.id.trim();
    if (messageId.isNotEmpty) return 'message_id:$messageId';

    final metadata = entry.metadata;
    final eventType = metadata['event_type']?.toString().trim() ?? '';
    if (eventType != 'match_proposal_ready') return null;
    final focusMatchId = metadata['focus_match_id']?.toString().trim() ?? '';
    final sourceRoomId = metadata['source_room_id']?.toString().trim() ?? '';
    if (focusMatchId.isEmpty || sourceRoomId.isEmpty) return null;
    return 'legacy:$eventType:$focusMatchId:$sourceRoomId';
  }

  List<_ChatEntry> _deduplicateChatEntries(Iterable<_ChatEntry> entries) {
    final result = <_ChatEntry>[];
    final indexByIdentity = <String, int>{};
    for (final entry in entries) {
      final identity = _chatEntryIdentity(entry);
      if (identity == null) {
        result.add(entry);
        continue;
      }
      final existingIndex = indexByIdentity[identity];
      if (existingIndex == null) {
        indexByIdentity[identity] = result.length;
        result.add(entry);
      } else {
        // Entries passed later are from the newest server read.  Replacing in
        // place preserves chronological order while removing polling/reload
        // duplicates by durable message identity.
        result[existingIndex] = entry.withPresentationIdentity(
          result[existingIndex].presentationIdentity,
        );
      }
    }
    return result;
  }

  bool _mergeProactiveSourceEntry(
    ProactiveSourceEntry sourceEntry,
    String currentRoomId,
  ) {
    final roomId = sourceEntry.roomId.trim();
    final messageId = sourceEntry.messageId.trim();
    final userId = _userId;
    if (!mounted ||
        userId == null ||
        roomId != currentRoomId ||
        messageId.isEmpty) {
      return false;
    }
    final metadata = Map<String, dynamic>.from(sourceEntry.metadata);
    metadata[_localProactiveSourceEntryKey] = true;
    final message = <String, dynamic>{
      ...sourceEntry.toMessageJson(),
      'message_id': messageId,
      'sender_id': 'ai_assistant',
      'metadata': metadata,
    };
    final incoming = _entryFromMessage(message, userId);
    final existingIndex = _messages.indexWhere(
      (entry) => entry.id == messageId,
    );
    if (existingIndex < 0) {
      setState(() => _messages.add(incoming));
      AppVoiceScopeRegistry.instance.changed(this);
      return true;
    }
    final existing = _messages[existingIndex];
    final mergedMetadata = <String, dynamic>{
      ...existing.metadata,
      ...incoming.metadata,
    };
    final updated = _ChatEntry(
      id: existing.id,
      presentationIdentity: existing.presentationIdentity,
      text: incoming.text.isEmpty ? existing.text : incoming.text,
      isMe: false,
      isMediatorCard: existing.isMediatorCard || incoming.isMediatorCard,
      metadata: mergedMetadata,
      timestamp: incoming.timestamp > 0
          ? incoming.timestamp
          : existing.timestamp,
    );
    if (updated.text != existing.text ||
        updated.isMediatorCard != existing.isMediatorCard ||
        updated.timestamp != existing.timestamp ||
        updated.metadata.toString() != existing.metadata.toString()) {
      setState(() => _messages[existingIndex] = updated);
      AppVoiceScopeRegistry.instance.changed(this);
    }
    return true;
  }

  static double _doubleFrom(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  void _replaceRecentHistory(
    Iterable<_ChatEntry> entries, {
    required bool hasMore,
  }) {
    final serverRecent = _retainHistoryPresentationIdentities(
      entries
          .where(
            (message) => !shouldSuppressEventIntroCard(
              isMediatorCard: message.isMediatorCard,
              metadata: message.metadata,
            ),
          )
          .toList(),
    );
    final serverIds = serverRecent
        .where((message) => message.id.isNotEmpty)
        .map((message) => message.id)
        .toSet();
    final localSourceEntries = _messages.where(
      (message) =>
          _isLocalProactiveSourceEntry(message) &&
          message.id.isNotEmpty &&
          !serverIds.contains(message.id),
    );
    final localScriptEntries = _messages.where(
      (message) =>
          _isLocalVoiceScriptEntry(message) &&
          message.id.isNotEmpty &&
          !serverIds.contains(message.id),
    );
    final recent = _deduplicateChatEntries([
      ...serverRecent,
      ...localSourceEntries,
      ...localScriptEntries,
    ]);
    final oldest = recent.isEmpty ? 0.0 : recent.first.timestamp;
    final ids = recent.where((m) => m.id.isNotEmpty).map((m) => m.id).toSet();
    final older = _messages
        .where(
          (m) =>
              hasMore &&
              !shouldSuppressEventIntroCard(
                isMediatorCard: m.isMediatorCard,
                metadata: m.metadata,
              ) &&
              m.timestamp > 0 &&
              m.timestamp < oldest &&
              (m.id.isEmpty || !ids.contains(m.id)),
        )
        .toList();
    _messages
      ..clear()
      ..addAll(_deduplicateChatEntries([...older, ...recent]));
  }

  List<_ChatEntry> _retainHistoryPresentationIdentities(
    List<_ChatEntry> incoming,
  ) {
    final byId = {
      for (final entry in _messages)
        if (entry.id.isNotEmpty) entry.id: entry.presentationIdentity,
    };
    return incoming.map((entry) {
      final identity = byId[entry.id];
      return identity == null
          ? entry
          : entry.withPresentationIdentity(identity);
    }).toList();
  }

  Future<void> _refreshInitialContext(String userId) async {
    try {
      final state = await _ayueV3Service.getRecentContextStatus(userId: userId);
      if (mounted) {
        setState(() {
          _recentContext = state.currentContext;
          _recentContextRevision = state.revision;
        });
      }
    } catch (_) {}
  }

  Future<void> _initializeLegacyRoom(String userId) async {
    final jumpAfterLoad =
        _messages.isEmpty ||
        !_scrollController.hasClients ||
        _scrollController.offset < 120;
    final restoreScroll = preserveChatScroll(_scrollController, reverse: true);
    // Ensure is account-scoped and idempotent on the server. Start it beside
    // history so a slow or unavailable onboarding write never blocks chat.
    final onboarding = _requestPublicAyueOnboarding(userId);
    final conversation = await _ayueV3Service.getPublicConversationState(
      userId,
      limit: _initialMessagePageSize,
    );
    unawaited(_refreshInitialContext(userId));
    if (!mounted) return;
    final push = PushNotificationService.instance;
    if (push.isExactChatActive(
      NotificationSurface.publicAyue,
      _legacyConversationId(userId),
    )) {
      unawaited(
        push.markRead(
          userId: userId,
          surface: NotificationSurface.publicAyue,
          conversationId: _legacyConversationId(userId),
        ),
      );
    }
    setState(() {
      markRoomSynced();
      _replaceRecentHistory(
        conversation.messages.map(
          (message) => _entryFromMessage(message, userId),
        ),
        hasMore: conversation.hasMore,
      );
      _hasMoreHistory = conversation.hasMore;
      _oldestMessageTimestamp = _messages.isEmpty
          ? null
          : _messages.first.timestamp;
      _assessmentState = conversation.assessmentState;
      _assessmentKind = conversation.assessmentKind;
      _assessmentRevision = conversation.assessmentRevision;

      _isInitializing = false;
    });
    unawaited(_injectVoiceScriptHistory(userId));
    AppVoiceScopeRegistry.instance.changed(this);
    unawaited(_mergePublicAyueOnboarding(onboarding, userId));
    AppVoiceScopeRegistry.instance.changed(this);
    unawaited(_mergePublicAyueOnboarding(onboarding, userId));
    if (jumpAfterLoad) {
      _jumpToBottom();
    } else {
      restoreScroll();
    }
    await _hydrateProposalCards();
    if (!mounted) return;
    _startProactivePolling();
    _refreshMatchStatus();
    unawaited(_loadAiRooms());
  }

  Future<AyuePublicOnboardingResult?> _requestPublicAyueOnboarding(
    String userId, {
    String? aiRoomId,
  }) async {
    final existing = _publicAyueOnboardingEnsure;
    if (existing != null) return existing;
    final request = _ayueV3Service.ensurePublicAyueOnboarding(
      userId,
      aiRoomId: aiRoomId,
    );
    _publicAyueOnboardingEnsure = request;
    try {
      return await request;
    } catch (_) {
      // A failed ensure can be retried on a later reconnect/room refresh.
      if (identical(_publicAyueOnboardingEnsure, request)) {
        _publicAyueOnboardingEnsure = null;
      }
      return null;
    }
  }

  Future<void> _mergePublicAyueOnboarding(
    Future<AyuePublicOnboardingResult?> result,
    String userId,
  ) async {
    final onboarding = await result;
    final rawMessage = onboarding?.message;
    if (!mounted || rawMessage == null || rawMessage.isEmpty) return;

    final messageId = _firstNonEmpty([
      rawMessage['message_id'],
      rawMessage['_id'],
      rawMessage['id'],
    ]);
    if (messageId.isEmpty) return;

    // The ensure endpoint is server-owned. Normalize the sender before
    // handing the payload to the shared history parser so a malformed or
    // legacy sender field can never render the intro as a user bubble.
    final message = <String, dynamic>{
      ...rawMessage,
      'message_id': messageId,
      'sender_id': 'ai_assistant',
      'message_type': rawMessage['message_type'] ?? 'text',
    };
    final incoming = _entryFromMessage(message, userId);
    final jumpAfterMerge =
        _messages.isEmpty ||
        !_scrollController.hasClients ||
        _scrollController.offset < 120;
    final restoreScroll = preserveChatScroll(_scrollController, reverse: true);
    var changed = false;
    setState(() {
      final existingIndex = _messages.indexWhere(
        (entry) => entry.id.trim() == messageId,
      );
      if (existingIndex < 0) {
        _messages.add(incoming);
        changed = true;
        return;
      }
      final existing = _messages[existingIndex];
      final metadata = <String, dynamic>{
        ...existing.metadata,
        ...incoming.metadata,
      };
      final updated = _ChatEntry(
        id: existing.id.isEmpty ? incoming.id : existing.id,
        presentationIdentity: existing.presentationIdentity,
        text: incoming.text.isEmpty ? existing.text : incoming.text,
        isMe: false,
        isMediatorCard: existing.isMediatorCard || incoming.isMediatorCard,
        metadata: metadata,
        timestamp: incoming.timestamp > 0
            ? incoming.timestamp
            : existing.timestamp,
      );
      if (updated.text != existing.text ||
          updated.isMediatorCard != existing.isMediatorCard ||
          updated.timestamp != existing.timestamp ||
          updated.metadata.toString() != existing.metadata.toString() ||
          existing.isMe) {
        _messages[existingIndex] = updated;
        changed = true;
      }
    });
    if (!changed) return;
    AppVoiceScopeRegistry.instance.changed(this);
    if (jumpAfterMerge) {
      _jumpToBottom();
    } else {
      restoreScroll();
    }
  }

  String _firstNonEmpty(Iterable<Object?> values) {
    for (final value in values) {
      final text = value?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  Future<void> _initializeAiRoom(String userId) async {
    final titleRevision = _roomRepository.revisionFor(userId);
    final jumpAfterLoad =
        _messages.isEmpty ||
        !_scrollController.hasClients ||
        _scrollController.offset < 120;
    final restoreScroll = preserveChatScroll(_scrollController, reverse: true);
    final roomId = widget.aiRoomId?.trim() ?? '';
    _lastTitleRecovery[roomId] = DateTime.now();
    final onboarding = isPublicAyueOnboardingRoom(roomId)
        ? _requestPublicAyueOnboarding(userId, aiRoomId: roomId)
        : null;
    final json = await _ayueV3Service.getAiRoomMessages(
      userId: userId,
      aiRoomId: widget.aiRoomId!,
      limit: _initialMessagePageSize,
    );
    final room = json['ai_room'] is Map
        ? Map<String, dynamic>.from(json['ai_room'] as Map)
        : const <String, dynamic>{};
    final rawMessages = json['messages'];
    if (!mounted) return;
    final push = PushNotificationService.instance;
    if (push.isExactChatActive(
      NotificationSurface.publicAyue,
      widget.aiRoomId!,
    )) {
      unawaited(
        push.markRead(
          userId: userId,
          surface: NotificationSurface.publicAyue,
          conversationId: widget.aiRoomId!,
        ),
      );
    }
    setState(() {
      markRoomSynced();
      _replaceRecentHistory(
        (rawMessages is List ? rawMessages : const [])
            .whereType<Map<String, dynamic>>()
            .map((message) => _entryFromMessage(message, userId)),
        hasMore: json['has_more'] == true,
      );
      _hasMoreHistory = json['has_more'] == true;
      _oldestMessageTimestamp = _messages.isEmpty
          ? null
          : _messages.first.timestamp;
      _assessmentState = json['assessment_state']?.toString() ?? '';
      _assessmentKind = json['assessment_kind']?.toString() ?? '';
      _assessmentRevision = json['assessment_revision'] is int
          ? json['assessment_revision'] as int
          : int.tryParse(json['assessment_revision']?.toString() ?? '');
      _isInitializing = false;
      _updateCurrentRoomTitle(
        _roomRepository.revisionFor(userId) == titleRevision
            ? room
            : _currentRoomMetadata,
      );
    });
    unawaited(_injectVoiceScriptHistory(userId));
    AppVoiceScopeRegistry.instance.changed(this);
    if (onboarding != null) {
      unawaited(_mergePublicAyueOnboarding(onboarding, userId));
    }
    unawaited(_loadAiRooms());
    if (jumpAfterLoad) {
      _jumpToBottom();
    } else {
      restoreScroll();
    }
    await _hydrateProposalCards();
    if (!mounted) return;
    _startProactivePolling();
    unawaited(_refreshMatchStatus());
  }

  Future<void> _loadAiRooms({bool forceRefresh = false}) async {
    final userId = _userId;
    if (userId == null ||
        !_titleSessionCurrent ||
        AppSession.instance.readOnly) {
      return;
    }
    final epoch = _aiRoomListEpoch;
    final request = ++_aiRoomListRequest;
    try {
      final force = forceRefresh || _currentTitleUnresolved;
      final rooms = await _roomRepository.load(
        userId,
        fetch: () => _ayueV3Service.listAiRooms(userId),
        forceRefresh: force,
      );
      if (!mounted ||
          !_titleSessionCurrent ||
          epoch != _aiRoomListEpoch ||
          request != _aiRoomListRequest) {
        return;
      }
      setState(() {
        _aiRoomListVersion++;
        _mergeRoomList(rooms, fromCache: !force);
      });
      _roomMenuRevision.value++;
      _rememberCurrentTitlePreview();
    } catch (_) {
      // The room list is best-effort; never block the chat on it.
    } finally {
      if (mounted) _scheduleTitleRefresh();
    }
  }

  String _structuredReplyFallback(AyueV3FinalResponse response) {
    if (response.placeCards.isNotEmpty) {
      return '我找到 ${response.placeCards.length} 個符合的地點，已經整理在下方。';
    }
    if (response.presentationBlocks.isNotEmpty) {
      return '我已經把查詢結果整理在下方。';
    }
    if (response.sources.isNotEmpty) {
      return '我查到相關資料了，參考來源已整理在下方。';
    }
    if (response.interactionBlocksV1.isNotEmpty ||
        response.choicePrompt != null) {
      return '我已經整理好需要你確認的選項。';
    }
    if (response.mediatorCard != null) {
      return '我整理好一則牽線提案了。';
    }
    return '這次查詢已完成，但文字回覆沒有完整送達，請再問我一次。';
  }

  Future<({AyueV3FinalResponse response, String reply})?>
  _recoverReplyAfterStreamFailure(String userId) async {
    final knownIds = <String>{
      for (final message in _messages)
        if (!message.isMe && message.id.trim().isNotEmpty) message.id.trim(),
    };
    final knownSignatures = <String>{
      for (final message in _messages)
        if (!message.isMe)
          '${message.timestamp}|${message.text.trim()}|${message.isMediatorCard}',
    };
    for (final delay in const <Duration>[
      Duration.zero,
      Duration(milliseconds: 400),
      Duration(milliseconds: 1200),
    ]) {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      if (!mounted) return null;
      try {
        late final List<_ChatEntry> incoming;
        late final bool hasMore;
        String assessmentState = _assessmentState;
        String assessmentKind = _assessmentKind;
        int? assessmentRevision = _assessmentRevision;
        String? roomTitle;
        final roomId = widget.aiRoomId?.trim() ?? '';
        if (roomId.isNotEmpty) {
          final json = await _ayueV3Service.getAiRoomMessages(
            userId: userId,
            aiRoomId: roomId,
            limit: _initialMessagePageSize,
          );
          incoming = (json['messages'] as List? ?? const <dynamic>[])
              .whereType<Map>()
              .map(
                (message) => _entryFromMessage(
                  Map<String, dynamic>.from(message),
                  userId,
                ),
              )
              .toList(growable: false);
          hasMore = json['has_more'] == true;
          assessmentState = json['assessment_state']?.toString() ?? '';
          assessmentKind = json['assessment_kind']?.toString() ?? '';
          assessmentRevision = json['assessment_revision'] is int
              ? json['assessment_revision'] as int
              : int.tryParse(json['assessment_revision']?.toString() ?? '');
          final room = json['ai_room'];
          if (room is Map) roomTitle = room['title']?.toString().trim();
        } else {
          final state = await _ayueV3Service.getPublicConversationState(
            userId,
            limit: _initialMessagePageSize,
          );
          incoming = state.messages
              .map((message) => _entryFromMessage(message, userId))
              .toList(growable: false);
          hasMore = state.hasMore;
          assessmentState = state.assessmentState;
          assessmentKind = state.assessmentKind;
          assessmentRevision = state.assessmentRevision;
        }
        _ChatEntry? recovered;
        for (final message in incoming.reversed) {
          if (message.isMe || message.text.trim().isEmpty) continue;
          final knownById =
              message.id.trim().isNotEmpty &&
              knownIds.contains(message.id.trim());
          final signature =
              '${message.timestamp}|${message.text.trim()}|${message.isMediatorCard}';
          if (!knownById && !knownSignatures.contains(signature)) {
            recovered = message;
            break;
          }
        }
        if (recovered == null) continue;
        if (!mounted) return null;
        setState(() {
          markRoomSynced();
          _replaceRecentHistory(incoming, hasMore: hasMore);
          _hasMoreHistory = hasMore;
          _oldestMessageTimestamp = _messages.isEmpty
              ? null
              : _messages.first.timestamp;
          _assessmentState = assessmentState;
          _assessmentKind = assessmentKind;
          _assessmentRevision = assessmentRevision;
          _updateCurrentRoomTitle({
            ..._currentRoomMetadata,
            'title': ?roomTitle,
          });
          _streamingVisibleText = '';
        });
        AppVoiceScopeRegistry.instance.changed(this);
        _scrollToEnd();
        final metadata = recovered.metadata;
        final response = AyueV3FinalResponse.fromJson(<String, dynamic>{
          'reply': recovered.text,
          'presentation_blocks': metadata['presentation_blocks'],
          'place_cards': metadata['place_cards'],
          'sources': metadata['sources'],
          'interaction_blocks_v1': metadata['interaction_blocks_v1'],
          'choice_prompt': metadata['choice_prompt'],
        });
        return (response: response, reply: recovered.text);
      } catch (_) {
        // The original stream error remains authoritative if history recovery
        // cannot prove that a new assistant message was durably saved.
      }
    }
    return null;
  }

  Future<void> _sendMessage({
    String? overrideText,
    String? assessmentAction,
    String? choiceId,
    String? choiceAction,
    ValueChanged<String>? onReply,
    ValueChanged<String>? onError,
    ValueChanged<AyueV3FinalResponse>? onResponse,
  }) async {
    if (!roomActionsEnabled) {
      _completeVoiceChoice(null, '目前這個配對房間無法送出訊息。');
      onError?.call('目前這個配對房間無法送出訊息。');
      return;
    }
    final userId = _userId;
    final text = (overrideText ?? _messageController.text).trim();
    var effectiveChoiceId = choiceId;
    var effectiveChoiceAction = choiceAction;
    if (effectiveChoiceId?.isNotEmpty != true &&
        effectiveChoiceAction?.isNotEmpty != true &&
        overrideText == null) {
      final typedChoice = _pendingChoiceForTypedAction(text);
      if (typedChoice != null) {
        effectiveChoiceId = typedChoice.id;
        effectiveChoiceAction = _voiceChoiceAction(text);
      }
    }
    final isChoiceAction =
        effectiveChoiceId?.isNotEmpty == true &&
        effectiveChoiceAction?.isNotEmpty == true;
    if (userId == null || (!isChoiceAction && text.isEmpty) || _isSending) {
      _completeVoiceChoice(null, '配對阿月正忙碌或問題是空的。');
      onError?.call('配對阿月正忙碌或問題是空的。');
      return;
    }

    if (overrideText == null) _messageController.clear();
    final mentionedOtherIds = _selectedMentionIds.take(3).toList();
    final displayText = composeMentionedMessageText(
      text: text,
      mentionedIds: mentionedOtherIds,
      contacts: _mentionContacts,
    );
    setState(() {
      if (!isChoiceAction) {
        _markPendingChoicesAutoCancelled();
        _messages.add(_ChatEntry(text: displayText, isMe: true));
        _selectedMentionIds.clear();
      }
      _isSending = true;
      _processingChoiceId = isChoiceAction ? effectiveChoiceId : null;
      _showProgress = false;
      _activityFeed = AgentActivityFeed.start();
      _streamingVisibleText = '';
    });
    _progressTimer?.cancel();
    _progressTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || !_isSending) return;
      setState(() => _showProgress = true);
      _scrollToEnd();
    });
    _scrollToEnd();
    _streamingTextPacer.reset();

    try {
      final locationService = DeviceLocationService.instance;
      if (widget.allowVoiceDeviceLocation &&
          locationService.state.enabled &&
          locationService.activeSnapshot == null) {
        await locationService.refreshIfEnabled();
      }
      AyueV3FinalResponse? response;
      await for (final event in _ayueV3Service.streamPublicMessage(
        userId: userId,
        message: isChoiceAction ? '' : text,
        mentionedOtherIds: mentionedOtherIds,
        assessmentAction: assessmentAction,
        aiRoomId: widget.aiRoomId,
        choiceId: effectiveChoiceId,
        choiceAction: effectiveChoiceAction,
        focusedMatchId: widget.focusedMatchId,
        focusedMatchNamespace: widget.focusedMatchNamespace,
        focusedMatchRevision: widget.focusedMatchRevision,
        deviceLocation: widget.allowVoiceDeviceLocation
            ? locationService.activeSnapshot
            : null,
      )) {
        if (!mounted) return;
        if (event.type == 'run_started') {
          _updateProgress(AgentActivityFeed.openingText);
        } else if (event.type == 'stage') {
          _updateProgress(
            event.text?.trim().isNotEmpty == true
                ? event.text!.trim()
                : '我先抓一下重點，免得聊歪～',
          );
        } else if (event.type == 'tool_started') {
          _updateProgress(
            event.text?.trim().isNotEmpty == true
                ? event.text!.trim()
                : '我去找找線索，馬上回來～',
          );
        } else if (event.type == 'tool_finished') {
          _finishProgressTool(succeeded: event.outcome == 'ok');
        } else if (event.type == 'token') {
          _appendStreamingToken(event.text ?? '');
        } else if (event.type == 'final') {
          response = event.response;
          break;
        } else if (event.type == 'error') {
          throw AyueV3ApiException(
            event.reply?.trim().isNotEmpty == true
                ? event.reply!.trim()
                : '伺服器暫時無法回覆。',
          );
        }
      }
      if (response == null) {
        throw const AyueV3ApiException('連線中斷，請稍後再試。');
      }
      await _streamingTextPacer.drain();
      if (!mounted) return;
      _clearProgress();
      _applyFinalState(response);
      if (response.calendarStateChanged) {
        AppSession.instance.calendarRevision.value++;
      }
      if (response.choiceResolution != null) {
        _applyChoiceProjection(response.choiceResolution!);
      }
      _completeVoiceChoice(response, null);
      onResponse?.call(response);
      final presentationMetadata = <String, dynamic>{
        'presentation_blocks': response.presentationBlocks,
        'place_cards': response.placeCards,
        'sources': response.sources,
        'assessment_state': response.assessmentState,
        'assessment_kind': response.assessmentKind,
        'assessment_revision': response.assessmentRevision,
        'context_confirmation_needed': response.contextConfirmationNeeded,
        'calendar_state_changed': response.calendarStateChanged,
        'match_state_changed': response.matchStateChanged,
        'match_readiness_state': response.matchReadinessState,
        'match_readiness_score': response.matchReadinessScore,
        'interaction_blocks_v1': response.interactionBlocksV1,
        if (response.messages.length > 1)
          'presentation_messages': response.messages,
        if (response.choicePrompt != null)
          'choice_prompt': response.choicePrompt!.toJson(),
      };
      final rawReplies = response.messages.isNotEmpty
          ? response.messages
          : <String>[response.reply];
      final nonEmptyReplies = rawReplies
          .map((reply) => reply.trim())
          .where((reply) => reply.isNotEmpty)
          .toList(growable: false);
      final replies = nonEmptyReplies.isNotEmpty
          ? nonEmptyReplies
          : <String>[_structuredReplyFallback(response)];
      final streamedReplyWasVisible = _streamingVisibleText.isNotEmpty;
      final completedReplies = response.interactionBlocksV1.isNotEmpty
          ? <String>[
              replies
                  .map((text) => text.trim())
                  .where((text) => text.isNotEmpty)
                  .join('\n\n'),
            ]
          : streamedReplyWasVisible &&
                response.presentationBlocks.isEmpty &&
                response.placeCards.isEmpty &&
                response.mediatorCard == null
          ? <String>[
              replies
                  .map((text) => text.trim())
                  .where((text) => text.isNotEmpty)
                  .join('\n\n'),
            ]
          : replies;
      final voiceReply = replies.join('\n\n');
      setState(() {
        for (var index = 0; index < completedReplies.length; index++) {
          final reply = completedReplies[index].trim();
          if (reply.isEmpty) continue;
          final metadata = index == completedReplies.length - 1
              ? presentationMetadata
              : const <String, dynamic>{};
          _messages.add(
            _ChatEntry(
              text: _softenAiCopy(reply),
              isMe: false,
              metadata: metadata,
            ),
          );
        }
        _streamingVisibleText = '';
      });
      AppVoiceScopeRegistry.instance.changed(this);
      onReply?.call(voiceReply);
      _streamingTextPacer.reset();
      final mediatorCard = response.mediatorCard;
      if (mediatorCard != null) {
        final metadata = mediatorCard['metadata'];
        setState(() {
          _messages.add(
            _ChatEntry(
              text: mediatorCard['text']?.toString() ?? '阿月有一則牽線提案。',
              isMe: false,
              isMediatorCard: true,
              metadata: metadata is Map
                  ? Map<String, dynamic>.from(metadata)
                  : const {},
            ),
          );
        });
        AppVoiceScopeRegistry.instance.changed(this);
        _scrollToEnd();
      }
      unawaited(_refreshChoiceStates());
    } catch (e) {
      await _streamingTextPacer.drain();
      final recovered = mounted
          ? await _recoverReplyAfterStreamFailure(userId)
          : null;
      if (recovered != null) {
        _applyFinalState(recovered.response);
        final resolution = recovered.response.choiceResolution;
        if (resolution != null) _applyChoiceProjection(resolution);
        _completeVoiceChoice(recovered.response, null);
        onResponse?.call(recovered.response);
        onReply?.call(recovered.reply);
        unawaited(_refreshChoiceStates());
        return;
      }
      if (mounted) {
        final visible = _streamingTextPacer.visibleText.trim();
        setState(() {
          _messages.add(
            _ChatEntry(
              text: visible.isNotEmpty
                  ? _softenAiCopy('$visible\n\n（回覆中斷）')
                  : '這次查詢的連線中斷了。如果後端已經完成，重新整理後會補回聊天室；也可以再試一次。',
              isMe: false,
            ),
          );
          _streamingVisibleText = '';
        });
        AppVoiceScopeRegistry.instance.changed(this);
        _showError(e.toString());
      }
      _completeVoiceChoice(null, e.toString());
      onError?.call(e.toString());
      unawaited(_refreshChoiceStates());
    } finally {
      _clearProgress();
      _streamingTextPacer.reset();
      if (mounted) {
        setState(() {
          _isSending = false;
          _processingChoiceId = null;
          _streamingVisibleText = '';
        });
      }
      // The backend generates the room title from the first message
      // The backend generates the room title from the first message in the
      // background; poll until it lands so the header reflects it.
      if (mounted && widget.aiRoomId != null) {
        _refreshCurrentRoomTitle();
      }
    }
  }

  Future<void> _sendChoice(String choiceId, String action) {
    return _sendMessage(
      overrideText: '',
      choiceId: choiceId,
      choiceAction: action,
    );
  }

  void _completeVoiceChoice(AyueV3FinalResponse? response, String? error) {
    final completion = _voiceChoiceOutcome;
    if (completion == null || completion.isCompleted) return;
    completion.complete((response, error));
    _voiceChoiceOutcome = null;
  }

  void _markPendingChoicesAutoCancelled() {
    for (var index = 0; index < _messages.length; index++) {
      final message = _messages[index];
      if (message.isMe || message.isMediatorCard) continue;
      final choice = AyueChatChoice.tryParse(message.metadata['choice_prompt']);
      final metadata = Map<String, dynamic>.from(message.metadata);
      var changed = false;
      if (choice != null && choice.state == 'pending' && !choice.isExpired) {
        metadata['choice_prompt'] = <String, dynamic>{
          ...choice.toJson(),
          'state': 'auto_cancelled',
          'selected': 'cancel',
        };
        changed = true;
      }
      final rawBlocks = metadata['interaction_blocks_v1'];
      if (rawBlocks is List) {
        metadata['interaction_blocks_v1'] = rawBlocks.map((raw) {
          if (raw is! Map) return raw;
          final block = Map<String, dynamic>.from(raw);
          final selection = block['selection'];
          if (block['type'] != 'contact_selection' || selection is! Map) {
            return block;
          }
          final projected = Map<String, dynamic>.from(selection);
          if (projected['state'] == 'pending') {
            changed = true;
            block['selection'] = <String, dynamic>{
              ...projected,
              'state': 'superseded',
            };
          }
          return block;
        }).toList();
      }
      if (!changed) continue;
      _messages[index] = _ChatEntry(
        id: message.id,
        presentationIdentity: message.presentationIdentity,
        text: message.text,
        isMe: message.isMe,
        isMediatorCard: message.isMediatorCard,
        metadata: metadata,
        timestamp: message.timestamp,
      );
    }
  }

  void _applyChoiceProjection(AyueChatChoice projection) {
    if (!mounted) return;
    setState(() {
      for (var index = 0; index < _messages.length; index++) {
        final message = _messages[index];
        final existing = AyueChatChoice.tryParse(
          message.metadata['choice_prompt'],
        );
        if (existing?.id != projection.id) continue;
        final metadata = Map<String, dynamic>.from(message.metadata);
        metadata['choice_prompt'] = projection.toJson();
        _messages[index] = _ChatEntry(
          id: message.id,
          presentationIdentity: message.presentationIdentity,
          text: message.text,
          isMe: message.isMe,
          isMediatorCard: message.isMediatorCard,
          metadata: metadata,
          timestamp: message.timestamp,
        );
      }
    });
    AppVoiceScopeRegistry.instance.changed(this);
  }

  Future<void> _refreshChoiceStates() async {
    final userId = _userId;
    if (userId == null) return;
    try {
      final List<Map<String, dynamic>> latest;
      if (widget.aiRoomId != null && widget.aiRoomId!.isNotEmpty) {
        final json = await _ayueV3Service.getAiRoomMessages(
          userId: userId,
          aiRoomId: widget.aiRoomId!,
          limit: _initialMessagePageSize,
        );
        latest = (json['messages'] is List)
            ? (json['messages'] as List)
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList()
            : const [];
      } else {
        latest = (await _ayueV3Service.getPublicConversationState(
          userId,
          limit: _initialMessagePageSize,
        )).messages;
      }
      final projections = <String, AyueChatChoice>{};
      final contactSelections = <String, Map<String, dynamic>>{};
      for (final item in latest) {
        final metadata = item['metadata'];
        if (metadata is! Map) continue;
        final choice = AyueChatChoice.tryParse(metadata['choice_prompt']);
        if (choice != null) projections[choice.id] = choice;
        final blocks = metadata['interaction_blocks_v1'];
        if (blocks is List) {
          for (final raw in blocks.whereType<Map>()) {
            final block = Map<String, dynamic>.from(raw);
            final selection = block['selection'];
            if (block['type'] != 'contact_selection' || selection is! Map) {
              continue;
            }
            final value = Map<String, dynamic>.from(selection);
            final id = value['id']?.toString().trim() ?? '';
            if (id.isNotEmpty) contactSelections[id] = value;
          }
        }
      }
      if (!mounted || (projections.isEmpty && contactSelections.isEmpty)) {
        return;
      }
      setState(() {
        for (var index = 0; index < _messages.length; index++) {
          final message = _messages[index];
          final existing = AyueChatChoice.tryParse(
            message.metadata['choice_prompt'],
          );
          final metadata = Map<String, dynamic>.from(message.metadata);
          var changed = false;
          final projection = existing == null ? null : projections[existing.id];
          if (projection != null) {
            metadata['choice_prompt'] = projection.toJson();
            changed = true;
          }
          final rawBlocks = metadata['interaction_blocks_v1'];
          if (rawBlocks is List) {
            metadata['interaction_blocks_v1'] = rawBlocks.map((raw) {
              if (raw is! Map) return raw;
              final block = Map<String, dynamic>.from(raw);
              final selection = block['selection'];
              final id = selection is Map
                  ? selection['id']?.toString().trim() ?? ''
                  : '';
              final refreshed = contactSelections[id];
              if (block['type'] == 'contact_selection' && refreshed != null) {
                changed = true;
                block['selection'] = refreshed;
              }
              return block;
            }).toList();
          }
          if (!changed) continue;
          _messages[index] = _ChatEntry(
            id: message.id,
            presentationIdentity: message.presentationIdentity,
            text: message.text,
            isMe: message.isMe,
            isMediatorCard: message.isMediatorCard,
            metadata: metadata,
            timestamp: message.timestamp,
          );
        }
      });
      AppVoiceScopeRegistry.instance.changed(this);
    } catch (_) {
      // Reconciliation is best-effort; the next history load retries it.
    }
  }

  bool get _titleSessionCurrent =>
      mounted &&
      AppSession.instance.epoch == _titleSessionEpoch &&
      _userId != null &&
      AppSession.instance.userId == _userId;

  void _handleRoomListUpdate(AiRoomsUpdate update) {
    if (!_titleSessionCurrent ||
        update.ownerId != _userId ||
        update.sessionEpoch != _titleSessionEpoch) {
      return;
    }
    setState(() {
      _aiRoomListVersion++;
      _mergeRoomList(update.snapshot.rooms, fromCache: !update.authoritative);
    });
    _roomMenuRevision.value++;
    _scheduleTitleRefresh();
  }

  void _rememberCurrentTitlePreview() {
    final roomId = widget.aiRoomId;
    if (!_titleSessionCurrent || roomId == null) return;
    final preview =
        _currentRoomMetadata['local_title_preview']?.toString() ?? '';
    unawaited(_roomRepository.rememberPreview(_userId!, roomId, preview));
  }

  bool get _currentTitleUnresolved =>
      widget.aiRoomId?.isNotEmpty == true &&
      aiRoomCanonicalTitle(_currentRoomMetadata) == null &&
      (aiRoomTitlePending(_currentRoomMetadata) ||
          _messages.any((message) => message.isMe));

  bool get _titleSurfaceVisible =>
      _titleSessionCurrent &&
      _appResumed &&
      !AppSession.instance.readOnly &&
      (_isRoomMenuOpen || ModalRoute.of(context)?.isCurrent != false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleTitleRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _titleRefreshTimer?.cancel();
    if (!_appResumed || !_titleSessionCurrent) return;
    unawaited(_refreshCurrentRoomTitle());
    final roomId = widget.aiRoomId;
    if (roomId != null &&
        aiRoomCanonicalTitle(_currentRoomMetadata) == null &&
        _messages.any((message) => message.isMe)) {
      unawaited(_recoverRoomTitle(roomId));
    }
  }

  void _updateCurrentRoomTitle(Map<String, dynamic> room) {
    _currentRoomMetadata = mergeAiRoomTitle(
      {..._currentRoomMetadata, ...room},
      previous: _currentRoomMetadata,
      preview: aiRoomTitlePreview(
        _messages.where((m) => m.isMe).map((m) => m.text),
      ),
    );
    _currentRoomTitle = aiRoomDisplayTitle(_currentRoomMetadata);
  }

  void _mergeRoomList(
    List<Map<String, dynamic>> rooms, {
    bool fromCache = false,
  }) {
    final previous = {
      for (final room in _aiRooms) room['room_id']?.toString() ?? '': room,
      if (widget.aiRoomId != null) widget.aiRoomId!: _currentRoomMetadata,
    };
    _aiRooms = rooms
        .map(
          (room) => mergeAiRoomTitle(
            room,
            previous: previous[room['room_id']?.toString()] ?? const {},
            fromCache: fromCache,
          ),
        )
        .toList(growable: false);
    final current = _aiRooms
        .where((room) => room['room_id'] == widget.aiRoomId)
        .firstOrNull;
    // A missing or stale list row must never erase a known header title.
    if (current != null) _updateCurrentRoomTitle(current);
  }

  void _scheduleTitleRefresh() {
    _titleRefreshTimer?.cancel();
    // The first post-send list read can fail before needs_title reaches this
    // device. Known user content still warrants bounded metadata recovery.
    if (!_titleSurfaceVisible ||
        _titleRefreshRemaining <= 0 ||
        !(_currentTitleUnresolved ||
            (_isRoomMenuOpen && _aiRooms.any(aiRoomTitlePending)))) {
      return;
    }
    // Only metadata reads repeat. History may schedule server-side backfill,
    // so it is never used as the title polling endpoint.
    _titleRefreshTimer = Timer(const Duration(seconds: 3), () {
      if (!_titleSurfaceVisible) return;
      _titleRefreshRemaining--;
      unawaited(_loadAiRooms(forceRefresh: true));
      if (_titleRefreshRemaining == 0) _roomMenuRevision.value++;
    });
  }

  Future<void> _recoverRoomTitle(String roomId, {bool force = false}) async {
    if (!_titleSessionCurrent ||
        AppSession.instance.readOnly ||
        _titleRecoveryInFlight.contains(roomId)) {
      return;
    }
    final last = _lastTitleRecovery[roomId];
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 2)) {
      return;
    }
    _lastTitleRecovery[roomId] = DateTime.now();
    _titleRecoveryInFlight.add(roomId);
    final epoch = _aiRoomListEpoch;
    final titleRevision = _roomRepository.revisionFor(_userId!);
    try {
      final response = await _ayueV3Service.getAiRoomMessages(
        userId: _userId!,
        aiRoomId: roomId,
        limit: 1,
      );
      if (!_titleSessionCurrent ||
          epoch != _aiRoomListEpoch ||
          titleRevision != _roomRepository.revisionFor(_userId!)) {
        return;
      }
      final raw = response['ai_room'];
      if (raw is! Map) return;
      final room = Map<String, dynamic>.from(raw);
      final messages = (response['messages'] as List? ?? const [])
          .whereType<Map>();
      final preview = aiRoomTitlePreview(
        messages
            .where((message) => message['sender_id'] == _userId)
            .map((message) => message['content']?.toString() ?? ''),
      );
      setState(() {
        if (roomId == widget.aiRoomId) _updateCurrentRoomTitle(room);
        _mergeRoomList([
          for (final previous in _aiRooms)
            if (previous['room_id']?.toString() == roomId)
              mergeAiRoomTitle(
                {...previous, ...room},
                previous: previous,
                preview: preview,
              )
            else
              previous,
        ]);
      });
      _roomMenuRevision.value++;
      _rememberCurrentTitlePreview();
    } catch (_) {
      if (force && _titleSessionCurrent) _showError('暫時無法更新標題，會保留目前的名稱。');
    } finally {
      _titleRecoveryInFlight.remove(roomId);
      if (_titleSessionCurrent) unawaited(_refreshCurrentRoomTitle());
    }
  }

  Future<void> _refreshCurrentRoomTitle({bool forceRefresh = true}) async {
    _titleRefreshTimer?.cancel();
    _titleRefreshRemaining = 30;
    if (!_titleSessionCurrent) return;
    setState(() => _updateCurrentRoomTitle(_currentRoomMetadata));
    await _loadAiRooms(forceRefresh: forceRefresh);
  }

  void _applyFinalState(AyueV3FinalResponse response) {
    setState(() {
      _assessmentState = response.assessmentState;
      _assessmentKind = response.assessmentKind;
      _assessmentRevision = response.assessmentRevision;
      _contextConfirmationVisible = response.contextConfirmationNeeded;
    });
    final runKey = response.profileProcessRunKey;
    if (response.profileUpdatePending && runKey?.isNotEmpty == true) {
      unawaited(_pollRecentContext(runKey!));
    }
    if (response.matchStateChanged) {
      unawaited(_refreshMatchStatus());
      unawaited(_hydrateProposalCards());
    }
    unawaited(_loadAiRooms());
  }

  Future<void> _loadMentionContacts(String userId) async {
    if (mounted && !_isLoadingMentionContacts) {
      setState(() => _isLoadingMentionContacts = true);
    }
    try {
      final contacts = await _ayueV3Service.getContacts(userId);
      if (!mounted || _userId != userId) return;
      setState(() {
        _mentionContacts = contacts
            .where(
              (contact) =>
                  contact['role']?.toString() == 'user' &&
                  contact['id']?.toString().isNotEmpty == true,
            )
            .map(
              (contact) => <String, dynamic>{
                ...contact,
                'name': contactNameForDisplay(
                  contact['name'],
                  userId: contact['id']?.toString(),
                  nameAvailable: contact['name_available'] is bool
                      ? contact['name_available'] as bool
                      : null,
                ),
                'name_available':
                    contact['name_available'] != false &&
                    usableContactName(
                          contact['name'],
                          userId: contact['id']?.toString(),
                        ) !=
                        null,
              },
            )
            .toList();
        _isLoadingMentionContacts = false;
      });
    } catch (_) {
      // Mention selection is optional and must not block Public Ayue.
      if (mounted) setState(() => _isLoadingMentionContacts = false);
    }
  }

  Future<void> _pollRecentContext(String runKey) async {
    final generation = ++_contextPollGeneration;
    const delays = <Duration>[
      Duration(milliseconds: 500),
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
    ];
    for (final delay in delays) {
      await Future<void>.delayed(delay);
      if (!mounted || generation != _contextPollGeneration) return;
      try {
        final state = await _ayueV3Service.getRecentContextStatus(
          userId: _userId!,
          runKey: runKey,
        );
        if (!mounted || generation != _contextPollGeneration) return;
        if (state.processState == 'completed') {
          setState(() {
            if (state.revision > _recentContextRevision) {
              _recentContextRevision = state.revision;
              _recentContext = state.currentContext;
            }
            _contextConfirmationVisible = false;
          });
          return;
        }
        if (state.isTerminal) {
          setState(() => _contextConfirmationVisible = false);
          return;
        }
      } catch (_) {
        // Polling is silent and bounded; the active chat remains usable.
      }
    }
    if (mounted && generation == _contextPollGeneration) {
      setState(() => _contextConfirmationVisible = false);
    }
  }

  void _updateProgress(String text) {
    if (!mounted) return;
    setState(() => _activityFeed = _activityFeed.advance(text));
    if (_showProgress) _scrollToEnd();
  }

  void _finishProgressTool({required bool succeeded}) {
    if (!mounted) return;
    setState(() {
      _activityFeed = _activityFeed.finishTool(succeeded: succeeded);
    });
    if (_showProgress) _scrollToEnd();
  }

  void _appendStreamingToken(String fragment) {
    _streamingTextPacer.add(fragment);
  }

  void _renderStreamingText(String visibleText) {
    if (!mounted || visibleText.isEmpty) return;
    _progressTimer?.cancel();
    setState(() {
      if (_streamingVisibleText.isEmpty) {
        _activityFeed = _activityFeed.advance('浮上來了，邊整理邊跟你說～');
      }
      _streamingVisibleText = _softenAiCopy(visibleText);
      _showProgress = true;
    });
  }

  void _clearProgress() {
    _progressTimer?.cancel();
    _progressTimer = null;
    if (mounted && _showProgress) setState(() => _showProgress = false);
  }

  void _startProactivePolling() {
    _proactiveTimer?.cancel();
    _checkProactiveMessage();
    _proactiveTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _checkProactiveMessage(),
    );
  }

  Future<void> _refreshMatchStatus() async {
    final userId = _userId;
    if (userId == null ||
        _matchStatusRefreshInFlight ||
        _voiceScriptSearchActive) {
      return;
    }
    _matchStatusRefreshInFlight = true;
    try {
      final status = await _ayueV3Service.getMatchStatus(userId);
      if (!mounted) return;
      _matchStatusFailures = 0;
      setState(() => _matchSearch = status.search);
      if (status.search.isRunning) {
        _matchStatusTimer ??= Timer.periodic(
          const Duration(seconds: 1),
          (_) => _refreshMatchStatus(),
        );
      } else {
        _matchStatusTimer?.cancel();
        _matchStatusTimer = null;
      }
    } catch (_) {
      _matchStatusFailures += 1;
      if (_matchStatusFailures >= 3) {
        _matchStatusTimer?.cancel();
        _matchStatusTimer = null;
        if (mounted) setState(() => _matchSearch = null);
      }
      // Match status is auxiliary and must not interrupt Public Ayue chat.
    } finally {
      _matchStatusRefreshInFlight = false;
    }
  }

  Future<void> _hydrateProposalCards() async {
    final generation = ++_proposalHydrationGeneration;
    final matchIds = <String>{};
    for (final message in _messages.reversed) {
      if (!message.isMediatorCard || !_isProposalMetadata(message.metadata)) {
        continue;
      }
      if (AyueMatchProposalProjection.isTerminal(
        message.metadata['canonical_status']?.toString() ?? '',
      )) {
        continue;
      }
      final matchId = _matchIdFromMetadata(message.metadata);
      if (matchId.isNotEmpty) matchIds.add(matchId);
      if (matchIds.length >= 12) break;
    }
    await Future.wait(
      matchIds.map((id) => _hydrateProposalCard(id, generation: generation)),
    );
  }

  Future<void> _hydrateProposalCard(String matchId, {int? generation}) async {
    final userId = _userId;
    if (userId == null || matchId.isEmpty) return;
    try {
      final state = await _ayueV3Service.getMatchState(
        userId: userId,
        matchId: matchId,
      );
      if (!mounted ||
          (generation != null && generation != _proposalHydrationGeneration)) {
        return;
      }
      _applyProposalState(
        matchId,
        status: state['status']?.toString() ?? '',
        stage: state['stage']?.toString() ?? '',
        viewerReason: state['viewer_reason']?.toString() ?? '',
        counterpartyNickname: state.containsKey('counterparty_nickname')
            ? AyueMatchProposalProjection.nicknameOf(state)
            : null,
        revision: parseProposalRevision(state['proposal_revision']),
        decisionAction: state['decision_action']?.toString() ?? '',
        proposalNamespace: AyueMatchProposalProjection.namespaceOf(state),
        event: AyueMatchProposalProjection.eventFrom(state),
        chatReused: state['chat_reused'] is bool
            ? state['chat_reused'] as bool
            : null,
        declineReasonOptions: state['decline_reason_options'] is List
            ? AyueMatchProposalProjection.declineReasons(state)
            : null,
      );
    } catch (_) {
      // A historical or expired proposal must not interrupt the chat surface.
    }
  }

  String _matchIdFromMetadata(Map<String, dynamic> metadata) {
    return AyueMatchProposalProjection.matchId(metadata);
  }

  bool _isProposalMetadata(Map<String, dynamic> metadata) {
    final eventType = metadata['event_type']?.toString() ?? '';
    if (eventType == 'match_proposal' ||
        eventType == 'incoming_match_interest') {
      return true;
    }
    return AyueMatchProposalProjection.proposalFrom(metadata) != null;
  }

  void _applyProposalState(
    String matchId, {
    required String status,
    required String stage,
    String viewerReason = '',
    String? counterpartyNickname,
    int? revision,
    String decisionAction = '',
    String? proposalNamespace,
    Map<String, dynamic>? event,
    bool? chatReused,
    List<String>? declineReasonOptions,
  }) {
    if (!mounted) return;
    setState(() {
      for (var index = 0; index < _messages.length; index++) {
        final message = _messages[index];
        if (!message.isMediatorCard ||
            !_isProposalMetadata(message.metadata) ||
            _matchIdFromMetadata(message.metadata) != matchId) {
          continue;
        }
        final metadata =
            AyueMatchProposalProjection.mergeState(message.metadata, {
              'match_id': matchId,
              'status': status,
              'stage': stage,
              'proposal_revision': revision,
              'viewer_reason': viewerReason,
              'counterparty_nickname': ?counterpartyNickname,
              'decision_action': decisionAction,
              'proposal_namespace': ?proposalNamespace,
              'event': ?event,
              'chat_reused': ?chatReused,
              'decline_reason_options': ?declineReasonOptions,
            });
        if (AyueMatchProposalProjection.isTerminal(
          metadata['canonical_status']?.toString() ?? '',
        )) {
          _finishedCardActions.add(matchId);
        } else {
          _finishedCardActions.remove(matchId);
        }
        _messages[index] = _ChatEntry(
          id: message.id,
          presentationIdentity: message.presentationIdentity,
          text: message.text,
          isMe: message.isMe,
          isMediatorCard: message.isMediatorCard,
          metadata: metadata,
          timestamp: message.timestamp,
        );
      }
    });
  }

  Future<void> _cancelMatchSearch() async {
    final userId = _userId;
    if (userId == null) return;
    try {
      await _ayueV3Service.cancelMatchSearch(userId);
      await _refreshMatchStatus();
    } catch (error) {
      if (mounted) _showError(error.toString());
    }
  }

  Future<void> _checkProactiveMessage() async {
    final userId = _userId;
    if (userId == null || _isSending || _proactiveCheckInFlight) return;
    _proactiveCheckInFlight = true;
    try {
      await _hydrateProposalCards();
      final response = await _matchmakingService.proactiveCheck(userId);
      if (!mounted || (!response.hasNew && response.sourceEntry == null)) {
        return;
      }
      if (response.type == 'match_connected' && response.otherId.isNotEmpty) {
        final matchId = _matchIdFromMetadata(response.metadata);
        if (matchId.isNotEmpty) {
          _applyProposalState(matchId, status: 'accepted', stage: 'completed');
          setState(() {
            _messages.add(
              _ChatEntry(text: '雙方都已接受，配對成功！聊天室已經開好了。', isMe: false),
            );
          });
          _scrollToEnd();
        }
        await _openAcceptedChatFromEvent(response.otherId);
        return;
      }
      if (response.surface == 'relationship_private') {
        return;
      }
      final currentRoomId = widget.aiRoomId ?? _legacyConversationId(userId);
      final sourceEntry = response.sourceEntry;
      final sourceEntryMerged =
          sourceEntry != null &&
          _mergeProactiveSourceEntry(sourceEntry, currentRoomId);
      if (sourceEntryMerged) _scrollToEnd();
      final hubOrigin = response.originRoomId.endsWith('::match_hub');
      // Hub owns the durable card, while source_entry is the one safe pointer
      // that belongs in the room where the user started the request.  Merge it
      // before applying the origin-room guard so an active room sees the result
      // in the same poll cycle.  The stable message id keeps retries harmless.
      if (hubOrigin && sourceEntryMerged) {
        unawaited(_loadAiRooms());
        return;
      }
      if (sourceEntryMerged &&
          _sourceEntryIsNavigationPointer(sourceEntry) &&
          (response.message.isEmpty ||
              response.originRoomId == currentRoomId)) {
        unawaited(_loadAiRooms());
        return;
      }
      if (response.originRoomId.isNotEmpty &&
          response.originRoomId != currentRoomId) {
        unawaited(_loadAiRooms());
        return;
      }
      if (_isMatchProposalResponse(response)) {
        final proposalRoomId = response.proposalRoomId;
        if (proposalRoomId.isNotEmpty) {
          final currentRoomId =
              widget.aiRoomId ?? _legacyConversationId(userId);
          if (response.originRoomId.isEmpty ||
              response.originRoomId == currentRoomId) {
            if (!_handledProposalRooms.contains(proposalRoomId)) {
              _handledProposalRooms.add(proposalRoomId);
              setState(() {
                _messages.add(
                  _ChatEntry(
                    text: '我找到一位可以介紹給你的人，提案已經整理好了。',
                    isMe: false,
                    metadata: <String, dynamic>{
                      'event_type': 'match_proposal_ready',
                      'proposal_room_id': proposalRoomId,
                    },
                  ),
                );
              });
              _scrollToEnd();
            }
          }
          unawaited(_loadAiRooms());
          return;
        }
        final incomingMatchId = _matchIdFromMetadata(response.metadata);
        if (_messages.any(
          (entry) =>
              entry.isMediatorCard &&
              _matchIdFromMetadata(entry.metadata) == incomingMatchId,
        )) {
          if (incomingMatchId.isNotEmpty) {
            await _hydrateProposalCard(incomingMatchId);
          }
          return;
        }
        setState(() {
          _messages.add(
            _ChatEntry(
              text: response.message,
              isMe: false,
              isMediatorCard: true,
              metadata: response.metadata,
            ),
          );
        });
        final matchId = _matchIdFromMetadata(response.metadata);
        if (matchId.isNotEmpty) unawaited(_hydrateProposalCard(matchId));
        _scrollToEnd();
        return;
      }
      await _appendAiReplyTyping(_softenAiCopy(response.message));
    } catch (_) {
      // Proactive checks should not interrupt the chat UI.
    } finally {
      _proactiveCheckInFlight = false;
    }
  }

  bool _sourceEntryIsNavigationPointer(ProactiveSourceEntry sourceEntry) {
    final metadata = sourceEntry.metadata;
    final eventType = metadata['event_type']?.toString().trim() ?? '';
    return eventType == 'match_proposal_ready' ||
        (metadata['destination_room_id']?.toString().trim().isNotEmpty ==
            true) ||
        (metadata['proposal_room_id']?.toString().trim().isNotEmpty == true);
  }

  bool _isMatchProposalResponse(ProactiveCheckResponse response) {
    if (response.type == 'match_proposal' ||
        response.type == 'incoming_match_interest') {
      return true;
    }
    final eventType = response.metadata['event_type']?.toString();
    if (eventType == 'match_proposal' ||
        eventType == 'incoming_match_interest') {
      return true;
    }
    final matches = response.metadata['matches'];
    return matches is List && matches.isNotEmpty;
  }

  // Kept as a read-only migration shim for old saved cards; no widget passes
  // this callback anymore. All new decisions go through Match Hub.
  // ignore: unused_element
  Future<void> _respondToMediatorCard(
    Map<String, dynamic> metadata,
    bool accepted,
  ) async {
    final userId = _userId;
    final matchId = _matchIdFromMetadata(metadata);
    if (userId == null || matchId.isEmpty) return;
    if (_pendingCardActions.contains(matchId) ||
        _finishedCardActions.contains(matchId)) {
      return;
    }

    setState(() => _pendingCardActions.add(matchId));
    try {
      final proposal = _proposalFromMetadata(metadata);
      var stage =
          metadata['stage']?.toString() ?? proposal?['stage']?.toString() ?? '';
      final eventType = metadata['event_type']?.toString() ?? '';
      final proposalRole = metadata['proposal_role']?.toString() ?? '';
      if (stage.isEmpty &&
          (eventType == 'incoming_match_interest' ||
              proposalRole == 'receiver')) {
        stage = 'incoming_decision';
      }
      final expectedStatus =
          stage == 'incoming_decision' || stage == 'waiting_other'
          ? 'pending'
          : 'draft';
      final revision = _metadataRevision(metadata, proposal);
      final action = accepted
          ? 'accept'
          : stage == 'waiting_other'
          ? 'cancel'
          : 'decline';
      var explicitReasons = const <String>[];
      if (action == 'decline') {
        var reasonMetadata = metadata;
        if (metadata['decline_reason_options'] is! List &&
            proposal?['decline_reason_options'] is! List) {
          // A newly delivered/legacy card may not have finished hydration yet.
          // Read its viewer-bound options before opening the feedback dialog.
          try {
            final state = await _ayueV3Service.getMatchState(
              userId: userId,
              matchId: matchId,
            );
            reasonMetadata = AyueMatchProposalProjection.mergeState(
              metadata,
              state,
            );
            if (AyueMatchProposalProjection.isTerminal(
              reasonMetadata['canonical_status']?.toString() ?? '',
            )) {
              _applyProposalState(
                matchId,
                status: state['status']?.toString() ?? '',
                stage: state['stage']?.toString() ?? '',
                revision: parseProposalRevision(state['proposal_revision']),
                decisionAction: state['decision_action']?.toString() ?? '',
                counterpartyNickname: state.containsKey('counterparty_nickname')
                    ? AyueMatchProposalProjection.nicknameOf(state)
                    : null,
              );
              if (mounted) _showError('這張提案已結束，畫面已同步。');
              return;
            }
          } catch (_) {
            // Existing cards can still offer their saved compatibility options.
            // The decision below retains the original revision/CAS guard.
          }
        }
        if (!mounted) return;
        final reasons = await showDeclineReasonDialog(
          context,
          reasons: _declineReasonsFromMetadata(reasonMetadata),
        );
        if (reasons == null || !mounted) return;
        explicitReasons = reasons;
      }
      final response = await _ayueV3Service.decideMatch(
        userId: userId,
        matchId: matchId,
        action: action,
        expectedStatus: expectedStatus,
        expectedRevision: revision,
        proposalNamespace: AyueMatchProposalProjection.namespaceOf(metadata),
        explicitReasons: explicitReasons,
      );
      if (accepted) {
        if (!mounted) return;
        final nextStage = response.isAccepted ? 'completed' : 'waiting_other';
        _applyProposalState(
          matchId,
          status: response.newStatus,
          stage: nextStage,
          revision: response.revision,
          decisionAction: action,
          proposalNamespace: response.proposalNamespace,
          chatReused: response.chatReused,
        );
        setState(() {
          _messages.add(
            _ChatEntry(
              text: response.isAccepted
                  ? response.chatReused
                        ? '共同聊天室已準備好，想繼續聊時再點下面的按鈕。'
                        : '雙方都已接受，想開始聊天時再點下面的按鈕。'
                  : '你已接受提案，阿月會把邀請送給對方。',
              isMe: false,
              metadata: response.isAccepted
                  ? <String, dynamic>{
                      'accepted_chat_cta': true,
                      'match_id': matchId,
                      'other_id': response.otherId,
                      'chat_reused': response.chatReused,
                    }
                  : const <String, dynamic>{},
            ),
          );
        });
        _scrollToEnd();
      } else {
        if (!mounted) return;
        _applyProposalState(
          matchId,
          status: response.newStatus,
          stage: response.newStatus,
          revision: response.revision,
          decisionAction: action,
          proposalNamespace: response.proposalNamespace,
          chatReused: response.chatReused,
        );
        setState(() {
          _messages.add(
            _ChatEntry(
              text: action == 'cancel'
                  ? '邀請已取消，可以再找下一位。'
                  : explicitReasons.isEmpty
                  ? '已婉拒這張牽線提案，這次不記錄原因。'
                  : '已婉拒這張牽線提案，勾選的原因已送出處理。',
              isMe: false,
              metadata: action == 'decline'
                  ? <String, dynamic>{
                      'presentation_blocks': <Map<String, dynamic>>[
                        <String, dynamic>{
                          'title': explicitReasons.isEmpty
                              ? '未記錄偏好'
                              : '已送出要記錄的婉拒原因',
                          'text': explicitReasons.isEmpty
                              ? '只婉拒這次提案，不會新增不喜歡的概念。'
                              : explicitReasons
                                    .map((reason) => '• $reason')
                                    .join('\n'),
                        },
                      ],
                    }
                  : const <String, dynamic>{},
            ),
          );
        });
        _scrollToEnd();
      }
    } on AyueV3ApiException catch (error) {
      if (error.isStaleMatchDecision) {
        try {
          final state = await _ayueV3Service.getMatchState(
            userId: userId,
            matchId: matchId,
          );
          final currentStatus =
              state['status']?.toString() ?? error.currentStatus ?? '';
          if (!mounted) return;
          _applyProposalState(
            matchId,
            status: currentStatus,
            stage: state['stage']?.toString() ?? '',
            viewerReason: state['viewer_reason']?.toString() ?? '',
            counterpartyNickname: state.containsKey('counterparty_nickname')
                ? AyueMatchProposalProjection.nicknameOf(state)
                : null,
            decisionAction: state['decision_action']?.toString() ?? '',
            proposalNamespace: AyueMatchProposalProjection.namespaceOf(state),
            event: AyueMatchProposalProjection.eventFrom(state),
            chatReused: state['chat_reused'] is bool
                ? state['chat_reused'] as bool
                : null,
            declineReasonOptions: state['decline_reason_options'] is List
                ? AyueMatchProposalProjection.declineReasons(state)
                : null,
            revision:
                parseProposalRevision(state['proposal_revision']) ??
                error.currentRevision,
          );
          setState(() {
            _messages.add(
              _ChatEntry(text: '配對狀態已更新，畫面已同步；剛才的操作不會自動重送。', isMe: false),
            );
          });
          _scrollToEnd();
          if (accepted && currentStatus == 'accepted') {
            setState(() {
              _messages.add(
                _ChatEntry(
                  text: state['chat_reused'] == true
                      ? '共同聊天室已準備好，想繼續聊時再點下面的按鈕。'
                      : '雙方都已接受，想開始聊天時再點下面的按鈕。',
                  isMe: false,
                  metadata: <String, dynamic>{
                    'accepted_chat_cta': true,
                    'match_id': matchId,
                    'other_id': state['other_id'],
                    'chat_reused': state['chat_reused'] == true,
                  },
                ),
              );
            });
          }
        } catch (_) {
          if (mounted) _showError('配對狀態已變更，請重新整理後再操作。');
        }
      } else if (mounted) {
        _showError(error.toString());
      }
    } catch (e) {
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _pendingCardActions.remove(matchId));
    }
  }

  Map<String, dynamic>? _proposalFromMetadata(Map<String, dynamic> metadata) {
    return AyueMatchProposalProjection.proposalFrom(metadata);
  }

  Future<void> _openAcceptedChatFromMetadata(
    Map<String, dynamic> metadata,
  ) async {
    var otherId = metadata['other_id']?.toString().trim() ?? '';
    final matchId = _matchIdFromMetadata(metadata);
    if (otherId.isEmpty && _userId != null && matchId.isNotEmpty) {
      try {
        final state = await _ayueV3Service.getMatchState(
          userId: _userId!,
          matchId: matchId,
        );
        otherId = state['other_id']?.toString().trim() ?? '';
      } catch (_) {
        // The CTA remains safe to retry; no decision is replayed.
      }
    }
    if (otherId.isEmpty) {
      if (mounted) _showError('已接受邀請，但暫時無法取得共同聊天室資訊。');
      return;
    }
    await _openAcceptedChatFromEvent(otherId);
  }

  int? _metadataRevision(
    Map<String, dynamic> metadata,
    Map<String, dynamic>? proposal,
  ) {
    final raw =
        metadata['expected_revision'] ??
        metadata['proposal_revision'] ??
        proposal?['expected_revision'] ??
        proposal?['proposal_revision'];
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  List<String> _declineReasonsFromMetadata(Map<String, dynamic> metadata) {
    return AyueMatchProposalProjection.declineReasons(metadata);
  }

  Future<void> _openAcceptedChatFromEvent(String otherId) async {
    if (_isOpeningAcceptedChat) return;
    final currentUserId = _userId;
    if (currentUserId == null) return;
    _isOpeningAcceptedChat = true;

    var otherName = otherId;
    String? photoId;
    try {
      final contacts = await _matchmakingService.getContacts(currentUserId);
      for (final contact in contacts) {
        if (contact.id == otherId) {
          if (contact.name.isNotEmpty) otherName = contact.name;
          break;
        }
      }
      final profile = await _authService.getUserProfile(otherId);
      final profileName = profile.data['name']?.toString().trim();
      final profilePhotoId = profile.data['photo_id']?.toString().trim();
      if (profileName != null && profileName.isNotEmpty) {
        otherName = profileName;
      }
      if (profilePhotoId != null && profilePhotoId.isNotEmpty) {
        photoId = profilePhotoId;
      }
    } catch (_) {
      // Seed users can live only in the matching backend.
    }

    if (!mounted) {
      _isOpeningAcceptedChat = false;
      return;
    }
    final conversationId = _notificationConversationId;
    if (conversationId != null) {
      await PushNotificationService.instance.clearActiveChat(
        surface: NotificationSurface.publicAyue,
        conversationId: conversationId,
      );
    }
    if (!mounted) {
      _isOpeningAcceptedChat = false;
      return;
    }
    await Navigator.push<void>(
      context,
      _dreamRoute<void>(
        ChatRoomPage(
          currentUserId: currentUserId,
          otherUserId: otherId,
          otherUserName: otherName,
          otherUserPhotoId: photoId,
        ),
      ),
    );
    if (mounted) await _activatePublicAyue(currentUserId);
    _isOpeningAcceptedChat = false;
  }

  Route<T> _dreamRoute<T>(Widget page) {
    return AppPageRoute<T>(builder: (_) => page);
  }

  // --- Multi-room 阿月surface: header dropdown ---

  String get _currentHeaderTitle => (widget.aiRoomId == null)
      ? '和阿月聊聊'
      : (_aiRooms.any(
              (room) =>
                  room['room_id']?.toString() == widget.aiRoomId &&
                  room['room_kind']?.toString() == 'match_hub',
            )
            ? '阿月牽線'
            : _currentRoomTitle);

  void _openRoomMenu() {
    final userId = _userId;
    if (userId == null || _isOpeningRoomMenu) return;
    _isOpeningRoomMenu = true;
    final epoch = _aiRoomListEpoch;
    final version = _aiRoomListVersion;
    // Render instantly from the cached room list, then refresh in the
    // background so the sheet never waits on the network.
    final memory = _roomRepository.peek(userId);
    if (memory != null) {
      setState(() => _mergeRoomList(memory, fromCache: true));
      _showRoomSheet();
      unawaited(
        _refreshCurrentRoomTitle(
          forceRefresh:
              _currentTitleUnresolved || _aiRooms.any(aiRoomTitlePending),
        ),
      );
      return;
    }
    _roomRepository.readCached(userId).then((cached) {
      if (!mounted || epoch != _aiRoomListEpoch) return;
      if (cached != null &&
          version == _aiRoomListVersion &&
          _titleSessionCurrent) {
        setState(() {
          _mergeRoomList(cached.rooms, fromCache: true);
        });
      }
      _showRoomSheet();
    });
    unawaited(
      _refreshCurrentRoomTitle(
        forceRefresh:
            _currentTitleUnresolved || _aiRooms.any(aiRoomTitlePending),
      ),
    );
  }

  void _showRoomSheet() {
    setState(() => _isRoomMenuOpen = true);
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '聊天室選單',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, animation, secondaryAnimation) {
        return SafeArea(
          child: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: MediaQuery.of(context).size.width * 0.82,
              height: MediaQuery.of(context).size.height,
              child: Material(
                elevation: 8,
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(24),
                ),
                color: DreamyColors.chatHeaderBackground(context),
                child: ValueListenableBuilder<int>(
                  valueListenable: _roomMenuRevision,
                  builder: (context, _, child) => _buildRoomPanel(context),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final offset = Tween<Offset>(
          begin: const Offset(-1, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation);
        return SlideTransition(position: offset, child: child);
      },
    ).whenComplete(() {
      if (mounted) {
        setState(() {
          _isRoomMenuOpen = false;
          _isOpeningRoomMenu = false;
        });
        _scheduleTitleRefresh();
      }
    });
  }

  Widget _buildRoomPanel(BuildContext panelContext) {
    final pinnedRooms = _aiRooms
        .where((room) => room['room_kind']?.toString() == 'match_hub')
        .toList();
    final oldProposalRooms = _aiRooms
        .where(
          (room) =>
              room['room_kind']?.toString() == 'legacy_proposal' ||
              room['is_legacy_proposal'] == true,
        )
        .toList();
    final conversationRooms = _aiRooms
        .where(
          (room) =>
              room['room_kind']?.toString() != 'match_hub' &&
              room['room_kind']?.toString() != 'legacy_proposal' &&
              room['is_legacy_proposal'] != true,
        )
        .toList();
    Widget sectionLabel(String label) => Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
      child: Text(
        label,
        style: TextStyle(
          color: DreamyColors.textSubColor(context),
          fontSize: AppFontSize.small,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
          child: Row(
            children: [
              Text('聊天室', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              IconButton(
                tooltip: '關閉',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => Navigator.maybePop(panelContext),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: FilledButton.icon(
            onPressed: () {
              Navigator.pop(panelContext);
              _createAndOpenRoom();
            },
            icon: const Icon(Icons.add, size: 18),
            label: const Text('新增對話'),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
              if (pinnedRooms.isNotEmpty) ...[
                sectionLabel('置頂'),
                ...pinnedRooms.map(_buildRoomSheetTile),
              ],
              sectionLabel('我的對話'),
              ...conversationRooms.map(_buildRoomSheetTile),
              if (oldProposalRooms.isNotEmpty) ...[
                sectionLabel('舊提案'),
                ...oldProposalRooms.map(_buildRoomSheetTile),
              ],
            ],
          ),
        ),
        Container(
          height: 130,
          alignment: Alignment.bottomCenter,
          padding: const EdgeInsets.only(bottom: 12),
          child: Image.asset(
            'assets/images/navbar_messages.webp',
            fit: BoxFit.contain,
          ),
        ),
      ],
    );
  }

  Widget _buildRoomSheetTile(Map<String, dynamic> room) {
    final roomId = room['room_id']?.toString() ?? '';
    final isLegacy = room['is_legacy'] == true;
    final isHub = room['room_kind']?.toString() == 'match_hub';
    final isLegacyProposal =
        room['room_kind']?.toString() == 'legacy_proposal' ||
        room['is_legacy_proposal'] == true;
    final isNew = room['is_new'] == true;
    final unreadCount = room['unread_count'] is num
        ? (room['unread_count'] as num).toInt()
        : int.tryParse(room['unread_count']?.toString() ?? '') ?? 0;
    final baseTitle = aiRoomDisplayTitle(room);
    final title = isLegacyProposal ? '$baseTitle（舊提案）' : baseTitle;
    final isActive = isLegacy
        ? widget.aiRoomId == null
        : roomId == widget.aiRoomId;
    final assessmentStatus = _roomAssessmentStatus(room);
    return ListTile(
      dense: true,
      leading: Icon(
        isActive ? Icons.circle : Icons.circle_outlined,
        size: 10,
        color: isActive
            ? DreamyColors.brand(context)
            : DreamyColors.textSubColor(context),
      ),
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: isActive
                  ? TextStyle(
                      color: DreamyColors.brand(context),
                      fontWeight: FontWeight.w600,
                    )
                  : null,
            ),
          ),
          if (isNew) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: DreamyColors.brand(context).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(kDriftRadiusFull),
              ),
              child: Text(
                'NEW!',
                style: TextStyle(
                  color: DreamyColors.brand(context),
                  fontSize: AppFontSize.small,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ],
          if (unreadCount > 0) ...[
            const SizedBox(width: 6),
            Container(
              constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFE53935),
                borderRadius: BorderRadius.circular(kDriftRadiusFull),
              ),
              child: Text(
                unreadCount > 99 ? '99+' : '$unreadCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: AppFontSize.small,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: isHub
          ? Text(
              _hubRoomSubtitle(room),
              style: TextStyle(
                color: DreamyColors.brand(context),
                fontSize: AppFontSize.small,
                fontWeight: FontWeight.w600,
              ),
            )
          : assessmentStatus != null
          ? Text(
              assessmentStatus,
              style: TextStyle(
                color: DreamyColors.brand(context),
                fontSize: AppFontSize.small,
                fontWeight: FontWeight.w600,
              ),
            )
          : isLegacy
          ? const Text('預設聊天室', style: TextStyle(fontSize: AppFontSize.small))
          : null,
      trailing: isLegacy || isHub || isLegacyProposal
          ? null
          : OtterActionMenu(
              tooltip: '更多選項',
              iconColor: DreamyColors.textSubColor(context),
              actions: [
                if (aiRoomTitlePending(room))
                  OtterActionMenuAction(
                    value: 'refresh_title',
                    label: '重新取得標題',
                    icon: Icons.refresh_rounded,
                    onTap: () => _recoverRoomTitle(roomId, force: true),
                  ),
                OtterActionMenuAction(
                  value: 'rename',
                  label: '重新命名',
                  icon: Icons.edit_outlined,
                  onTap: () => _renameRoom(room),
                ),
                OtterActionMenuAction(
                  value: 'delete',
                  label: '刪除',
                  icon: Icons.delete_outline,
                  destructive: true,
                  onTap: () => _deleteRoom(room),
                ),
              ],
            ),
      onTap: () {
        Navigator.pop(context);
        _switchToRoom(roomId, isLegacy: isLegacy);
      },
    );
  }

  String _hubRoomSubtitle(Map<String, dynamic> room) {
    final pending = _intFromRoom(
      room['pending_action_count'] ?? room['pending_count'],
    );
    final waiting = _intFromRoom(room['waiting_other_count']);
    if (pending > 0 && waiting > 0) return '待你回覆 $pending · 等對方回覆 $waiting';
    if (pending > 0) return '待你回覆 $pending';
    if (waiting > 0) return '等對方回覆 $waiting';
    return room['subtitle']?.toString() ?? '近期、指定主題與活動牽線邀請都在這裡';
  }

  int _intFromRoom(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  String? _roomAssessmentStatus(Map<String, dynamic> room) {
    final state = room['assessment_state']?.toString() ?? '';
    final kind = room['assessment_kind']?.toString() ?? '';
    if (!const {'active', 'awaiting_commit'}.contains(state)) return null;
    final label = kind == 'deep_profile'
        ? '深層探索'
        : kind == 'big_five'
        ? '基本性格探索'
        : null;
    if (label == null) return null;
    return '$label · ${state == 'awaiting_commit' ? '等待確認' : '進行中'}';
  }

  Future<void> _createAndOpenRoom() async {
    final userId = _userId;
    if (userId == null) return;
    try {
      final result = await _ayueV3Service.createAiRoom(userId);
      final room = result['room'] is Map
          ? Map<String, dynamic>.from(result['room'] as Map)
          : null;
      if (room == null) return;
      if (!mounted) return;
      _replaceWithRoom(room['room_id']?.toString() ?? '');
    } catch (e) {
      _showError('無法建立新聊天室：$e');
    }
  }

  Future<void> _renameRoom(Map<String, dynamic> room) async {
    final userId = _userId;
    final roomId = room['room_id']?.toString();
    if (userId == null || roomId == null) return;
    final title = await _showTextDialog(
      title: '重新命名聊天室',
      initial: room['title']?.toString() ?? '',
      hint: '輸入新標題',
    );
    if (title == null || title.trim().isEmpty) return;
    try {
      await _ayueV3Service.renameAiRoom(
        roomId: roomId,
        userId: userId,
        title: title.trim(),
      );
      if (!mounted || !_titleSessionCurrent) return;
      _aiRoomListRequest++;
      setState(
        () => _mergeRoomList([
          for (final item in _aiRooms)
            if (item['room_id']?.toString() == roomId)
              {...item, 'title': title.trim(), 'needs_title': false}
            else
              item,
        ]),
      );
      _roomMenuRevision.value++;
      await _loadAiRooms(forceRefresh: true);
    } catch (e) {
      _showError('無法重新命名：$e');
    }
  }

  Future<void> _deleteRoom(Map<String, dynamic> room) async {
    final userId = _userId;
    final roomId = room['room_id']?.toString();
    if (userId == null || roomId == null) return;
    final confirmed = await _showConfirmDialog(
      title: '刪除聊天室',
      message:
          '確定要刪除「${room['title']?.toString().trim().isNotEmpty == true ? room['title'] : '此聊天室'}」嗎？',
    );
    if (confirmed != true) return;
    try {
      await _ayueV3Service.deleteAiRoom(roomId: roomId, userId: userId);
      _aiRoomListEpoch++;
      final remainingRooms = _aiRooms
          .where((item) => item['room_id']?.toString() != roomId)
          .toList(growable: false);
      if (mounted) {
        setState(() => _aiRooms = remainingRooms);
        _roomMenuRevision.value++;
      }
      // Invalidate the local source before any refresh can return an older
      // server response. This also makes the next menu open immediate.
      if (roomId == widget.aiRoomId) {
        await forgetRoomCache();
      } else {
        await AppCache.instance.remove(userId, 'messages', 'public:$roomId');
      }
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString('last_ai_room_$userId') == roomId) {
        await prefs.remove('last_ai_room_$userId');
      }
      await _loadAiRooms(forceRefresh: true);
      // If the deleted room was the active one, fall back to the legacy room.
      if (mounted) {
        if (_isRoomMenuOpen) Navigator.of(context).pop();
        if (roomId == widget.aiRoomId) {
          _replaceWithRoom(null);
        }
      }
    } catch (e) {
      _showError('無法刪除：$e');
    }
  }

  void _switchToRoom(String roomId, {required bool isLegacy}) {
    if (isLegacy) {
      _replaceWithRoom(null);
      return;
    }
    final isHub = _aiRooms.any(
      (room) =>
          room['room_id']?.toString() == roomId &&
          room['room_kind']?.toString() == 'match_hub',
    );
    _replaceWithRoom(roomId, rememberAsLast: !isHub);
  }

  void _replaceWithRoom(
    String? roomId, {
    bool rememberAsLast = true,
    String? focusMatchId,
    String? focusNamespace,
  }) {
    if (!mounted) return;
    final userId = _userId;
    final isMatchHub = roomId?.endsWith('::match_hub') == true;
    if (userId != null && rememberAsLast && !isMatchHub) {
      SharedPreferences.getInstance().then((prefs) {
        prefs.setString('last_ai_room_$userId', roomId ?? '');
      });
    }
    Navigator.pushReplacement<void, void>(
      context,
      _dreamRoute<void>(
        isMatchHub
            ? MatchHubPage(
                userId: userId,
                initialFocusMatchId: focusMatchId,
                initialFocusNamespace: focusNamespace,
              )
            : MatchChatPage(aiRoomId: roomId),
      ),
    );
  }

  Future<void> _openMatchHubForMetadata(Map<String, dynamic> metadata) async {
    final userId = _userId;
    if (userId == null || !mounted) return;
    final matchId = _matchIdFromMetadata(metadata);
    final namespace = AyueMatchProposalProjection.namespaceOf(metadata);
    await Navigator.push<void>(
      context,
      _dreamRoute<void>(
        MatchHubPage(
          userId: userId,
          initialFocusMatchId: matchId.isEmpty ? null : matchId,
          initialFocusNamespace: namespace,
        ),
      ),
    );
    if (mounted) await _refreshMatchStatus();
  }

  Future<String?> _showTextDialog({
    required String title,
    required String initial,
    required String hint,
  }) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(hintText: hint),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('確定'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showConfirmDialog({
    required String title,
    required String message,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
  }

  Future<void> _appendAiReplyTyping(String text) async {
    // Proactive responses are already complete when received; display the
    // available response once instead of simulating another generation pass.
    if (!mounted || text.isEmpty) return;
    setState(() => _messages.add(_ChatEntry(text: text, isMe: false)));
    AppVoiceScopeRegistry.instance.changed(this);
    _scrollToEnd();
  }

  String _softenAiCopy(String text) {
    return text
        .replaceAll('推薦理由', '阿月覺得你們很適合聊聊')
        .replaceAll('重新配對', '重新調整推薦')
        .replaceAll('問卷', '聊天')
        .trim();
  }

  Future<void> _openAyueCalendar() async {
    final userId = _userId;
    final conversationId = _notificationConversationId;
    if (userId == null || conversationId == null) return;
    unawaited(
      PushNotificationService.instance.clearActiveChat(
        surface: NotificationSurface.publicAyue,
        conversationId: conversationId,
      ),
    );
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      _dreamRoute<void>(AyueCalendarPage(userId: userId)),
    );
    if (mounted) unawaited(_activatePublicAyue(userId));
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    if (widget.aiRoomId?.endsWith('::match_hub') == true) {
      return MatchHubPage(
        userId: AppSession.instance.userId,
        initialFocusMatchId: widget.focusedMatchId,
        initialFocusNamespace: widget.focusedMatchNamespace,
      );
    }
    final totalHeaderHeight = topPadding + 60.0;
    final isDrift = DreamyColors.isEtherealDrift(context);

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
          height: 60.0,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                IconButton(
                  icon: Icon(
                    Icons.arrow_back,
                    color: DreamyColors.textPrimaryColor(context),
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
                const GlowAvatar(
                  size: 42,
                  fallbackIcon: Icons.auto_awesome,
                  glowColor: DreamyColors.accent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: _openRoomMenu,
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: DreamyColors.brand(
                          context,
                        ).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: DreamyColors.brand(
                            context,
                          ).withValues(alpha: 0.4),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: AdaptiveChatTitle(
                              title: _currentHeaderTitle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            _isRoomMenuOpen
                                ? Icons.expand_less
                                : Icons.expand_more,
                            size: 20,
                            color: DreamyColors.brand(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                OtterActionMenu(
                  tooltip: '找阿月選項',
                  icon: Icons.more_vert_rounded,
                  iconColor: DreamyColors.textSubColor(context),
                  actions: [
                    OtterActionMenuAction(
                      value: 'calendar',
                      label: '阿月行事曆',
                      icon: Icons.calendar_month_outlined,
                      onTap: () => unawaited(_openAyueCalendar()),
                    ),
                    OtterActionMenuAction(
                      value: 'notifications',
                      label: _notificationsEnabled ? '關閉通知' : '開啟通知',
                      icon: _notificationsEnabled
                          ? Icons.notifications_off_outlined
                          : Icons.notifications_active_outlined,
                      onTap: () => unawaited(_toggleNotifications()),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Scaffold(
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
            if (_showsAssessmentStatus || _contextConfirmationVisible)
              _buildPublicStateBar(),
            Expanded(
              child: _isInitializing
                  ? const Center(child: TypingIndicator(label: '阿月正在抵達聊天室'))
                  : ListView.builder(
                      controller: _scrollController,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                      findChildIndexCallback: (key) {
                        final index = _messages.indexWhere(
                          (entry) => entry.presentationKey == key,
                        );
                        if (index < 0) return null;
                        return _messages.length -
                            1 -
                            index +
                            (_showProgress ? 1 : 0) +
                            (_matchSearch?.isRunning == true ? 1 : 0);
                      },
                      itemCount:
                          _messages.length +
                          (_showProgress ? 1 : 0) +
                          (_matchSearch?.isRunning == true ? 1 : 0) +
                          (_hasMoreHistory ? 1 : 0),
                      itemBuilder: (context, index) {
                        var currentIndex = index;

                        if (_showProgress) {
                          if (currentIndex == 0) {
                            return _ThinkingBubble(
                              feed: _activityFeed,
                              streamingText: _streamingVisibleText,
                            );
                          }
                          currentIndex -= 1;
                        }

                        if (_matchSearch?.isRunning == true) {
                          if (currentIndex == 0) {
                            return _MatchSearchBubble(
                              state: _matchSearch!,
                              onCancel: _cancelMatchSearch,
                            );
                          }
                          currentIndex -= 1;
                        }

                          final messageCount = _messages.length;
                          if (currentIndex < messageCount) {
                            final arrayIndex = messageCount - 1 - currentIndex;
                            final message = _messages[arrayIndex];
                            final cardMatchId = _matchIdFromMetadata(
                              message.metadata,
                            );
                            final nextEntry =
                                (arrayIndex + 1 < messageCount)
                                    ? _messages[arrayIndex + 1]
                                    : null;
                            final bool? nextIsMe = nextEntry?.isMe ??
                                (_showProgress ? false : null);
                            // 提案卡是獨立的視覺區塊；文字泡泡下接提案卡時
                            // 仍要顯示阿月頭貼，不能被算成同群組。
                            final bool nextIsCardBlock =
                                nextEntry?.isMediatorCard ?? false;
                            final bool? isNextSameSender = nextIsMe == null
                                ? null
                                : nextIsCardBlock
                                ? false
                                : (nextIsMe == message.isMe);
                          return _ChatBubble(
                            key: message.presentationKey,
                            text: message.text,
                            isMe: message.isMe,
                            isMediatorCard: message.isMediatorCard,
                            metadata: message.metadata,
                            isActionFinished: _finishedCardActions.contains(
                              cardMatchId,
                            ),
                            onOpenMatchHub: _openMatchHubForMetadata,
                            onChoiceAction: _sendChoice,
                            onOpenAcceptedChat: _openAcceptedChatFromMetadata,
                            onOpenProposalRoom:
                                (roomId, focusMatchId, namespace) =>
                                    _replaceWithRoom(
                                      roomId,
                                      focusMatchId: focusMatchId,
                                      focusNamespace: namespace,
                                    ),
                            processingChoiceId: _processingChoiceId,
                            isNextSameSender: isNextSameSender,
                          );
                        }

                        return const _HistoryLoadingBubble();
                      },
                    ),
            ),
            _buildInputArea(),
          ],
        ),
      ),
    );
  }

  Widget _buildInputArea() {
    final disabled = _isInitializing || _userId == null || !roomActionsEnabled;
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
                if (_selectedMentionIds.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: _selectedMentionIds.map((id) {
                        final contact = _mentionContacts.firstWhere(
                          (item) => item['id']?.toString() == id,
                          orElse: () => const <String, dynamic>{},
                        );
                        return InputChip(
                          label: Text('@${contact['name'] ?? '已接受聯絡人'}'),
                          onDeleted: _isSending
                              ? null
                              : () => setState(
                                  () => _selectedMentionIds.remove(id),
                                ),
                        );
                      }).toList(),
                    ),
                  ),
                if (_selectedMentionIds.isNotEmpty) const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      key: _mentionButtonKey,
                      child: Tooltip(
                        message: _isLoadingMentionContacts
                            ? '正在載入可提及的聯絡人'
                            : '提及已接受的聯絡人',
                        child: GlowButton(
                          key: const ValueKey('match-chat-mention-button'),
                          onPressed: disabled || _isSending
                              ? null
                              : _showMentionPicker,
                          outlined: true,
                          height: isDrift ? 38 : 48,
                          radius: isDrift ? 18 : 24,
                          padding: EdgeInsets.symmetric(
                            horizontal: isDrift ? 10 : 14,
                          ),
                          child: Icon(
                            Icons.alternate_email_rounded,
                            size: isDrift ? 18 : 24,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppVoiceInteractionAnchor(
                        anchorIds: const <String>[
                          'voice.ayue.public.composer',
                          'voice.intent.personality.explore',
                          'voice.intent.match.ayue_query',
                          'voice.intent.ayue.public_query',
                        ],
                        textController: _messageController,
                        child: ChatComposerInput(
                          key: const ValueKey('match-chat-composer-input'),
                          controller: _messageController,
                          enabled:
                              !disabled &&
                              (!_isSending || _processingChoiceId != null),
                          onSubmitted: (_) => _sendMessage(),
                          hint: '說一點最近的你...',
                          fontSize: AppFontSize.medium,
                          contentPadding: ChatComposerInput.adaptivePadding(
                            context,
                            isDrift: isDrift,
                          ),
                          borderWidth: 2,
                          borderColor: DreamyColors.border(context).withValues(
                            alpha: DreamyColors.isLight(context) ? 0.9 : 1.0,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GlowButton(
                      key: const ValueKey('match-chat-send-button'),
                      onPressed: disabled || _isSending ? null : _sendMessage,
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
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool get _showsAssessmentStatus =>
      const {'active', 'awaiting_commit'}.contains(_assessmentState);

  Widget _buildPublicStateBar() {
    final assessmentLabel = _assessmentKind == 'deep_profile'
        ? '深層個性探索'
        : 'Big Five 個性對話';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: GlassCard(
        radius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            Icon(
              _showsAssessmentStatus
                  ? Icons.psychology_alt_outlined
                  : Icons.sync_rounded,
              size: 19,
              color: DreamyColors.brand(context),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _showsAssessmentStatus
                    ? '$assessmentLabel · ${_assessmentState == 'awaiting_commit' ? '等待確認' : '進行中'}'
                          '${_assessmentRevision == null ? '' : ' · r$_assessmentRevision'}'
                    : (_recentContext.isEmpty
                          ? '阿月正在整理你剛才的情境。'
                          : '阿月正在確認近期情境：$_recentContext'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (_showsAssessmentStatus && _assessmentState != 'awaiting_commit')
              TextButton(
                onPressed: _isSending
                    ? null
                    : () => _sendMessage(
                        overrideText: '退出測驗',
                        assessmentAction: 'cancel',
                      ),
                child: const Text('退出'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showMentionPicker() async {
    if (_isLoadingMentionContacts) {
      _showError('正在載入可提及的聯絡人，請稍候。');
      return;
    }
    final userId = _userId;
    if (userId != null) await _loadMentionContacts(userId);
    if (!mounted) return;
    if (_mentionContacts.isEmpty) {
      _showError('目前沒有可提及的已接受聯絡人。');
      return;
    }
    final anchorContext = _mentionButtonKey.currentContext;
    final anchor = anchorContext?.findRenderObject();
    final overlay = Overlay.of(context).context.findRenderObject();
    if (anchor is! RenderBox || overlay is! RenderBox) return;

    const itemHeight = 40.0;
    const menuGap = 8.0;
    const maxMenuHeight = 216.0;
    final anchorOffset = anchor.localToGlobal(Offset.zero, ancestor: overlay);
    final menuWidth = (overlay.size.width - 24.0)
        .clamp(180.0, 260.0)
        .toDouble();
    final menuColor = DreamyColors.chatInputBackground(context);
    final borderColor = DreamyColors.border(context);
    final textColor = DreamyColors.textPrimaryColor(context);

    final selected = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '提及聯絡人',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) => const SizedBox.shrink(),
      transitionBuilder: (dialogContext, animation, secondaryAnimation, _) {
        final curvedAnimation = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return Stack(
          children: [
            Positioned(
              left: anchorOffset.dx,
              bottom: overlay.size.height - anchorOffset.dy + menuGap,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.0, 0.16),
                  end: Offset.zero,
                ).animate(curvedAnimation),
                child: FadeTransition(
                  opacity: curvedAnimation,
                  child: ScaleTransition(
                    alignment: Alignment.bottomLeft,
                    scale: Tween<double>(
                      begin: 0.88,
                      end: 1.0,
                    ).animate(curvedAnimation),
                    child: Material(
                      color: Colors.transparent,
                      child: Container(
                        width: menuWidth,
                        constraints: const BoxConstraints(
                          maxHeight: maxMenuHeight,
                        ),
                        decoration: BoxDecoration(
                          color: menuColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: borderColor, width: 1),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.16),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: _mentionContacts.map((contact) {
                                final id = contact['id']?.toString() ?? '';
                                final alreadySelected = _selectedMentionIds
                                    .contains(id);
                                final availableName = usableContactName(
                                  contact['name'],
                                  userId: id,
                                );
                                final enabled =
                                    id.isNotEmpty &&
                                    availableName != null &&
                                    contact['name_available'] != false &&
                                    !alreadySelected &&
                                    _selectedMentionIds.length < 3;
                                return InkWell(
                                  key: ValueKey('mention-contact-$id'),
                                  onTap: enabled
                                      ? () =>
                                            Navigator.of(dialogContext).pop(id)
                                      : null,
                                  child: Container(
                                    height: itemHeight,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          alreadySelected
                                              ? Icons.check_rounded
                                              : Icons.person_outline,
                                          size: 17,
                                          color: textColor.withValues(
                                            alpha: enabled ? 0.72 : 0.34,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            contactNameForDisplay(
                                              contact['name'],
                                              userId: id,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: textColor.withValues(
                                                alpha: enabled ? 0.9 : 0.4,
                                              ),
                                              fontSize: AppFontSize.medium,
                                              height: 1.15,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    if (!mounted || selected?.isNotEmpty != true) return;
    setState(() => _selectedMentionIds.add(selected!));
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Jump straight to the newest message without the slide-down animation.
  void _jumpToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.jumpTo(0.0);
    });
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  void _onHistoryScroll() {
    if (!_scrollController.hasClients) return;
    if (_isLoadingHistory || !_hasMoreHistory) return;
    final position = _scrollController.position;
    if (position.maxScrollExtent - position.pixels < 120) {
      unawaited(_loadOlderMessages());
    }
  }

  Future<void> _loadOlderMessages() async {
    final userId = _userId;
    final before = _oldestMessageTimestamp;
    if (userId == null || before == null || _isLoadingHistory) return;
    _isLoadingHistory = true;
    try {
      final List<Map<String, dynamic>> older;
      if (widget.aiRoomId != null && widget.aiRoomId!.isNotEmpty) {
        final json = await _ayueV3Service.getAiRoomMessages(
          userId: userId,
          aiRoomId: widget.aiRoomId!,
          limit: _olderMessagePageSize,
          before: before,
        );
        older = (json['messages'] is List ? json['messages'] : const [])
            .whereType<Map<String, dynamic>>()
            .toList();
        if (!mounted) return;
        setState(() {
          _hasMoreHistory = json['has_more'] == true;
        });
      } else {
        final conversation = await _ayueV3Service.getPublicConversationState(
          userId,
          limit: _olderMessagePageSize,
          before: before,
        );
        older = conversation.messages;
        if (!mounted) return;
        setState(() {
          _hasMoreHistory = conversation.hasMore;
        });
      }
      if (!mounted || older.isEmpty) return;
      setState(() {
        final olderEntries = older.map(
          (message) => _entryFromMessage(message, userId),
        );
        final existingEntries = List<_ChatEntry>.of(_messages);
        _messages
          ..clear()
          ..addAll(
            _deduplicateChatEntries([...olderEntries, ...existingEntries]),
          );
        _oldestMessageTimestamp = _messages.isEmpty
            ? null
            : _messages.first.timestamp;
      });
    } catch (_) {
      // History loading is best-effort; never interrupt the chat.
    } finally {
      _isLoadingHistory = false;
    }
  }

  @override
  void dispose() {
    unawaited(_roomUpdates.cancel());
    WidgetsBinding.instance.removeObserver(this);
    _titleRefreshTimer?.cancel();
    _roomMenuRevision.dispose();
    _completeVoiceChoice(null, '聊天室已關閉。');
    AppVoiceScopeRegistry.instance.unregister(this);
    final conversationId = _notificationConversationId;
    if (conversationId != null) {
      unawaited(
        PushNotificationService.instance.clearActiveChat(
          surface: NotificationSurface.publicAyue,
          conversationId: conversationId,
        ),
      );
    }
    _contextPollGeneration += 1;
    _proactiveTimer?.cancel();
    _progressTimer?.cancel();
    _matchStatusTimer?.cancel();
    unawaited(_voiceUpdateSubscription?.cancel());
    _streamingTextPacer.dispose();
    _messageController.dispose();
    _scrollController.removeListener(_onHistoryScroll);
    _scrollController.dispose();
    _matchmakingService.dispose();
    _ayueV3Service.dispose();
    super.dispose();
  }
}

class _ChatEntry {
  final String id;
  // UI identity only; never serialized as a server message or authority ID.
  final Object presentationIdentity;
  final String text;
  final bool isMe;
  final bool isMediatorCard;
  final Map<String, dynamic> metadata;
  final double timestamp;

  _ChatEntry({
    this.id = '',
    Object? presentationIdentity,
    required this.text,
    required this.isMe,
    this.isMediatorCard = false,
    this.metadata = const {},
    this.timestamp = 0,
  }) : presentationIdentity =
           presentationIdentity ?? (id.isEmpty ? Object() : id);

  Key get presentationKey => ValueKey<Object>(presentationIdentity);

  _ChatEntry withPresentationIdentity(Object identity) => _ChatEntry(
    id: id,
    presentationIdentity: identity,
    text: text,
    isMe: isMe,
    isMediatorCard: isMediatorCard,
    metadata: metadata,
    timestamp: timestamp,
  );
}

class _ChatBubble extends StatelessWidget {
  final String text;
  final bool isMe;
  final bool isMediatorCard;
  final Map<String, dynamic> metadata;
  final bool isActionFinished;
  final Future<void> Function(Map<String, dynamic> metadata)? onOpenMatchHub;
  final Future<void> Function(String choiceId, String action)? onChoiceAction;
  final Future<void> Function(Map<String, dynamic> metadata)?
  onOpenAcceptedChat;
  final void Function(String roomId, String? focusMatchId, String? namespace)?
  onOpenProposalRoom;
  final String? processingChoiceId;
  final bool? isNextSameSender;

  const _ChatBubble({
    super.key,
    required this.text,
    required this.isMe,
    this.isMediatorCard = false,
    this.metadata = const {},
    this.isActionFinished = false,
    this.onOpenMatchHub,
    this.onChoiceAction,
    this.onOpenAcceptedChat,
    this.onOpenProposalRoom,
    this.processingChoiceId,
    this.isNextSameSender,
  });

  @override
  Widget build(BuildContext context) {
    final isDrift = DreamyColors.isEtherealDrift(context);
    final interactionContent = !isMe
        ? _interactionContent(context, isDrift)
        : null;
    final double bottomMargin = isNextSameSender == true
        ? (isDrift ? 4.0 : 6.0)
        : (isNextSameSender == false
              ? (isDrift ? 14.0 : 22.0)
              : (isDrift ? 6.0 : 10.0));
    if (isMediatorCard) return _buildMediatorCard(context);
    return FadeInOnce(
      child: Padding(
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
                GlowAvatar(
                  size: isDrift ? 32 : 40,
                  fallbackIcon: Icons.auto_awesome,
                  glowColor: DreamyColors.accent,
                ),
                const SizedBox(width: 8),
              ],
            ],
            Flexible(
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width * 0.75,
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: isDrift ? 12 : 16,
                  vertical: isDrift ? 7 : 12,
                ),
                decoration: BoxDecoration(
                  color: isMe
                      ? DreamyColors.bubbleUser(context)
                      : DreamyColors.bubbleAI(context),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(isMe ? 18 : 4),
                    bottomRight: Radius.circular(isMe ? 4 : 18),
                  ),
                  border: Border.all(
                    color: DreamyColors.aiBubbleText(
                      context,
                    ).withValues(alpha: 0.08),
                    width: 0.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isMe ? 0.04 : 0.08),
                      blurRadius: isMe ? 0 : 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (interactionContent != null)
                      ...interactionContent
                    else
                      MarkdownMessageText(
                        text: text,
                        assistant: !isMe,
                        color: isMe
                            ? DreamyColors.userBubbleText(context)
                            : DreamyColors.aiBubbleText(context),
                        fontSize: AppFontSize.medium,
                        height: isDrift ? 1.4 : 1.5,
                      ),
                    if (!isMe && interactionContent == null)
                      ..._buildPresentationExtras(context),
                    if (!isMe && metadata['accepted_chat_cta'] == true)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: onOpenAcceptedChat == null
                                ? null
                                : () => onOpenAcceptedChat!(metadata),
                            icon: const Icon(Icons.forum_outlined, size: 17),
                            label: Text(
                              metadata['chat_reused'] == true ? '繼續聊天' : '開始聊天',
                            ),
                          ),
                        ),
                      ),
                    if (!isMe &&
                        metadata['event_type']?.toString() ==
                            'match_proposal_ready' &&
                        metadata['proposal_room_id']?.toString().isNotEmpty ==
                            true)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: FilledButton.tonalIcon(
                          onPressed: () => onOpenProposalRoom?.call(
                            metadata['destination_room_id']
                                        ?.toString()
                                        .trim()
                                        .isNotEmpty ==
                                    true
                                ? metadata['destination_room_id'].toString()
                                : metadata['proposal_room_id'].toString(),
                            metadata['focus_match_id']?.toString(),
                            AyueMatchProposalProjection.namespaceOf(metadata),
                          ),
                          icon: const Icon(Icons.favorite_outline_rounded),
                          label: const Text('查看這張邀請'),
                        ),
                      ),
                    if (!isMe && interactionContent == null)
                      _hubOnlyChoiceNoticeOrControls(
                        context,
                        metadata['choice_prompt'],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget>? _interactionContent(BuildContext context, bool isDrift) {
    final rawBlocks = metadata['interaction_blocks_v1'];
    final choice = AyueChatChoice.tryParse(metadata['choice_prompt']);
    if (rawBlocks is! List || rawBlocks.isEmpty || choice?.hubOnly == true) {
      return null;
    }
    final rawMessages = metadata['presentation_messages'];
    final messages = rawMessages is List
        ? rawMessages
              .map((item) => item.toString().trim())
              .where((item) => item.isNotEmpty)
              .toList()
        : <String>[text];
    final widgets = <Widget>[];
    final textIndices = <int>[];
    var confirmationCount = 0;
    var contactSelectionCount = 0;
    for (var position = 0; position < rawBlocks.length; position++) {
      final raw = rawBlocks[position];
      if (raw is! Map) return null;
      final block = Map<String, dynamic>.from(raw);
      switch (block['type']?.toString()) {
        case 'text':
          final index = block['message_index'];
          if (index is! int || index < 0 || index >= messages.length) {
            return null;
          }
          textIndices.add(index);
          widgets.add(
            MarkdownMessageText(
              text: messages[index],
              assistant: true,
              color: DreamyColors.aiBubbleText(context),
              fontSize: AppFontSize.medium,
              height: isDrift ? 1.4 : 1.5,
            ),
          );
          break;
        case 'confirmation':
          if (position == 0 ||
              choice == null ||
              block['slot'] != 'primary_write_confirmation') {
            return null;
          }
          confirmationCount++;
          widgets.addAll(_buildPresentationExtras(context));
          widgets.add(_buildInlineConfirmation(context, choice));
          break;
        case 'contact_selection':
          if (position == 0 || block['selection'] is! Map) return null;
          contactSelectionCount++;
          widgets.add(
            ContactSelectionCard(
              rawSelection: block['selection'],
              processingActionId: processingChoiceId,
              onSelected: onChoiceAction,
            ),
          );
          break;
        default:
          return null;
      }
    }
    if (confirmationCount + contactSelectionCount != 1 ||
        textIndices.length != messages.length ||
        textIndices.asMap().entries.any((entry) => entry.key != entry.value)) {
      return null;
    }
    return widgets;
  }

  Widget _buildInlineConfirmation(BuildContext context, AyueChatChoice choice) {
    final display = choice.display ?? const <String, String>{};
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: DreamyColors.brand(context).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: DreamyColors.brand(context).withValues(alpha: 0.25),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if ((display['title'] ?? '').isNotEmpty)
                Text(
                  display['title']!,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              if ((display['summary'] ?? '').isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(display['summary']!),
              ],
              if ((display['consequence'] ?? '').isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  display['consequence']!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: DreamyColors.textSubColor(context),
                  ),
                ),
              ],
              ChatChoiceControls(
                rawChoice: choice.toJson(),
                processing: choice.id == processingChoiceId,
                onSelected: onChoiceAction,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hubOnlyChoiceNoticeOrControls(
    BuildContext context,
    Object? rawChoice,
  ) {
    final map = rawChoice is Map ? Map<String, dynamic>.from(rawChoice) : null;
    final hubOnly =
        map?['hub_only'] == true ||
        (map?['confirm_label']?.toString().contains('接受') == true) ||
        (map?['confirm_label']?.toString().contains('撤回') == true) ||
        (map?['confirm_label']?.toString().contains('放棄') == true);
    if (hubOnly) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          '人物、指定主題與活動牽線邀請的接受、婉拒或撤回請到「阿月牽線」操作。',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: DreamyColors.textSubColor(context),
          ),
        ),
      );
    }
    return ChatChoiceControls(
      rawChoice: rawChoice,
      processing: AyueChatChoice.tryParse(rawChoice)?.id == processingChoiceId,
      onSelected: onChoiceAction,
    );
  }

  List<Widget> _buildPresentationExtras(BuildContext context) {
    final blocks = metadata['presentation_blocks'];
    final places = metadata['place_cards'];
    final sources = metadata['sources'];
    final extras = <Widget>[];

    if (blocks is List) {
      for (final raw in blocks.whereType<Map>()) {
        final block = Map<String, dynamic>.from(raw);
        final title = block['title']?.toString().trim() ?? '';
        final body =
            (block['markdown'] ??
                    block['text'] ??
                    block['body'] ??
                    block['content'])
                ?.toString()
                .trim() ??
            '';
        if (title.isEmpty && body.isEmpty) continue;
        extras.add(
          _InfoSurface(
            icon: Icons.auto_awesome_rounded,
            title: title.isEmpty ? '阿月整理' : title,
            body: body,
          ),
        );
      }
    }

    if (places is List) {
      for (final raw in places.whereType<Map>()) {
        final place = Map<String, dynamic>.from(raw);
        final name = place['name']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        final detail = <String>[
          place['address_summary']?.toString().trim() ?? '',
          place['distance_label']?.toString().trim() ?? '',
        ].where((item) => item.isNotEmpty).join(' · ');
        extras.add(
          _InfoSurface(icon: Icons.place_outlined, title: name, body: detail),
        );
      }
    }

    if (sources is List && sources.isNotEmpty) {
      extras.add(AyueSourcesSurface(sources: sources));
    }

    if (metadata['context_confirmation_needed'] == true) {
      extras.add(
        const _InfoSurface(
          icon: Icons.fact_check_outlined,
          title: '近期狀態待確認',
          body: '阿月整理了你最近的狀態，請確認後再更新。',
        ),
      );
    }
    if (metadata['calendar_state_changed'] == true) {
      extras.add(
        const _InfoSurface(
          icon: Icons.event_available_outlined,
          title: '行事曆已更新',
          body: '重新開啟行事曆即可看到最新狀態。',
        ),
      );
    }
    return extras;
  }

  Widget _buildMediatorCard(BuildContext context) {
    if (metadata[kAyueVoiceScriptCardKey] == true) {
      final reason = AyueMatchProposalProjection.reason(
        metadata,
        isReceiver: false,
        fallbackText: text,
      );
      return _buildVoiceScriptCard(context, reason.trim().isNotEmpty ? reason : text);
    }
    final isEvent = AyueMatchProposalProjection.isEventInvitation(metadata);
    final event = AyueMatchProposalProjection.eventFrom(metadata);

    final proposalRole = metadata['proposal_role']?.toString() ?? '';
    final eventType = metadata['event_type']?.toString() ?? '';
    final isReceiver =
        proposalRole == 'receiver' || eventType == 'incoming_match_interest';
    final reason = AyueMatchProposalProjection.reason(
      metadata,
      isReceiver: isReceiver,
      fallbackText: text,
    );
    final canonicalStatus = metadata['canonical_status']?.toString() ?? '';
    final terminalLabel = AyueMatchProposalProjection.terminalLabel(
      canonicalStatus,
      decisionAction: metadata['decision_action']?.toString() ?? '',
      chatReused: metadata['chat_reused'] == true,
    );

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 8, end: 0),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: (1 - value / 8).clamp(0, 1).toDouble(),
          child: Transform.translate(offset: Offset(0, value), child: child),
        );
      },
      child: Padding(
        padding: const EdgeInsets.only(left: 46, right: 18, bottom: 18),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.82,
            ),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: DreamyColors.brand(context).withValues(alpha: 0.26),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: DreamyColors.textPrimaryColor(
                  context,
                ).withValues(alpha: 0.18),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 16,
                      color: DreamyColors.textPrimaryColor(context),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isEvent ? '活動牽線提案' : '阿月牽線提案',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  reason.trim().isNotEmpty ? reason : text,
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    height: 1.45,
                  ),
                ),
                if (isEvent && event != null) ...[
                  const SizedBox(height: 12),
                  EventProposalDetails(
                    event: event,
                    foregroundColor: DreamyColors.textPrimaryColor(context),
                  ),
                ],
                const SizedBox(height: 14),
                if (isActionFinished ||
                    AyueMatchProposalProjection.isTerminal(canonicalStatus))
                  Text(
                    terminalLabel,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: DreamyColors.textPrimaryColor(
                        context,
                      ).withValues(alpha: 0.62),
                    ),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: onOpenMatchHub == null
                          ? null
                          : () => onOpenMatchHub!(metadata),
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('查看阿月牽線'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 語音腳本的假牽線卡片：外觀與阿月牽線提案一致，但沒有任何真實按鈕。
  Widget _buildVoiceScriptCard(BuildContext context, String reason) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 8, end: 0),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: (1 - value / 8).clamp(0, 1).toDouble(),
          child: Transform.translate(offset: Offset(0, value), child: child),
        );
      },
      child: Padding(
        padding: const EdgeInsets.only(left: 46, right: 18, bottom: 18),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.82,
            ),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: DreamyColors.brand(context).withValues(alpha: 0.26),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: DreamyColors.textPrimaryColor(
                  context,
                ).withValues(alpha: 0.18),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 16,
                      color: DreamyColors.textPrimaryColor(context),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '阿月牽線提案',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  reason,
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoSurface extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;

  const _InfoSurface({
    required this.icon,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DreamyColors.brand(context).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: DreamyColors.textPrimaryColor(context).withValues(alpha: 0.1),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: DreamyColors.textPrimaryColor(context)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.labelLarge),
                if (body.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  MarkdownMessageText(
                    text: body,
                    assistant: true,
                    color: DreamyColors.textSubColor(context),
                    fontSize: AppFontSize.medium,
                    height: 1.35,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ThinkingBubble extends StatefulWidget {
  final AgentActivityFeed feed;
  final String streamingText;

  const _ThinkingBubble({required this.feed, required this.streamingText});

  @override
  State<_ThinkingBubble> createState() => _ThinkingBubbleState();
}

class _ThinkingBubbleState extends State<_ThinkingBubble> {
  @override
  Widget build(BuildContext context) {
    final isDrift = DreamyColors.isEtherealDrift(context);
    final ink = DreamyColors.aiBubbleText(context);
    final currentEntry = widget.feed.entries.last;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          GlowAvatar(
            size: isDrift ? 32 : 40,
            fallbackIcon: Icons.auto_awesome,
            glowColor: DreamyColors.accent,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              key: const ValueKey<String>('ayue_activity_log'),
              constraints: BoxConstraints(
                maxWidth: (MediaQuery.sizeOf(context).width * 0.75).clamp(
                  0.0,
                  320.0,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: DreamyColors.bubbleAI(context),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                  bottomLeft: Radius.circular(4),
                ),
                border: Border.all(
                  color: ink.withValues(alpha: 0.08),
                  width: 0.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 7,
                    children: [
                      Text(
                        '阿月的小腦袋轉轉中',
                        style: TextStyle(
                          color: ink,
                          fontSize: AppFontSize.small,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (!MediaQuery.disableAnimationsOf(context))
                        const TypingIndicator(),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      currentEntry.text,
                      style: TextStyle(
                        color: ink,
                        fontSize: AppFontSize.medium,
                        height: 1.4,
                      ),
                    ),
                  ),
                  if (widget.streamingText.isNotEmpty) ...[
                    const SizedBox(height: 9),
                    Container(height: 0.5, color: ink.withValues(alpha: 0.12)),
                    const SizedBox(height: 9),
                    Semantics(
                      label: '回答仍在產生',
                      child: MarkdownMessageText(
                        text: widget.streamingText,
                        assistant: true,
                        color: ink,
                        fontSize: AppFontSize.medium,
                        height: isDrift ? 1.4 : 1.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MatchSearchBubble extends StatelessWidget {
  final AyueMatchSearchState state;
  final VoidCallback onCancel;

  const _MatchSearchBubble({required this.state, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    const labels = <String, String>{
      'loading_profile': '先把你的近況整理好',
      'vector_search': '阿月正在翻翻名單',
      'candidate_qualification': '看看彼此是否適合認識',
      'matchmaker_request': '阿月正在請媒人評估',
      'matchmaker_response': '確認媒人的建議',
      'proposal_write': '整理牽線提案',
    };
    final progress = state.progress.clamp(0, 100);
    return Padding(
      padding: const EdgeInsets.only(left: 46, right: 18, bottom: 18),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        radius: 18,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              labels[state.step] ?? '阿月努力牽線中',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: progress == 0 ? null : progress / 100,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    progress == 0 ? '努力中' : '階段進度 $progress%',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
                if (state.cancellable)
                  TextButton(onPressed: onCancel, child: const Text('取消搜尋')),
              ],
            ),
            if (state.step == 'matchmaker_request')
              Text(
                '正在等待媒人回覆；逾時會回報失敗，不代表已配對成功。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}

class _HistoryLoadingBubble extends StatelessWidget {
  const _HistoryLoadingBubble();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: DreamyColors.brand(context),
          ),
        ),
      ),
    );
  }
}
