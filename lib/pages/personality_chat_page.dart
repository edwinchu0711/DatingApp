import 'package:dating_app/theme/app_typography.dart';
import '../services/cache/app_cache.dart';
import '../widgets/chat_composer_input.dart';
import '../services/app_session.dart';
import '../services/cache/room_cache_mixin.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/auth_service.dart';
import '../services/matchmaking_api_service.dart';
import '../services/onboarding_access_controller.dart';
import '../services/push_notification_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import 'main_page.dart';

class PersonalityChatPage extends StatefulWidget {
  final bool forceOnboarding;
  final String? initialInterest;
  final AuthService? authService;
  final MatchmakingApiService? apiService;

  const PersonalityChatPage({
    super.key,
    this.forceOnboarding = false,
    this.initialInterest,
    this.authService,
    this.apiService,
  });

  @override
  State<PersonalityChatPage> createState() => _PersonalityChatPageState();
}

class _PersonalityChatPageState extends State<PersonalityChatPage>
    with RoomCacheMixin<PersonalityChatPage> {
  late final AuthService _authService;
  late final MatchmakingApiService _apiService;
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_PersonalityMessage> _messages = [];

  String? _userId;
  bool _isLoading = true;
  bool _isSending = false;
  bool _isWaitingForReply = false;
  bool _isComplete = false;
  bool _hasShownBigFiveCompletion = false;
  String? _interest;
  String _chatState = 'big_five';
  List<String> _answerTemplates = const [];
  String? _retryText;
  String? _retryMessageId;
  String? _requestError;
  bool _isPaused = false;
  bool _isPausing = false;

  Future<void> _pauseOnboarding() async {
    if (_isSending || _isLoading || _isPausing) return;
    setState(() => _isPausing = true);
    try {
      final userId = _userId;
      if (userId != null) {
        await _saveLocalMessages(userId, _chatState, _messages);
      }
      if (mounted) setState(() => _isPaused = true);
    } catch (_) {
      if (mounted) _showError('這次還無法保存對話，請留在本頁稍後再試。');
    } finally {
      if (mounted) setState(() => _isPausing = false);
    }
  }

  Widget _buildPausedOnboarding() {
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('初次對話已暫停'),
          automaticallyImplyLeading: false,
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.pause_circle_outline, size: 56),
                  const SizedBox(height: 20),
                  const Text('不用一次聊完，準備好再繼續。', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  const Text(
                    '已完成的對話已保留在此裝置，下次開啟可以接續。完成初次對話後，就能開始探索。',
                    textAlign: TextAlign.center,
                  ),
                  if (_controller.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      '尚未送出的文字仍留在本畫面；關閉 App 前請先送出，以免遺失。',
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    key: const Key('resume_onboarding'),
                    onPressed: () => setState(() => _isPaused = false),
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('繼續初次對話'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _authService = widget.authService ?? AuthService();
    _apiService = widget.apiService ?? MatchmakingApiService();
    _initialize();
  }

  @override
  Map<String, dynamic>? exportRoomSnapshot() => _isLoading || _isSending
      ? null
      : {
          'chat_state': _chatState,
          'complete': _isComplete,
          'interest': _interest,
          'messages': _messages
              .map((m) => <String, dynamic>{'text': m.text, 'isMe': m.isMe})
              .toList(),
        };
  @override
  void applyRoomSnapshot(Map<String, dynamic> snapshot) {
    _chatState = snapshot['chat_state']?.toString() ?? 'big_five';
    _isComplete = snapshot['complete'] == true;
    _interest = snapshot['interest']?.toString();
    _messages
      ..clear()
      ..addAll(
        (snapshot['messages'] as List? ?? []).whereType<Map>().map(
          (m) => _PersonalityMessage(
            text: m['text']?.toString() ?? '',
            isMe: m['isMe'] == true,
          ),
        ),
      );
    _discardUnusedLegacyOpening();
    _isLoading = false;
  }

  void _discardUnusedLegacyOpening() {
    const legacy = '我們不用像填問卷。先跟我說說：你通常會被什麼樣的人、什麼樣的相處節奏吸引？';
    if (_chatState != 'big_five' || _messages.isEmpty || _messages.first.isMe) {
      return;
    }
    final opening = _messages.first.text.trim();
    // Hide only the old, unanswered UI placeholder. Keep a genuine answered
    // conversation intact, and never change or remove the user's messages.
    if ((opening == legacy || opening == legacy.replaceAll('問卷', '聊天')) &&
        (_messages.length == 1 || !_messages[1].isMe)) {
      _messages.removeAt(0);
    }
  }

  @override
  Future<void> refreshCachedRoom() => _initialize();

  Future<void> _initialize() async {
    final user = await _authService.getCurrentUser();
    if (!mounted) return;
    if (user == null) {
      setState(() => _isLoading = false);
      _showError('需要先登入，阿月才能幫你建立個性分析。');
      return;
    }
    _userId = user.$id;
    final restored = await bindRoomCache(
      user.$id,
      'personality:${widget.forceOnboarding ? 'onboarding' : 'default'}',
    );
    if (mounted && restored) _scrollToEnd();
    if (!restored && _messages.isEmpty) {
      final legacy = await _loadLocalMessages(user.$id, _chatState);
      if (mounted && legacy.isNotEmpty) {
        setState(() {
          _messages.addAll(legacy);
          _discardUnusedLegacyOpening();
          _isLoading = false;
        });
      }
    }
    if (!mounted) return;
    if (AppSession.instance.readOnly) {
      setState(() => _isLoading = false);
      return;
    }
    try {
      final interest = await _resolveInterest(user.$id);
      final analysis = await _apiService.getMatchingAnalysis(user.$id);
      final chatState = !widget.forceOnboarding && analysis.isBigFiveComplete
          ? 'deep_profile'
          : 'big_five';
      final messages = await _loadMessagesIfAvailable(user.$id, chatState);
      if (!mounted) return;
      setState(() {
        markRoomSynced();
        _chatState = chatState;
        _isComplete = analysis.isBigFiveComplete;
        _interest = interest;
        _messages.clear();
        _messages.addAll(
          messages.map(
            (message) => _PersonalityMessage(
              text: _softenAiCopy(message.content),
              isMe: message.senderId == user.$id,
            ),
          ),
        );
        _discardUnusedLegacyOpening();
        _isLoading = false;
      });
      _scrollToEnd();
      await _startFromInterestIfNeeded(user.$id);
      await _startDeepProfileIfNeeded(user.$id);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showError(e.toString());
    }
  }

  Future<List<ApiChatMessage>> _loadMessagesIfAvailable(
    String userId,
    String chatState,
  ) async {
    try {
      final messages = await _apiService.getPersonalityMessages(
        userId,
        state: chatState,
      );
      if (messages.isNotEmpty) {
        await _saveLocalMessages(
          userId,
          chatState,
          messages
              .map(
                (message) => _PersonalityMessage(
                  text: _softenAiCopy(message.content),
                  isMe: message.senderId == userId,
                ),
              )
              .toList(),
        );
        return messages;
      }
    } catch (e) {
      debugPrint('Personality chat history unavailable: $e');
    }
    // The onboarding adapter may return an empty server history. That is not
    // a request to discard the already generated, locally saved first question.
    final localMessages = await _loadLocalMessages(userId, chatState);
    return localMessages
        .map(
          (message) => ApiChatMessage(
            senderId: message.isMe ? userId : '${chatState}_assistant',
            content: message.text,
          ),
        )
        .toList();
  }

  Future<void> _saveLocalMessages(
    String userId,
    String chatState,
    List<_PersonalityMessage> messages,
  ) async {
    await MessageCache().save(
      userId,
      'personality-state:$chatState',
      messages
          .map((m) => <String, dynamic>{'text': m.text, 'isMe': m.isMe})
          .toList(),
      ticket: roomCacheTicket,
    );
  }

  Future<List<_PersonalityMessage>> _loadLocalMessages(
    String userId,
    String chatState,
  ) async {
    final stored = await MessageCache().load(
      userId,
      'personality-state:$chatState',
    );
    if (stored != null) {
      return (stored['messages'] as List? ?? [])
          .whereType<Map>()
          .map(
            (m) => _PersonalityMessage(
              text: m['text']?.toString() ?? '',
              isMe: m['isMe'] == true,
            ),
          )
          .toList();
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_localHistoryKey(userId, chatState));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(
            (item) => _PersonalityMessage(
              text: item['text']?.toString() ?? '',
              isMe: item['isMe'] == true,
            ),
          )
          .where((message) => message.text.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  String _localHistoryKey(String userId, String chatState) {
    return 'personality_chat_history_${userId}_$chatState';
  }

  Future<String?> _resolveInterest(String userId) async {
    final interest = widget.initialInterest?.trim();
    if (interest != null && interest.isNotEmpty) return interest;

    try {
      final profile = await _authService.getUserProfile(userId);
      final profileInterest = profile.data['interest']?.toString().trim();
      return profileInterest?.isNotEmpty == true ? profileInterest : null;
    } catch (e) {
      debugPrint('Unable to load profile interest: $e');
      return null;
    }
  }

  Future<void> _startFromInterestIfNeeded(String userId) async {
    if (_chatState != 'big_five') return;
    final interest = _interest?.trim();
    if (_messages.isNotEmpty || _isSending) return;

    await _sendPersonalityMessage(
      overrideText: '',
      initialInterest: interest,
      showUserMessage: false,
      initialize: true,
    );
  }

  Future<void> _startDeepProfileIfNeeded(
    String userId, {
    bool force = false,
  }) async {
    if (_chatState != 'deep_profile') return;
    final hasMessages = _messages.isNotEmpty;
    if ((!force && hasMessages) || _isSending) return;

    await _sendPersonalityMessage(
      overrideText: '',
      showUserMessage: false,
      initialize: true,
      initialInterest: _interest,
    );
  }

  Future<void> _sendCurrentMessage() async {
    await _sendPersonalityMessage();
  }

  Future<void> _sendPersonalityMessage({
    String? overrideText,
    String? initialInterest,
    bool showUserMessage = true,
    bool initialize = false,
  }) async {
    final userId = _userId;
    if (!roomActionsEnabled) return;
    final text = overrideText ?? _controller.text.trim();
    if (userId == null || (!initialize && text.isEmpty) || _isSending) return;
    final messageId =
        !initialize && text == _retryText && _retryMessageId != null
        ? _retryMessageId!
        : 'assessment:${DateTime.now().microsecondsSinceEpoch}:${identityHashCode(this)}';
    final userMessage = showUserMessage
        ? _PersonalityMessage(text: text, isMe: true)
        : null;
    if (overrideText == null) _controller.clear();
    setState(() {
      if (userMessage != null) _messages.add(userMessage);
      _requestError = null;
      _isSending = true;
      _isWaitingForReply = true;
    });
    _scrollToEnd();
    try {
      final response = await _apiService.sendPersonalityMessage(
        userId: userId,
        message: text,
        initialInterest: initialInterest,
        state: _chatState,
        initialize: initialize,
        clientMessageId: initialize ? null : messageId,
      );
      if (!mounted) return;
      if (response.hasProviderError || response.reply.trim().isEmpty) {
        throw MatchmakingApiException(
          response.hasProviderError ? response.reply : '阿月暫時未能產生回覆，請稍後重試。',
        );
      }
      _retryText = null;
      _retryMessageId = null;
      setState(() => _isWaitingForReply = false);
      await _appendAiReplyTyping(_softenAiCopy(response.reply));
      if (!mounted) return;
      setState(() {
        _isComplete = response.isComplete;
        _answerTemplates = response.isComplete
            ? const []
            : response.answerTemplates;
      });
      await _saveLocalMessages(userId, _chatState, _messages);
      if (!mounted) return;
      final completedBigFive = response.isComplete && _chatState == 'big_five';
      if (completedBigFive) {
        if (widget.forceOnboarding) {
          await _showBigFiveCompleteDialog();
        } else {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('謝謝你，讓我們又更了解你一點。')));
        }
      }
      _scrollToEnd();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (userMessage != null) _messages.remove(userMessage);
        if (!initialize) {
          _retryText = text;
          _retryMessageId = messageId;
          _controller.text = text;
        }
        _requestError = e is MatchmakingApiException
            ? e.message
            : '暫時無法取得阿月的回覆，請稍後重試。';
        _isWaitingForReply = false;
      });
      // A service error is UI state, never an assistant chat bubble or a
      // locally cached conversation turn. Reuse the ID after a lost response.
      await _saveLocalMessages(userId, _chatState, _messages);
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
          _isWaitingForReply = false;
        });
      }
    }
  }

  Future<void> _showBigFiveCompleteDialog() async {
    if (_hasShownBigFiveCompletion || !mounted) return;
    _hasShownBigFiveCompletion = true;

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text(
            '你的第一版個性分析完成了',
            style: TextStyle(
              fontSize: AppFontSize.medium,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: const Text(
            '阿月已經抓到你的基本偏好。你可以繼續聊深一點，或先回到配對頁看看。',
            style: TextStyle(fontSize: AppFontSize.medium, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'deep_profile'),
              child: const Text('繼續讓 阿月更懂我'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, 'main'),
              child: const Text('回到配對頁'),
            ),
          ],
        );
      },
    );

    if (!mounted) return;
    final userId = _userId;
    if (userId == null || action == null) return;
    final navigator = Navigator.of(context);
    if (action == 'main') {
      navigator.pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const MainPage()),
        (route) => false,
      );
      OnboardingAccessController.instance.completeFor(userId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(
          PushNotificationService.instance
              .replayPendingOnboardingNotification(),
        );
      });
      return;
    }

    final interest = _interest;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const MainPage()),
      (route) => false,
    );
    OnboardingAccessController.instance.completeFor(userId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => PersonalityChatPage(initialInterest: interest),
        ),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(
          PushNotificationService.instance
              .replayPendingOnboardingNotification(),
        );
      });
    });
  }

  Future<void> _appendAiReplyTyping(String text) async {
    setState(
      () => _messages.add(const _PersonalityMessage(text: '', isMe: false)),
    );
    final index = _messages.length - 1;
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      if (!mounted) return;
      buffer.write(String.fromCharCode(rune));
      setState(() {
        _messages[index] = _PersonalityMessage(
          text: buffer.toString(),
          isMe: false,
        );
      });
      _scrollToEnd();
      await Future<void>.delayed(const Duration(milliseconds: 18));
    }
  }

  String _softenAiCopy(String text) {
    if (text.contains('感覺你是一位很懂得品味生活細節的人')) {
      return '我感覺你不是那種隨便被打動的人。那種讓你突然覺得「欸，生活其實還蠻值得」的瞬間，通常會是什麼？';
    }
    return text.replaceAll('問卷', '聊天').replaceAll('推薦理由', '阿月覺得你們很適合聊聊').trim();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.forceOnboarding && _isPaused) return _buildPausedOnboarding();
    final title = _chatState == 'deep_profile' ? '深夜 阿月對話' : '讓阿月更懂你';
    final topPadding = MediaQuery.of(context).padding.top;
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
                if (!widget.forceOnboarding || _isComplete)
                  IconButton(
                    icon: Icon(
                      Icons.arrow_back,
                      color: DreamyColors.textPrimaryColor(context),
                    ),
                    onPressed: () => Navigator.pop(context),
                  )
                else
                  const SizedBox(width: 48),
                const GlowAvatar(
                  size: 42,
                  fallbackIcon: Icons.psychology_alt,
                  glowColor: DreamyColors.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '像懂你的朋友，不像問卷',
                        style: TextStyle(
                          color: DreamyColors.textSubColor(context),
                          fontSize: AppFontSize.small,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return PopScope(
      canPop: !widget.forceOnboarding || _isComplete,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (widget.forceOnboarding && !_isComplete) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('請先完成自我介紹，讓阿月更懂你'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      },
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
              if (widget.forceOnboarding)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: GlassCard(
                    radius: 20,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Column(
                      children: [
                        Text(
                          '基本資料已完成 → 阿月初次對話 → 開始探索',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _isSending
                              ? '正在整理這次對話，請稍候。'
                              : '已完成的對話會保留在此裝置，可以稍後接續。',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (!_isComplete)
                          TextButton(
                            key: const Key('pause_onboarding'),
                            onPressed: _isSending || _isLoading || _isPausing
                                ? null
                                : _pauseOnboarding,
                            child: const Text('稍後繼續'),
                          ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: _isLoading
                    ? const Center(child: TypingIndicator(label: '阿月正在讀取你的資料'))
                    : _messages.isEmpty && !_isSending && roomActionsEnabled
                    ? Center(
                        child: TextButton.icon(
                          onPressed: () {
                            setState(() => _isLoading = true);
                            _initialize();
                          },
                          icon: const Icon(Icons.refresh),
                          label: const Text('重新取得第一個問題'),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                        itemCount:
                            _messages.length + (_isWaitingForReply ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == _messages.length) {
                            return const _ThinkingBubble();
                          }
                          final message = _messages[index];
                          final bool? nextIsMe = (index + 1 < _messages.length)
                              ? _messages[index + 1].isMe
                              : (_isWaitingForReply ? false : null);
                          final bool? isNextSameSender = nextIsMe != null
                              ? (nextIsMe == message.isMe)
                              : null;
                          return _AnimatedBubble(
                            text: message.text,
                            isMe: message.isMe,
                            isNextSameSender: isNextSameSender,
                          );
                        },
                      ),
              ),
              _buildInputArea(),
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
          key: const Key('personality_input_area'),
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_requestError != null) ...[
                  Text(
                    _requestError!,
                    key: const Key('assessment_request_error'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (_retryText != null)
                    TextButton.icon(
                      key: const Key('assessment_retry'),
                      onPressed: _isSending || !roomActionsEnabled
                          ? null
                          : _sendCurrentMessage,
                      icon: const Icon(Icons.refresh),
                      label: const Text('重試這個回答'),
                    ),
                ],
                if (_chatState == 'big_five' &&
                    !_isComplete &&
                    _answerTemplates.isNotEmpty) ...[
                  Text(
                    '常見回答',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: DreamyColors.textSubColor(context),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _answerTemplates
                          .map(
                            (template) => Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: OutlinedButton(
                                onPressed: _isSending
                                    ? null
                                    : () => _sendPersonalityMessage(
                                        overrideText: template,
                                      ),
                                child: Text(template),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: ChatComposerInput(
                        key: const Key('personality_composer_input'),
                        controller: _controller,
                        enabled:
                            roomActionsEnabled &&
                            !_isLoading &&
                            !_isSending &&
                            _messages.isNotEmpty,
                        onSubmitted: (_) => _sendCurrentMessage(),
                        hint: '慢慢說，我在聽...',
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
                    const SizedBox(width: 8),
                    GlowButton(
                      key: const Key('personality_send_button'),
                      onPressed:
                          !roomActionsEnabled ||
                              _isLoading ||
                              _isSending ||
                              _messages.isEmpty
                          ? null
                          : _sendCurrentMessage,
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

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      _scrollController.jumpTo(target);
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    _apiService.dispose();
    super.dispose();
  }
}

class _AnimatedBubble extends StatelessWidget {
  final String text;
  final bool isMe;
  final bool? isNextSameSender;

  const _AnimatedBubble({
    required this.text,
    required this.isMe,
    this.isNextSameSender,
  });

  @override
  Widget build(BuildContext context) {
    final isDrift = DreamyColors.isEtherealDrift(context);
    final double bottomMargin = isNextSameSender == true
        ? (isDrift ? 4.0 : 6.0)
        : (isNextSameSender == false
              ? (isDrift ? 14.0 : 22.0)
              : (isDrift ? 6.0 : 10.0));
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
                child: MarkdownMessageText(
                  text: text,
                  assistant: !isMe,
                  color: isMe
                      ? DreamyColors.userBubbleText(context)
                      : DreamyColors.aiBubbleText(context),
                  fontSize: AppFontSize.medium,
                  height: isDrift ? 1.4 : 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThinkingBubble extends StatelessWidget {
  const _ThinkingBubble();

  @override
  Widget build(BuildContext context) {
    final isDrift = DreamyColors.isEtherealDrift(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          GlowAvatar(
            size: isDrift ? 32 : 36,
            fallbackIcon: Icons.auto_awesome,
            glowColor: DreamyColors.accent,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: GlassCard(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              radius: 18,
              child: TypingIndicator(label: '阿月正在想怎麼更貼近你'),
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonalityMessage {
  final String text;
  final bool isMe;

  const _PersonalityMessage({required this.text, required this.isMe});
}
