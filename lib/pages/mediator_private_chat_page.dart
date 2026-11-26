import 'package:dating_app/theme/app_typography.dart';
import '../navigation/app_page_route.dart';
import '../widgets/chat_composer_input.dart';
import '../services/app_session.dart';
import '../services/app_voice/app_voice_conversation_updates.dart';
import '../services/app_voice/app_voice_interaction.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_scope.dart';
import '../services/app_voice/app_voice_visible_choice_registry.dart';
import '../services/app_voice/ayue_whisper_script_history.dart';
import '../services/app_voice/ayue_whisper_script_preferences.dart';
import '../services/cache/room_cache_mixin.dart';
import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/chat_media.dart';
import '../services/agent_activity_feed.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/matchmaking_api_service.dart';
import '../services/notification_api_service.dart';
import '../services/push_notification_service.dart';
import '../services/streaming_text_pacer.dart';
import '../widgets/chat_gif_content.dart';
import '../widgets/chat_choice_controls.dart';
import '../widgets/custom_widgets.dart';
import 'ayue_calendar_page.dart';
import 'ayue_memory_page.dart';
import 'whisper_script_page.dart';

const String kMediatorDateCoordinationQuickAction = '幫我問對方要不要一起安排約會';
const Duration kPrivateToolProgressMinimumVisibility = Duration(
  milliseconds: 1200,
);

@visibleForTesting
bool shouldShowPrivateWaitingIndicator({
  required bool isPending,
  required String text,
}) => isPending && (text.trim().isEmpty || text.trim() == '阿月看一下...');

@visibleForTesting
bool shouldRevealPrivateProgressImmediately(String eventType) =>
    eventType == 'tool_started';

@visibleForTesting
Duration remainingPrivateToolProgressVisibility(Duration elapsed) {
  final remaining = kPrivateToolProgressMinimumVisibility - elapsed;
  return remaining.isNegative ? Duration.zero : remaining;
}

@visibleForTesting
Map<String, String>? normalizePrivateRelationshipMemoryEntry(Object? raw) {
  if (raw is! Map) return null;
  final entry = Map<String, dynamic>.from(raw);
  if (entry['kind']?.toString() != 'relationship_memory_entry') return null;
  final title = entry['title']?.toString().trim() ?? '';
  final summary = entry['summary']?.toString().trim() ?? '';
  final label = entry['label']?.toString().trim() ?? '';
  final placement = entry['placement']?.toString() ?? '';
  if (title.isEmpty ||
      summary.isEmpty ||
      label.isEmpty ||
      !const {'before_reply', 'after_reply'}.contains(placement)) {
    return null;
  }
  return <String, String>{
    'title': title,
    'summary': summary,
    'label': label,
    'placement': placement,
  };
}

class MediatorPrivateChatPage extends StatefulWidget {
  final String currentUserId;
  final String otherUserId;
  final String otherUserName;
  final MatchmakingApiService? matchmakingService;
  final AyueV3ApiService? ayueV3Service;
  final String? initialVoiceMessage;
  final ValueChanged<String>? onInitialVoiceReply;
  final ValueChanged<String>? onInitialVoiceError;
  final ValueChanged<AyueV3FinalResponse>? onInitialVoiceResponse;

  const MediatorPrivateChatPage({
    super.key,
    required this.currentUserId,
    required this.otherUserId,
    required this.otherUserName,
    this.matchmakingService,
    this.ayueV3Service,
    this.initialVoiceMessage,
    this.onInitialVoiceReply,
    this.onInitialVoiceError,
    this.onInitialVoiceResponse,
  });

  @override
  State<MediatorPrivateChatPage> createState() =>
      _MediatorPrivateChatPageState();
}

class _MediatorPrivateChatPageState extends State<MediatorPrivateChatPage>
    with RoomCacheMixin<MediatorPrivateChatPage>
    implements AppVoicePageScope {
  late final MatchmakingApiService _matchmakingService =
      widget.matchmakingService ?? MatchmakingApiService();
  late final AyueV3ApiService _ayueV3Service =
      widget.ayueV3Service ?? AyueV3ApiService();
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<_PrivateChatEntry> _messages = [];
  bool _isLoading = true;
  bool _isSending = false;
  bool _notificationsEnabled = true;
  bool _isUpdatingNotifications = false;
  Timer? _pollingTimer;
  StreamSubscription<AppVoiceConversationUpdate>? _voiceUpdateSubscription;

  static const List<String> _quickActions = [
    kMediatorDateCoordinationQuickAction,
    '你看完我們最近聊天，有什麼觀察？',
  ];

  static const Duration _whisperScriptHoldDuration = Duration(seconds: 3);
  static const Duration _whisperScriptThinkingDelay = Duration(
    milliseconds: 650,
  );

  Timer? _whisperTitleHoldTimer;
  bool _whisperScriptPageOpen = false;
  AyueWhisperScriptRoomState _whisperScriptState =
      const AyueWhisperScriptRoomState();

  late final StreamingTextPacer _streamingTextPacer;
  int? _streamingPendingIndex;
  bool _showProgress = false;
  bool _activityStarted = false;
  AgentActivityFeed _activityFeed = AgentActivityFeed.start();
  String _streamingVisibleText = '';
  Timer? _progressTimer;
  Stopwatch? _toolProgressStopwatch;
  String? _processingChoiceId;
  Completer<(AyueV3FinalResponse?, String?)>? _voiceChoiceOutcome;
  bool _initialVoiceMessageSent = false;

  Map<String, dynamic> _voiceScreenContent() {
    final readable = _messages
        .where(
          (message) => !message.isPending && message.text.trim().isNotEmpty,
        )
        .toList(growable: false);
    final visible = readable.length <= 20
        ? readable
        : readable.sublist(readable.length - 20);
    return <String, dynamic>{
      'kind': 'private_ayue_messages',
      'content_permission': 'private_ayue',
      'title': widget.otherUserName,
      'item_count': readable.length,
      'truncated': readable.length > visible.length,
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
  AppVoicePageContext get voiceContext => AppVoicePageContext(
    scope: 'ayue_private',
    featureStatus: <String, dynamic>{'contact_name': widget.otherUserName},
    screen: <String, dynamic>{
      'surface_id': 'private_chat',
      'ready': !_isLoading && !_isSending,
      'items': const <Map<String, dynamic>>[],
      'selected_ref': '',
      'available_actions': const ['ayue.private_query', 'ui.choice.activate'],
      'content': _voiceScreenContent(),
    },
  );

  @override
  void initState() {
    super.initState();
    _streamingTextPacer = StreamingTextPacer(onText: _renderStreamingText);
    AppVoiceScopeRegistry.instance.register(this);
    _voiceUpdateSubscription = AppVoiceConversationUpdates.instance.stream
        .listen(_handleVoiceConversationUpdate);
    unawaited(_activatePrivateChat());
    unawaited(_refreshWhisperScriptMode());
    unawaited(_loadWhisperScriptHistory());
    unawaited(_loadNotificationPreference());
    unawaited(
      _openCachedConversation().then((_) => _sendInitialVoiceMessage()),
    );
    _startPolling();
  }

  void _handleVoiceConversationUpdate(AppVoiceConversationUpdate update) {
    if (!mounted ||
        update.surface != AppVoiceConversationSurface.privateAyue ||
        update.userId != widget.currentUserId ||
        update.otherUserId != widget.otherUserId) {
      return;
    }
    unawaited(_loadMessages(silent: true));
  }

  String get _conversationId =>
      'mediator_private::${widget.currentUserId}::${widget.otherUserId}';

  String get _whisperRoomKey => AyueWhisperScriptPreferences.roomKey(
    userId: widget.currentUserId,
    otherUserId: widget.otherUserId,
  );

  bool get _canCompose => roomActionsEnabled || _whisperScriptState.hasScript;

  Future<void> _refreshWhisperScriptMode() async {
    final preferences = AyueWhisperScriptPreferences.instance;
    await preferences.load();
    if (!mounted) return;
    setState(() {
      _whisperScriptState = preferences.stateFor(_whisperRoomKey);
    });
  }

  void _startWhisperTitleHold() {
    _whisperTitleHoldTimer?.cancel();
    _whisperTitleHoldTimer = Timer(_whisperScriptHoldDuration, () {
      _whisperTitleHoldTimer = null;
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      unawaited(_openWhisperScriptPage());
    });
  }

  void _cancelWhisperTitleHold() {
    _whisperTitleHoldTimer?.cancel();
    _whisperTitleHoldTimer = null;
  }

  Future<void> _openWhisperScriptPage() async {
    if (_whisperScriptPageOpen) return;
    _whisperScriptPageOpen = true;
    try {
      await Navigator.of(context).push<void>(
        AppPageRoute<void>(
          builder: (_) => WhisperScriptPage(
            currentUserId: widget.currentUserId,
            otherUserId: widget.otherUserId,
            otherUserName: widget.otherUserName,
          ),
        ),
      );
      if (!mounted) return;
      await _refreshWhisperScriptMode();
      await _loadMessages(silent: true);
    } finally {
      _whisperScriptPageOpen = false;
    }
  }

  Future<void> _activatePrivateChat() {
    return PushNotificationService.instance.activateChat(
      userId: widget.currentUserId,
      surface: NotificationSurface.mediatorPrivate,
      conversationId: _conversationId,
      otherUserId: widget.otherUserId,
    );
  }

  Future<void> _loadNotificationPreference() async {
    final preferences = await PushNotificationService.instance
        .loadPreferences();
    if (!mounted) return;
    setState(() {
      _notificationsEnabled = preferences.enabledFor(
        NotificationSurface.mediatorPrivate,
        targetId: widget.otherUserId,
      );
    });
    await _activatePrivateChat();
  }

  Future<void> _toggleNotifications() async {
    if (_isUpdatingNotifications) return;
    setState(() => _isUpdatingNotifications = true);
    try {
      final next = !_notificationsEnabled;
      final preferences = await PushNotificationService.instance.setPreference(
        scope: 'mediator_private',
        enabled: next,
        targetId: widget.otherUserId,
      );
      if (!mounted) return;
      setState(() {
        _notificationsEnabled = preferences.enabledFor(
          NotificationSurface.mediatorPrivate,
          targetId: widget.otherUserId,
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(next ? '已開啟這段悄悄話的通知。' : '已關閉這段悄悄話的通知。')),
      );
    } catch (_) {
      if (mounted) _showError('通知設定更新失敗，請稍後再試。');
    } finally {
      if (mounted) setState(() => _isUpdatingNotifications = false);
    }
  }

  @override
  Map<String, dynamic>? exportRoomSnapshot() => _isLoading || _isSending
      ? null
      : {
          'messages': _messages
              .where((m) => !m.isPending)
              .map(
                (m) => <String, dynamic>{
                  'id': m.id,
                  'timestamp': m.timestamp,
                  'content': m.text,
                  'is_me': m.isMe,
                  'metadata': m.metadata,
                  'media_uri': m.media?.uri.toString(),
                },
              )
              .toList(),
        };
  @override
  void applyRoomSnapshot(Map<String, dynamic> snapshot) {
    _messages
      ..clear()
      ..addAll(
        (snapshot['messages'] as List? ?? []).whereType<Map>().map(
          (m) => _PrivateChatEntry(
            id: m['id']?.toString() ?? '',
            timestamp: (m['timestamp'] as num?)?.toDouble() ?? 0,
            text: m['content']?.toString() ?? '',
            isMe: m['is_me'] == true,
            metadata: Map<String, dynamic>.from(m['metadata'] as Map? ?? {}),
            media: m['media_uri'] == null
                ? null
                : ChatMedia(uri: Uri.parse(m['media_uri'].toString())),
          ),
        ),
      );
    _isLoading = false;
    AppVoiceScopeRegistry.instance.changed(this);
  }

  @override
  Future<void> refreshCachedRoom() => _loadMessages(silent: true);
  Future<void> _openCachedConversation() async {
    final restored = await bindRoomCache(
      widget.currentUserId,
      'private:${widget.otherUserId}',
    );
    if (mounted && restored) _scrollToEnd();
    if (!mounted) return;
    await _loadMessages(silent: restored);
  }

  void _startPolling() {
    _pollingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _loadMessages(silent: true);
    });
  }

  bool get _isNearBottom {
    if (!_scrollController.hasClients) return true;
    return _scrollController.offset < 120;
  }

  Future<void> _loadMessages({bool silent = false}) async {
    if (_isSending) return;
    final localEntries = _loadWhisperScriptEntries();
    if (AppSession.instance.readOnly) {
      final currentConfirmed = _messages
          .where((message) => !message.isPending)
          .toList();
      final pendingLocals = _messages
          .where((message) => message.isPending)
          .toList();
      setState(() {
        _messages
          ..clear()
          ..addAll(
            _mergeConfirmedEntries(
              serverEntries: currentConfirmed,
              localEntries: localEntries,
            ),
          )
          ..addAll(pendingLocals);
        _isLoading = false;
      });
      return;
    }
    try {
      final messages = await _matchmakingService.getMediatorPrivateMessages(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
      );
      if (!mounted || _isSending) return;
      final push = PushNotificationService.instance;
      if (push.isExactChatActive(
        NotificationSurface.mediatorPrivate,
        _conversationId,
      )) {
        unawaited(
          push.markRead(
            userId: widget.currentUserId,
            surface: NotificationSurface.mediatorPrivate,
            conversationId: _conversationId,
          ),
        );
      }

      setState(markRoomSynced);
      final newEntries = _mergeConfirmedEntries(
        serverEntries: _retainHistoryPresentationIdentities(
          messages
              .map(
                (message) => _PrivateChatEntry(
                  id: message.id,
                  timestamp: message.timestamp,
                  text: message.content,
                  isMe: message.senderId == widget.currentUserId,
                  media: message.media,
                  metadata: Map<String, dynamic>.from(message.metadata),
                ),
              )
              .toList(),
        ),
        localEntries: localEntries,
      );
      final wasNearBottom = _isNearBottom;
      final restoreScroll = preserveChatScroll(
        _scrollController,
        reverse: true,
      );

      bool hasChanged = false;
      final currentConfirmed = _messages.where((m) => !m.isPending).toList();
      if (newEntries.length != currentConfirmed.length) {
        hasChanged = true;
      } else {
        for (var i = 0; i < newEntries.length; i++) {
          if (newEntries[i].text != currentConfirmed[i].text ||
              newEntries[i].isMe != currentConfirmed[i].isMe ||
              newEntries[i].media?.uri != currentConfirmed[i].media?.uri ||
              newEntries[i].choiceState != currentConfirmed[i].choiceState) {
            hasChanged = true;
            break;
          }
        }
      }

      if (hasChanged || _isLoading) {
        final pendingLocals = _messages.where((m) => m.isPending).toList();
        setState(() {
          _messages
            ..clear()
            ..addAll(newEntries)
            ..addAll(pendingLocals);
          _isLoading = false;
        });
        AppVoiceScopeRegistry.instance.changed(this);

        if (!silent || (hasChanged && wasNearBottom)) {
          _scrollToEnd();
        } else {
          restoreScroll();
        }
      }
    } catch (e) {
      if (!mounted) return;
      final currentConfirmed = _messages
          .where((message) => !message.isPending)
          .toList();
      final pendingLocals = _messages
          .where((message) => message.isPending)
          .toList();
      setState(() {
        _messages
          ..clear()
          ..addAll(
            _mergeConfirmedEntries(
              serverEntries: currentConfirmed,
              localEntries: localEntries,
            ),
          )
          ..addAll(pendingLocals);
        _isLoading = false;
      });
      if (!silent) _showError(e.toString());
    }
  }

  Future<void> _loadWhisperScriptHistory() async {
    await AyueWhisperScriptHistory.instance.load();
    if (!mounted || _isSending) return;
    final localEntries = _loadWhisperScriptEntries();
    if (localEntries.isEmpty) return;
    final currentConfirmed = _messages
        .where((message) => !message.isPending)
        .toList();
    final pendingLocals = _messages
        .where((message) => message.isPending)
        .toList();
    setState(() {
      _messages
        ..clear()
        ..addAll(
          _mergeConfirmedEntries(
            serverEntries: currentConfirmed,
            localEntries: localEntries,
          ),
        )
        ..addAll(pendingLocals);
    });
  }

  List<_PrivateChatEntry> _loadWhisperScriptEntries() {
    final history = AyueWhisperScriptHistory.instance;
    final entries = <_PrivateChatEntry>[];
    for (final record in history.recordsFor(_whisperRoomKey)) {
      if (record.userText.trim().isNotEmpty) {
        entries.add(
          _PrivateChatEntry(
            id: 'whisper-script:${record.id}:me',
            timestamp: record.timestamp,
            text: record.userText,
            isMe: true,
            metadata: const <String, dynamic>{'whisper_script': true},
          ),
        );
      }
      if (record.ayueText.trim().isNotEmpty) {
        entries.add(
          _PrivateChatEntry(
            id: 'whisper-script:${record.id}:ayue',
            timestamp: record.timestamp + 0.001,
            text: record.ayueText,
            isMe: false,
            metadata: const <String, dynamic>{'whisper_script': true},
          ),
        );
      }
    }
    return entries;
  }

  List<_PrivateChatEntry> _mergeConfirmedEntries({
    required List<_PrivateChatEntry> serverEntries,
    required List<_PrivateChatEntry> localEntries,
  }) {
    final merged = <_PrivateChatEntry>[];
    final seenIds = <String>{};
    for (final entry in <_PrivateChatEntry>[
      ...serverEntries,
      ...localEntries,
    ]) {
      if (entry.id.isNotEmpty && !seenIds.add(entry.id)) continue;
      merged.add(entry);
    }
    merged.sort((a, b) {
      final byTimestamp = a.timestamp.compareTo(b.timestamp);
      if (byTimestamp != 0) return byTimestamp;
      return a.id.compareTo(b.id);
    });
    return merged;
  }

  Future<void> _sendInitialVoiceMessage() async {
    if (_initialVoiceMessageSent || !mounted) return;
    final prompt = widget.initialVoiceMessage?.trim() ?? '';
    if (prompt.isEmpty) return;
    if (!roomActionsEnabled) {
      _initialVoiceMessageSent = true;
      widget.onInitialVoiceError?.call('離線模式不能詢問阿月悄悄話。');
      return;
    }
    _initialVoiceMessageSent = true;
    final interaction = AppVoiceInteractionController.instance;
    if (interaction.animationsEnabled) {
      await interaction.waitForAnchor('voice.ayue.private.composer');
    }
    await interaction.typeText(
      _messageController,
      prompt,
      anchorIds: const <String>['voice.ayue.private.composer'],
      tapFirst: true,
    );
    if (!mounted) return;
    _messageController.clear();
    await _sendMessage(
      overrideText: prompt,
      onReply: widget.onInitialVoiceReply,
      onError: widget.onInitialVoiceError,
      onResponse: widget.onInitialVoiceResponse,
    );
  }

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    if (action.intent != 'ayue.private_query' &&
        action.intent != 'ui.choice.activate') {
      return const AppVoiceActionResult.failure('這個悄悄話操作目前不支援。');
    }
    final requestedContact =
        action.arguments['contact_name']?.toString().trim() ?? '';
    if (requestedContact.isNotEmpty &&
        _normalizedName(requestedContact) !=
            _normalizedName(widget.otherUserName)) {
      return AppVoiceActionResult.failure(
        '目前開啟的是${widget.otherUserName}的悄悄話，請重新指定對象。',
      );
    }
    final prompt = action.intent == 'ui.choice.activate'
        ? (action.arguments['action']?.toString() == 'cancel' ? '取消' : '確認')
        : action.arguments['question']?.toString().trim() ?? '';
    if (prompt.isEmpty) {
      return const AppVoiceActionResult.failure('悄悄話問題是空的。');
    }
    final choiceAction =
        action.intent == 'ui.choice.activate' ||
            _latestPendingChoice() != null ||
            AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice
        ? _voiceChoiceAction(prompt)
        : null;
    AyueV3FinalResponse? response;
    String? error;
    if (choiceAction != null) {
      await AppVoiceInteractionController.instance.animateTap(
        anchorIds: <String>['voice.choice.$choiceAction'],
      );
      // Voice actions can arrive before ChatChoiceControls has completed its
      // post-frame registry registration. Prefer the choice in this page's
      // own authoritative message list, and use the registry only as a
      // compatibility fallback for a just-rendered card.
      final pendingChoice = _latestPendingChoice();
      if (pendingChoice != null) {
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
          onTimeout: () => (null, '按鈕已觸發，但等待悄悄話結果逾時。'),
        );
        response = outcome.$1;
        error = outcome.$2;
      }
    } else {
      final interaction = AppVoiceInteractionController.instance;
      if (interaction.animationsEnabled) {
        await interaction.waitForAnchor('voice.ayue.private.composer');
      }
      await interaction.typeText(
        _messageController,
        prompt,
        anchorIds: const <String>['voice.ayue.private.composer'],
        tapFirst: true,
      );
      if (!mounted) {
        return const AppVoiceActionResult.failure('悄悄話頁已關閉，沒有送出問題。');
      }
      _messageController.clear();
      await _sendMessage(
        overrideText: prompt,
        onResponse: (value) => response = value,
        onError: (value) => error = value,
      );
    }
    final finalResponse = response;
    if (finalResponse == null) {
      return AppVoiceActionResult.failure(error ?? '悄悄話這次沒有完成回覆。');
    }
    if (choiceAction == 'confirm' &&
        action.arguments['domain']?.toString() == 'calendar' &&
        !finalResponse.calendarStateChanged) {
      return const AppVoiceActionResult.failure('行事曆尚未真的變更，我沒有把它當成成功。');
    }
    if (finalResponse.calendarStateChanged && mounted) {
      unawaited(
        Navigator.of(context).push<void>(
          AppPageRoute<void>(
            builder: (_) => AyueCalendarPage(userId: widget.currentUserId),
          ),
        ),
      );
    }
    final reply = finalResponse.messages
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .join('\n\n');
    final spokenReply = reply.isNotEmpty ? reply : finalResponse.reply.trim();
    return spokenReply.isEmpty
        ? const AppVoiceActionResult.failure('悄悄話這次沒有文字回覆。')
        : AppVoiceActionResult.success(spokenReply);
  }

  String _normalizedName(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？]'), '');

  String? _voiceChoiceAction(String message) {
    return appVoiceVisibleChoiceAction(message);
  }

  AyueChatChoice? _latestPendingChoice() {
    for (final message in _messages.reversed) {
      final choice = AyueChatChoice.tryParse(message.metadata['choice_prompt']);
      if (choice != null && choice.state == 'pending' && !choice.isExpired) {
        return choice;
      }
    }
    return null;
  }

  List<_PrivateChatEntry> _retainHistoryPresentationIdentities(
    List<_PrivateChatEntry> incoming,
  ) {
    final byId = {
      for (final entry in _messages)
        if (entry.id.isNotEmpty) entry.id: entry.presentationIdentity,
    };
    return incoming
        .map(
          (entry) => _PrivateChatEntry(
            id: entry.id,
            presentationIdentity: byId[entry.id] ?? entry.presentationIdentity,
            timestamp: entry.timestamp,
            text: entry.text,
            isMe: entry.isMe,
            isPending: entry.isPending,
            media: entry.media,
            metadata: entry.metadata,
          ),
        )
        .toList();
  }

  Future<void> _sendWhisperScriptMessage({
    required String text,
    required String line,
    required int lineIndex,
    ValueChanged<String>? onReply,
    ValueChanged<String>? onError,
    ValueChanged<AyueV3FinalResponse>? onResponse,
  }) async {
    final recordId = '${DateTime.now().microsecondsSinceEpoch}-$lineIndex';
    final timestamp = DateTime.now().millisecondsSinceEpoch / 1000;
    final userEntryId = 'whisper-script:$recordId:me';
    final pendingIndex = _messages.length + 1;
    setState(() {
      _messages.add(
        _PrivateChatEntry(
          id: userEntryId,
          timestamp: timestamp,
          text: text,
          isMe: true,
          metadata: const <String, dynamic>{'whisper_script': true},
        ),
      );
      _messages.add(
        _PrivateChatEntry(
          text: '阿月看一下...',
          isMe: false,
          isPending: true,
          presentationIdentity: Object(),
        ),
      );
      _isSending = true;
      _processingChoiceId = null;
      _showProgress = false;
      _activityStarted = false;
      _activityFeed = AgentActivityFeed.start();
      _streamingVisibleText = '';
    });
    _progressTimer?.cancel();
    _progressTimer = null;
    _toolProgressStopwatch = null;
    _scrollToEnd(animated: true);
    _streamingPendingIndex = pendingIndex;
    _streamingTextPacer.reset();

    try {
      await Future<void>.delayed(_whisperScriptThinkingDelay);
      if (!mounted) return;
      _streamingTextPacer.add(line);
      await _streamingTextPacer.drain();
      if (!mounted) return;
      final response = AyueV3FinalResponse.scripted(line);
      await AyueWhisperScriptHistory.instance.append(
        AyueWhisperScriptHistoryRecord(
          id: recordId,
          userText: text,
          ayueText: line,
          lineIndex: lineIndex,
          timestamp: timestamp,
        ),
        roomKeyValue: _whisperRoomKey,
      );
      await AyueWhisperScriptPreferences.instance.advanceProgress(
        _whisperRoomKey,
      );
      final nextState = AyueWhisperScriptPreferences.instance.stateFor(
        _whisperRoomKey,
      );
      if (!mounted) return;
      setState(() {
        if (pendingIndex < _messages.length &&
            _messages[pendingIndex].isPending) {
          _messages[pendingIndex] = _PrivateChatEntry(
            id: 'whisper-script:$recordId:ayue',
            timestamp: timestamp + 0.001,
            text: line,
            isMe: false,
            metadata: const <String, dynamic>{'whisper_script': true},
          );
        }
        _whisperScriptState = nextState;
        _streamingPendingIndex = null;
        _streamingVisibleText = '';
      });
      _streamingTextPacer.reset();
      AppVoiceScopeRegistry.instance.changed(this);
      onResponse?.call(response);
      onReply?.call(line);
    } catch (error) {
      await _streamingTextPacer.drain();
      _streamingTextPacer.reset();
      _streamingPendingIndex = null;
      _streamingVisibleText = '';
      if (mounted) {
        setState(() {
          if (pendingIndex < _messages.length &&
              _messages[pendingIndex].isPending) {
            _messages.removeAt(pendingIndex);
          }
          final userIndex = _messages.indexWhere(
            (message) => message.id == userEntryId,
          );
          if (userIndex >= 0) _messages.removeAt(userIndex);
        });
        _showError('腳本回覆失敗：$error');
      }
      onError?.call(error.toString());
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
          _processingChoiceId = null;
          _showProgress = false;
          _activityStarted = false;
          _toolProgressStopwatch = null;
        });
      }
    }
  }

  Future<void> _sendMessage({
    String? overrideText,
    String? choiceId,
    String? choiceAction,
    ValueChanged<String>? onReply,
    ValueChanged<String>? onError,
    ValueChanged<AyueV3FinalResponse>? onResponse,
  }) async {
    final text = (overrideText ?? _messageController.text).trim();
    var effectiveChoiceId = choiceId;
    var effectiveChoiceAction = choiceAction;
    var isChoiceAction =
        effectiveChoiceId?.isNotEmpty == true &&
        effectiveChoiceAction?.isNotEmpty == true;
    if (!isChoiceAction) {
      final typedAction = _voiceChoiceAction(text);
      final pendingChoice = typedAction == null ? null : _latestPendingChoice();
      if (typedAction != null && pendingChoice != null) {
        effectiveChoiceId = pendingChoice.id;
        effectiveChoiceAction = typedAction;
        isChoiceAction = true;
      }
    }
    if ((!isChoiceAction && text.isEmpty) || _isSending) {
      _completeVoiceChoice(null, '阿月正忙碌或悄悄話問題是空的。');
      onError?.call('阿月正忙碌或悄悄話問題是空的。');
      return;
    }
    if (!isChoiceAction && _whisperScriptState.hasScript) {
      if (_whisperScriptState.isFinished) {
        const message = '劇本已演完，請到「悄悄話腳本」頁重設進度。';
        _showError(message);
        onError?.call(message);
        return;
      }
      _messageController.clear();
      return _sendWhisperScriptMessage(
        text: text,
        line: _whisperScriptState.nextLine!,
        lineIndex: _whisperScriptState.progress,
        onReply: onReply,
        onError: onError,
        onResponse: onResponse,
      );
    }
    if (!roomActionsEnabled) {
      _completeVoiceChoice(null, '目前這個悄悄話房間無法送出訊息。');
      onError?.call('目前這個悄悄話房間無法送出訊息。');
      return;
    }
    if (!isChoiceAction) _messageController.clear();
    final pendingIndex = _messages.length + (isChoiceAction ? 0 : 1);
    setState(() {
      if (!isChoiceAction) {
        _messages.add(_PrivateChatEntry(text: text, isMe: true));
      }
      _messages.add(
        _PrivateChatEntry(
          text: '阿月看一下...',
          isMe: false,
          isPending: true,
          presentationIdentity: Object(),
        ),
      );
      _isSending = true;
      _processingChoiceId = isChoiceAction ? effectiveChoiceId : null;
      _showProgress = false;
      _activityStarted = false;
      _activityFeed = AgentActivityFeed.start();
      _streamingVisibleText = '';
    });
    _progressTimer?.cancel();
    _toolProgressStopwatch = null;
    _progressTimer = Timer(const Duration(milliseconds: 250), () {
      _progressTimer = null;
      if (!mounted || !_isSending || !_activityStarted) return;
      setState(() => _showProgress = true);
      _scrollToEnd();
    });
    _scrollToEnd(animated: true);
    _streamingPendingIndex = pendingIndex;
    _streamingTextPacer.reset();

    try {
      AyueV3FinalResponse? response;
      await for (final event in _ayueV3Service.streamPrivateMessage(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
        message: isChoiceAction ? '' : text,
        choiceId: effectiveChoiceId,
        choiceAction: effectiveChoiceAction,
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
            revealImmediately: shouldRevealPrivateProgressImmediately(
              event.type,
            ),
          );
        } else if (event.type == 'tool_finished') {
          _finishProgressTool(succeeded: event.outcome == 'ok');
        } else if (event.type == 'token') {
          _appendStreamingToken(event.text ?? '', pendingIndex);
        } else if (event.type == 'final') {
          response = event.response;
          break;
        } else if (event.type == 'error') {
          throw AyueV3ApiException(event.reply ?? '阿月悄悄話暫時無法回覆。');
        }
        /*
         * Keep the legacy pending bubble as a compatibility fallback for
         * callers that render before the activity feed's 250ms reveal.  Once
         * progress is visible, the feed below takes over the presentation.
         */
        if (event.type == 'tool_started' &&
            event.text?.trim().isNotEmpty == true &&
            !_streamingTextPacer.hasVisibleText &&
            pendingIndex < _messages.length) {
          setState(() {
            _messages[pendingIndex] = _PrivateChatEntry(
              id: _messages[pendingIndex].id,
              timestamp: _messages[pendingIndex].timestamp,
              presentationIdentity:
                  _messages[pendingIndex].presentationIdentity,
              text: event.text!.trim(),
              isMe: false,
              isPending: true,
            );
          });
        }
      }
      if (response == null) {
        throw const AyueV3ApiException('阿月悄悄話連線中斷，請稍後再試。');
      }
      await _streamingTextPacer.drain();
      if (!mounted) return;
      await _holdToolProgressMinimumVisibility();
      if (!mounted) return;
      _clearProgress();
      if (response.calendarStateChanged) {
        AppSession.instance.calendarRevision.value++;
      }
      if (response.choiceResolution != null) {
        _applyChoiceProjection(response.choiceResolution!);
      }
      _completeVoiceChoice(response, null);
      onResponse?.call(response);
      final metadata = <String, dynamic>{
        if (response.choicePrompt != null)
          'choice_prompt': response.choicePrompt!.toJson(),
        if (response.relationshipMemoryEntry != null)
          'relationship_memory_entry': response.relationshipMemoryEntry!,
      };
      setState(() {
        final shouldReplace =
            pendingIndex < _messages.length &&
            _messages[pendingIndex].isPending;
        if (shouldReplace) {
          _messages[pendingIndex] = _PrivateChatEntry(
            id: _messages[pendingIndex].id,
            timestamp: _messages[pendingIndex].timestamp,
            presentationIdentity: _messages[pendingIndex].presentationIdentity,
            text: response!.reply,
            isMe: false,
            metadata: metadata,
          );
        } else {
          _messages.add(
            _PrivateChatEntry(
              text: response!.reply,
              isMe: false,
              metadata: metadata,
            ),
          );
        }
      });
      AppVoiceScopeRegistry.instance.changed(this);
      _streamingPendingIndex = null;
      _streamingTextPacer.reset();
      _streamingVisibleText = '';
      _scrollToEnd(animated: true);
      onReply?.call(response.reply);
    } catch (e) {
      await _streamingTextPacer.drain();
      final hasPartial = _streamingTextPacer.hasVisibleText;
      if (mounted &&
          pendingIndex < _messages.length &&
          _messages[pendingIndex].isPending) {
        setState(() {
          if (hasPartial) {
            _messages[pendingIndex] = _PrivateChatEntry(
              id: _messages[pendingIndex].id,
              timestamp: _messages[pendingIndex].timestamp,
              presentationIdentity:
                  _messages[pendingIndex].presentationIdentity,
              text: '${_streamingTextPacer.visibleText}\n\n（回覆中斷）',
              isMe: false,
            );
          } else {
            _messages.removeAt(pendingIndex);
          }
        });
      }
      _streamingPendingIndex = null;
      _streamingTextPacer.reset();
      _clearProgress();
      _streamingVisibleText = '';
      if (mounted) _showError(e.toString());
      _completeVoiceChoice(null, e.toString());
      onError?.call(e.toString());
      if (!hasPartial) unawaited(_loadMessages(silent: true));
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
          _processingChoiceId = null;
          _showProgress = false;
          _activityStarted = false;
          _toolProgressStopwatch = null;
        });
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
        _messages[index] = _PrivateChatEntry(
          id: message.id,
          timestamp: message.timestamp,
          presentationIdentity: message.presentationIdentity,
          text: message.text,
          isMe: message.isMe,
          isPending: message.isPending,
          media: message.media,
          metadata: metadata,
        );
      }
    });
    AppVoiceScopeRegistry.instance.changed(this);
  }

  void _appendStreamingToken(String fragment, int pendingIndex) {
    if (pendingIndex != _streamingPendingIndex) return;
    _streamingTextPacer.add(fragment);
  }

  void _updateProgress(String text, {bool revealImmediately = false}) {
    if (!mounted) return;
    if (revealImmediately) {
      _progressTimer?.cancel();
      _progressTimer = null;
      _toolProgressStopwatch ??= Stopwatch()..start();
    }
    setState(() {
      _activityStarted = true;
      _activityFeed = _activityFeed.advance(text);
      if (revealImmediately || (!_showProgress && _progressTimer == null)) {
        _showProgress = true;
      }
    });
    if (_showProgress) _scrollToEnd();
  }

  void _finishProgressTool({required bool succeeded}) {
    if (!mounted) return;
    setState(() {
      _activityFeed = _activityFeed.finishTool(succeeded: succeeded);
    });
    if (_showProgress) _scrollToEnd();
  }

  Future<void> _holdToolProgressMinimumVisibility() async {
    final stopwatch = _toolProgressStopwatch;
    if (stopwatch == null) return;
    final remaining = remainingPrivateToolProgressVisibility(stopwatch.elapsed);
    if (remaining > Duration.zero) {
      await Future<void>.delayed(remaining);
    }
  }

  void _clearProgress() {
    _progressTimer?.cancel();
    _progressTimer = null;
    _toolProgressStopwatch = null;
    if (mounted && _showProgress) {
      setState(() => _showProgress = false);
    }
  }

  void _renderStreamingText(String visibleText) {
    final pendingIndex = _streamingPendingIndex;
    if (!mounted || pendingIndex == null || visibleText.isEmpty) return;
    _progressTimer?.cancel();
    setState(() {
      if (_streamingVisibleText.isEmpty) {
        _activityFeed = _activityFeed.advance('浮上來了，邊整理邊跟你說～');
      }
      _streamingVisibleText = visibleText;
      if (_activityStarted) _showProgress = true;
      if (pendingIndex < _messages.length) {
        _messages[pendingIndex] = _PrivateChatEntry(
          id: _messages[pendingIndex].id,
          timestamp: _messages[pendingIndex].timestamp,
          presentationIdentity: _messages[pendingIndex].presentationIdentity,
          text: visibleText,
          isMe: false,
          isPending: true,
        );
      }
    });
    _scrollToEnd();
  }

  void _scrollToEnd({bool animated = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      if (animated) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.jumpTo(0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final totalHeaderHeight = topPadding + 60.0;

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
                  image: AssetImage('assets/images/whisper.webp'),
                  fallbackIcon: Icons.dark_mode_rounded,
                  clipCircle: false,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onLongPressStart: (_) => _startWhisperTitleHold(),
                        onLongPressEnd: (_) => _cancelWhisperTitleHold(),
                        onLongPressCancel: _cancelWhisperTitleHold,
                        child: Text(
                          '阿月悄悄話',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      Text(
                        '關於 ${widget.otherUserName}，只有你看得到',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                OtterActionMenu(
                  tooltip: '悄悄話通知選項',
                  icon: Icons.more_vert_rounded,
                  iconColor: DreamyColors.textSubColor(context),
                  actions: [
                    OtterActionMenuAction(
                      value: 'relationship_memories',
                      label: '查看關係記憶',
                      icon: Icons.psychology_alt_outlined,
                      onTap: () => Navigator.of(context).push<void>(
                        AppPageRoute<void>(
                          builder: (_) => AyueMemoryPage(
                            userId: widget.currentUserId,
                            otherUserId: widget.otherUserId,
                            otherUserName: widget.otherUserName,
                          ),
                        ),
                      ),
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
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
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
        child: Column(
          children: [
            SizedBox(height: totalHeaderHeight),
            Expanded(
              child: _isLoading
                  ? const Center(child: TypingIndicator(label: '阿月看一下...'))
                  : ListView.builder(
                      controller: _scrollController,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
                      findChildIndexCallback: (key) {
                        final index = _messages.indexWhere(
                          (entry) => entry.presentationKey == key,
                        );
                        return index < 0 ? null : _messages.length - 1 - index;
                      },
                      itemCount: _messages.length,
                      itemBuilder: (context, index) {
                        final messageIndex = _messages.length - 1 - index;
                        final message = _messages[messageIndex];
                        final bool? nextIsMe =
                            (messageIndex + 1 < _messages.length)
                            ? _messages[messageIndex + 1].isMe
                            : null;
                        final bool? isNextSameSender = nextIsMe != null
                            ? (nextIsMe == message.isMe)
                            : null;
                        if (_showProgress && message.isPending) {
                          return _PrivateThinkingBubble(
                            key: message.presentationKey,
                            feed: _activityFeed,
                            streamingText: _streamingVisibleText,
                          );
                        }
                        return _buildBubble(
                          message,
                          isNextSameSender: isNextSameSender,
                        );
                      },
                    ),
            ),
            _buildQuickActions(),
            _buildInputArea(),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActions() {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemBuilder: (context, index) {
          final action = _quickActions[index];
          return OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 0),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              alignment: Alignment.center,
              side: BorderSide(
                color: DreamyColors.textPrimaryColor(
                  context,
                ).withValues(alpha: 0.18),
                width: 1,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              backgroundColor: DreamyColors.surface2(
                context,
              ).withValues(alpha: 0.35),
              foregroundColor: DreamyColors.textPrimaryColor(context),
            ),
            onPressed: _isSending
                ? null
                : () => _sendMessage(overrideText: action),
            child: Text(
              action,
              style: TextStyle(
                fontSize: AppFontSize.medium,
                height: 1.25,
                color: DreamyColors.textPrimaryColor(context),
              ),
            ),
          );
        },
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemCount: _quickActions.length,
      ),
    );
  }

  Widget _buildBubble(_PrivateChatEntry entry, {bool? isNextSameSender}) {
    final text = entry.text;
    final isMe = entry.isMe;
    final relationshipMemoryEntry = isMe
        ? null
        : normalizePrivateRelationshipMemoryEntry(
            entry.metadata['relationship_memory_entry'],
          );
    final showWaitingIndicator = shouldShowPrivateWaitingIndicator(
      isPending: entry.isPending,
      text: text,
    );
    final isDrift = DreamyColors.isEtherealDrift(context);
    final double bottomMargin = isNextSameSender == true
        ? (isDrift ? 4.0 : 6.0)
        : (isNextSameSender == false
              ? (isDrift ? 14.0 : 22.0)
              : (isDrift ? 6.0 : 10.0));
    return Padding(
      key: entry.presentationKey,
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
                image: const AssetImage('assets/images/whisper.webp'),
                fallbackIcon: Icons.dark_mode_rounded,
                clipCircle: false,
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
                  color: DreamyColors.textPrimaryColor(context).withValues(
                    alpha: DreamyColors.isLight(context) ? 0.08 : 0.15,
                  ),
                  width: 0.5,
                ),
              ),
              child: showWaitingIndicator
                  ? const TypingIndicator(label: '阿月看一下...')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (relationshipMemoryEntry?['placement'] ==
                            'before_reply') ...[
                          _buildRelationshipMemoryEntry(
                            relationshipMemoryEntry!,
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (entry.media != null)
                          ChatGifContent(
                            media: entry.media!,
                            caption: text,
                            textColor: isMe
                                ? DreamyColors.userBubbleText(context)
                                : DreamyColors.aiBubbleText(context),
                          )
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
                        if (relationshipMemoryEntry?['placement'] ==
                            'after_reply') ...[
                          const SizedBox(height: 10),
                          _buildRelationshipMemoryEntry(
                            relationshipMemoryEntry!,
                          ),
                        ],
                        if (!isMe)
                          ChatChoiceControls(
                            rawChoice: entry.metadata['choice_prompt'],
                            processing:
                                AyueChatChoice.tryParse(
                                  entry.metadata['choice_prompt'],
                                )?.id ==
                                _processingChoiceId,
                            onSelected: _sendChoice,
                          ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRelationshipMemoryEntry(Map<String, String> entry) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.primary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push<void>(
          AppPageRoute<void>(
            builder: (_) => AyueMemoryPage(
              userId: widget.currentUserId,
              otherUserId: widget.otherUserId,
              otherUserName: widget.otherUserName,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.psychology_alt_outlined,
                    size: 20,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      entry['title']!,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: DreamyColors.textPrimaryColor(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                entry['summary']!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: DreamyColors.textSubColor(context),
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry['label']!,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 17,
                    color: colors.primary,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInputArea() {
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
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: AppVoiceInteractionAnchor(
                    anchorIds: const <String>[
                      'voice.ayue.private.composer',
                      'voice.intent.ayue.private_query',
                    ],
                    textController: _messageController,
                    child: ChatComposerInput(
                      controller: _messageController,
                      enabled:
                          _canCompose &&
                          (!_isSending || _processingChoiceId != null),
                      allowReadOnlyCompose: _whisperScriptState.hasScript,
                      onSubmitted: (_) => _sendMessage(),
                      hint: '問阿月關於這個人...',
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
                  onPressed: !_canCompose || _isSending
                      ? null
                      : () => _sendMessage(),
                  height: isDrift ? 38 : 48,
                  radius: isDrift ? 18 : 24,
                  padding: EdgeInsets.symmetric(horizontal: isDrift ? 10 : 14),
                  child: Icon(
                    Icons.send_rounded,
                    size: isDrift ? 18 : 24,
                    color: DreamyColors.brandForeground(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _completeVoiceChoice(null, '悄悄話已關閉。');
    AppVoiceScopeRegistry.instance.unregister(this);
    unawaited(
      PushNotificationService.instance.clearActiveChat(
        surface: NotificationSurface.mediatorPrivate,
        conversationId: _conversationId,
      ),
    );
    _pollingTimer?.cancel();
    _progressTimer?.cancel();
    _whisperTitleHoldTimer?.cancel();
    unawaited(_voiceUpdateSubscription?.cancel());
    _streamingTextPacer.dispose();
    _matchmakingService.dispose();
    _ayueV3Service.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}

class _PrivateThinkingBubble extends StatefulWidget {
  final AgentActivityFeed feed;
  final String streamingText;

  const _PrivateThinkingBubble({
    super.key,
    required this.feed,
    required this.streamingText,
  });

  @override
  State<_PrivateThinkingBubble> createState() => _PrivateThinkingBubbleState();
}

class _PrivateThinkingBubbleState extends State<_PrivateThinkingBubble> {
  @override
  Widget build(BuildContext context) {
    final isDrift = DreamyColors.isEtherealDrift(context);
    final ink = DreamyColors.aiBubbleText(context);
    final currentEntry = widget.feed.entries.last;
    return Padding(
      key: const ValueKey<String>('private_ayue_activity_log'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          GlowAvatar(
            size: isDrift ? 32 : 40,
            image: const AssetImage('assets/images/whisper.webp'),
            fallbackIcon: Icons.auto_awesome,
            clipCircle: false,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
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

class _PrivateChatEntry {
  final String id;
  final Object presentationIdentity;
  final double timestamp;
  final String text;
  final bool isMe;
  final bool isPending;
  final ChatMedia? media;
  final Map<String, dynamic> metadata;

  _PrivateChatEntry({
    this.id = '',
    Object? presentationIdentity,
    this.timestamp = 0,
    required this.text,
    required this.isMe,
    this.isPending = false,
    this.media,
    this.metadata = const {},
  }) : presentationIdentity =
           presentationIdentity ?? (id.isEmpty ? Object() : id);

  Key get presentationKey => ValueKey<Object>(presentationIdentity);

  String get choiceState {
    final choice = AyueChatChoice.tryParse(metadata['choice_prompt']);
    if (choice == null) return '';
    return '${choice.id}:${choice.isExpired ? 'expired' : choice.state}:${choice.selected ?? ''}';
  }
}
