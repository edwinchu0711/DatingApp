import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/matchmaking_api_service.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/decline_reason_dialog.dart';
import 'chat_room_page.dart';
import 'match_results_page.dart';

class MatchChatPage extends StatefulWidget {
  const MatchChatPage({super.key});

  @override
  State<MatchChatPage> createState() => _MatchChatPageState();
}

class _MatchChatPageState extends State<MatchChatPage> {
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_ChatEntry> _messages = [];
  Timer? _proactiveTimer;

  String? _userId;
  bool _isInitializing = true;
  bool _isSending = false;
  bool _isOpeningAcceptedChat = false;
  final Set<String> _pendingCardActions = {};
  final Set<String> _finishedCardActions = {};
  int _sessionUserMessageCount = 0;
  bool _hasOpenedMatchResults = false;

  @override
  void initState() {
    super.initState();
    _initializeUser();
  }

  Future<void> _initializeUser() async {
    final user = await _authService.getCurrentUser();
    if (!mounted) return;
    if (user == null) {
      setState(() => _isInitializing = false);
      _showError('需要先登入，AI 才能陪你校準配對。');
      return;
    }

    setState(() => _userId = user.$id);
    try {
      final messages = await _matchmakingService.getAssistantMessages(user.$id);
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(
            messages.map(
              (message) => _ChatEntry(
                text: _softenAiCopy(message.content),
                isMe: message.senderId == user.$id,
                isMediatorCard: message.messageType == 'mediator_card',
                metadata: message.metadata,
              ),
            ),
          );
        if (_messages.isEmpty) {
          _messages.add(
            const _ChatEntry(
              text: '今晚想聊聊哪種心動？不用整理好再說，丟一點最近的感覺給我就好。',
              isMe: false,
            ),
          );
        }
        _isInitializing = false;
      });
      _scrollToEnd();
      _startProactivePolling();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isInitializing = false);
      _showError(e.toString());
    }
  }

  Future<void> _sendMessage() async {
    final userId = _userId;
    final text = _messageController.text.trim();
    if (userId == null || text.isEmpty || _isSending) return;

    _messageController.clear();
    setState(() {
      _messages.add(_ChatEntry(text: text, isMe: true));
      _isSending = true;
      _sessionUserMessageCount += 1;
    });
    _scrollToEnd();

    try {
      final response = await _matchmakingService.sendAssistantMessage(
        userId: userId,
        message: text,
      );
      if (!mounted) return;
      if (response.reply.trim().isNotEmpty) {
        await _appendAiReplyTyping(_softenAiCopy(response.reply));
      }
      final mediatorCard = response.mediatorCard;
      if (mediatorCard != null) {
        setState(() {
          _messages.add(
            _ChatEntry(
              text: mediatorCard.text,
              isMe: false,
              isMediatorCard: true,
              metadata: mediatorCard.metadata,
            ),
          );
        });
      }
      _scrollToEnd();
      await _openResultsAfterThirdMessageIfNeeded();
    } catch (e) {
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _startProactivePolling() {
    _proactiveTimer?.cancel();
    _checkProactiveMessage();
    _proactiveTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _checkProactiveMessage(),
    );
  }

  Future<void> _checkProactiveMessage() async {
    final userId = _userId;
    if (userId == null || _isSending) return;
    try {
      final response = await _matchmakingService.proactiveCheck(userId);
      if (!mounted || !response.hasNew || response.message.isEmpty) return;
      if (response.type == 'match_connected' && response.otherId.isNotEmpty) {
        await _openAcceptedChatFromEvent(response.otherId);
        return;
      }
      if (response.surface == 'relationship_private') {
        return;
      }
      if (_isMatchProposalResponse(response)) {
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
        _scrollToEnd();
        return;
      }
      await _appendAiReplyTyping(_softenAiCopy(response.message));
    } catch (_) {
      // Proactive checks should not interrupt the chat UI.
    }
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

  Future<void> _respondToMediatorCard(
    Map<String, dynamic> metadata,
    bool accepted,
  ) async {
    final userId = _userId;
    final matchId = metadata['match_id']?.toString() ?? '';
    if (userId == null || matchId.isEmpty) return;
    if (_pendingCardActions.contains(matchId) ||
        _finishedCardActions.contains(matchId)) {
      return;
    }

    var explicitReasons = const <String>[];
    if (!accepted) {
      final reasons = await showDeclineReasonDialog(
        context,
        reasons: _declineReasonsFromMetadata(metadata),
      );
      if (reasons == null || !mounted) return;
      explicitReasons = reasons;
    }

    setState(() => _pendingCardActions.add(matchId));
    try {
      if (accepted) {
        final response = await _matchmakingService.acceptMatch(
          userId: userId,
          matchId: matchId,
        );
        if (!mounted) return;
        setState(() {
          _finishedCardActions.add(matchId);
          _messages.add(
            _ChatEntry(
              text: response.isAccepted
                  ? '你已接受邀請，聊天室已經開好了。'
                  : '你已接受提案，阿月會把邀請送給對方。',
              isMe: false,
            ),
          );
        });
        _scrollToEnd();
        if (response.isAccepted && response.otherId.isNotEmpty) {
          await _openAcceptedChatFromEvent(response.otherId);
        }
      } else {
        await _matchmakingService.declineMatch(
          userId: userId,
          matchId: matchId,
          explicitReasons: explicitReasons,
        );
        if (!mounted) return;
        setState(() {
          _finishedCardActions.add(matchId);
          _messages.add(const _ChatEntry(text: '已婉拒這張牽線提案。', isMe: false));
        });
        _scrollToEnd();
      }
    } catch (e) {
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _pendingCardActions.remove(matchId));
    }
  }

  List<String> _declineReasonsFromMetadata(Map<String, dynamic> metadata) {
    final matches = metadata['matches'];
    if (matches is! List || matches.isEmpty || matches.first is! Map) {
      return const [];
    }
    final proposal = Map<String, dynamic>.from(matches.first as Map);
    final tags = proposal['distinctive_tags'];
    if (tags is List && tags.isNotEmpty) {
      return tags.map((tag) => tag.toString()).toList();
    }
    final context =
        proposal['current_context']?.toString() ??
        proposal['contrast_label']?.toString() ??
        '';
    return context.trim().isEmpty ? const [] : [context];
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
      if (profileName != null && profileName.isNotEmpty)
        otherName = profileName;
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
    _isOpeningAcceptedChat = false;
  }

  Route<T> _dreamRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final offset = Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: child),
        );
      },
    );
  }

  Future<void> _appendAiReplyTyping(String text) async {
    setState(() => _messages.add(const _ChatEntry(text: '', isMe: false)));
    final index = _messages.length - 1;
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      if (!mounted) return;
      buffer.write(String.fromCharCode(rune));
      setState(() {
        _messages[index] = _ChatEntry(text: buffer.toString(), isMe: false);
      });
      _scrollToEnd();
      await Future<void>.delayed(const Duration(milliseconds: 18));
    }
  }

  Future<void> _openResultsAfterThirdMessageIfNeeded() async {
    if (_sessionUserMessageCount < 3 || _hasOpenedMatchResults || !mounted) {
      return;
    }
    _hasOpenedMatchResults = true;
    final started = MatchResultsPage.requestSharedMatch();
    if (!mounted) return;
    if (!started) {
      _showError('配對服務尚未準備好，請回到配對頁再試一次。');
      return;
    }
    await _showAutoMatchStartedDialog();
    if (!mounted) return;
    Navigator.pop(context);
  }

  Future<void> _showAutoMatchStartedDialog() {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('已開始配對'),
        content: const Text('AI 正在替你整理推薦。你可以先切換到其他畫面，完成後會直接顯示結果。'),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  String _softenAiCopy(String text) {
    return text
        .replaceAll('推薦理由', 'AI 覺得你們很適合聊聊')
        .replaceAll('重新配對', '重新調整推薦')
        .replaceAll('問卷', '聊天')
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final totalHeaderHeight = topPadding + 60.0;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(totalHeaderHeight),
        child: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              decoration: BoxDecoration(
                color: DreamyColors.isPixelSnes(context)
                    ? DreamyColors.surface(context)
                    : DreamyColors.isLight(context)
                    ? Colors.white.withValues(alpha: 0.85)
                    : DreamyColors.surface2(context).withValues(alpha: 0.75),
                border: Border(
                  bottom: BorderSide(
                    color: DreamyColors.textPrimaryColor(context).withValues(
                      alpha: DreamyColors.isLight(context) ? 0.08 : 0.15,
                    ),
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '找阿月配對',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                '深夜 AI 顧問',
                                style: TextStyle(
                                  color: DreamyColors.textSubColor(context),
                                  fontSize: 12,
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
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          SizedBox(height: totalHeaderHeight + 8),
          Expanded(
            child: _isInitializing
                ? const Center(child: TypingIndicator(label: 'AI 正在抵達聊天室'))
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                    itemCount: _messages.length + (_isSending ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _messages.length) {
                        return const _ThinkingBubble();
                      }
                      final message = _messages[index];
                      final bool? nextIsMe = (index + 1 < _messages.length)
                          ? _messages[index + 1].isMe
                          : (_isSending ? false : null);
                      final bool? isNextSameSender = nextIsMe != null
                          ? (nextIsMe == message.isMe)
                          : null;
                      return _ChatBubble(
                        text: message.text,
                        isMe: message.isMe,
                        isMediatorCard: message.isMediatorCard,
                        metadata: message.metadata,
                        isActionPending: _pendingCardActions.contains(
                          message.metadata['match_id']?.toString() ?? '',
                        ),
                        isActionFinished: _finishedCardActions.contains(
                          message.metadata['match_id']?.toString() ?? '',
                        ),
                        onCardAction: _respondToMediatorCard,
                        isNextSameSender: isNextSameSender,
                      );
                    },
                  ),
          ),
          _buildInputArea(),
        ],
      ),
    );
  }

  Widget _buildInputArea() {
    final disabled = _isInitializing || _userId == null;
    final isPixel = DreamyColors.isPixelSnes(context);
    final isDrift = DreamyColors.isEtherealDrift(context);
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(isPixel ? 0 : (isDrift ? 20 : 28)),
      ),
      child: Container(
        padding: EdgeInsets.fromLTRB(
          12,
          isDrift ? 6 : 10,
          12,
          isDrift ? 6 : 10,
        ),
        decoration: BoxDecoration(
          color: isPixel
              ? DreamyColors.surface(context)
              : DreamyColors.isLight(context)
              ? Colors.white.withValues(alpha: 0.95)
              : DreamyColors.surface2(context).withValues(alpha: 0.9),
          border: Border(
            top: BorderSide(
              color: isPixel
                  ? DreamyColors.border(context)
                  : DreamyColors.textPrimaryColor(context).withValues(
                      alpha: DreamyColors.isLight(context) ? 0.08 : 0.15,
                    ),
              width: isPixel ? 2 : 0.5,
            ),
          ),
          boxShadow: isPixel
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 12,
                    offset: const Offset(0, -2),
                  ),
                ],
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _messageController,
                  enabled: !disabled && !_isSending,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(),
                  cursorColor: DreamyColors.textPrimaryColor(context),
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    fontSize: isDrift ? 15 : 16,
                  ),
                  decoration: InputDecoration(
                    hintText: '說一點最近的你...',
                    filled: true,
                    fillColor: DreamyColors.surface2(context),
                    hintStyle: TextStyle(
                      color: DreamyColors.aiBubbleText(
                        context,
                      ).withValues(alpha: 0.3),
                      fontSize: isDrift ? 15 : 16,
                    ),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: isDrift ? 8 : 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        isPixel ? 0 : (isDrift ? 18 : 24),
                      ),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GlowButton(
                onPressed: disabled || _isSending ? null : _sendMessage,
                height: isDrift ? 38 : 48,
                radius: isPixel ? 0 : (isDrift ? 18 : 24),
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
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _proactiveTimer?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    _matchmakingService.dispose();
    super.dispose();
  }
}

class _ChatEntry {
  final String text;
  final bool isMe;
  final bool isMediatorCard;
  final Map<String, dynamic> metadata;

  const _ChatEntry({
    required this.text,
    required this.isMe,
    this.isMediatorCard = false,
    this.metadata = const {},
  });
}

class _ChatBubble extends StatelessWidget {
  final String text;
  final bool isMe;
  final bool isMediatorCard;
  final Map<String, dynamic> metadata;
  final bool isActionPending;
  final bool isActionFinished;
  final Future<void> Function(Map<String, dynamic> metadata, bool accepted)?
  onCardAction;
  final bool? isNextSameSender;

  const _ChatBubble({
    required this.text,
    required this.isMe,
    this.isMediatorCard = false,
    this.metadata = const {},
    this.isActionPending = false,
    this.isActionFinished = false,
    this.onCardAction,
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
    if (isMediatorCard) return _buildMediatorCard(context);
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
                  borderRadius: DreamyColors.isPixelSnes(context)
                      ? BorderRadius.circular(0)
                      : BorderRadius.only(
                          topLeft: const Radius.circular(18),
                          topRight: const Radius.circular(18),
                          bottomLeft: Radius.circular(isMe ? 18 : 4),
                          bottomRight: Radius.circular(isMe ? 4 : 18),
                        ),
                  border: Border.all(
                    color: DreamyColors.isPixelSnes(context)
                        ? DreamyColors.border(context)
                        : DreamyColors.aiBubbleText(
                            context,
                          ).withValues(alpha: 0.08),
                    width: DreamyColors.isPixelSnes(context) ? 2 : 0.5,
                  ),
                  boxShadow: DreamyColors.isPixelSnes(context)
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isMe ? 0.04 : 0.08,
                            ),
                            blurRadius: isMe ? 0 : 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                ),
                child: Text(
                  text,
                  style: TextStyle(
                    color: isMe
                        ? DreamyColors.userBubbleText(context)
                        : DreamyColors.aiBubbleText(context),
                    fontSize: isDrift ? 15 : 16,
                    height: isDrift ? 1.4 : 1.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediatorCard(BuildContext context) {
    final proposal = _firstProposal();
    String proposalText(String key) {
      final value = proposal == null ? null : proposal[key];
      return value?.toString() ?? '';
    }

    final proposalRole = metadata['proposal_role']?.toString() ?? '';
    final eventType = metadata['event_type']?.toString() ?? '';
    final isReceiver =
        proposalRole == 'receiver' || eventType == 'incoming_match_interest';
    final matchedName = proposalText('matched_user_name').trim();
    final matchedId = proposalText('matched_user_id').trim();
    final candidateId = matchedName.isNotEmpty
        ? matchedName
        : matchedId.isNotEmpty
        ? matchedId
        : metadata['other_id']?.toString() ?? '';
    final primaryReason = isReceiver
        ? proposalText('receiver_reason')
        : proposalText('recommendation_reason');
    final fallbackReason = isReceiver
        ? proposalText('recommendation_reason')
        : proposalText('receiver_reason');
    final reason = primaryReason.trim().isNotEmpty
        ? primaryReason
        : fallbackReason.trim().isNotEmpty
        ? fallbackReason
        : text;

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
                if (candidateId.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    candidateId,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  reason.trim().isNotEmpty ? reason : text,
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                if (isActionFinished)
                  Text(
                    '已處理',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: DreamyColors.textPrimaryColor(
                        context,
                      ).withValues(alpha: 0.62),
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isActionPending || onCardAction == null
                              ? null
                              : () => onCardAction!(metadata, false),
                          child: const Text('婉拒'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: isActionPending || onCardAction == null
                              ? null
                              : () => onCardAction!(metadata, true),
                          child: isActionPending
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('接受'),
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

  Map<String, dynamic>? _firstProposal() {
    final matches = metadata['matches'];
    if (matches is List && matches.isNotEmpty) {
      final first = matches.first;
      if (first is Map<String, dynamic>) return first;
    }
    return null;
  }
}

class _ThinkingBubble extends StatelessWidget {
  const _ThinkingBubble();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(left: 46, bottom: 18),
      child: Align(
        alignment: Alignment.centerLeft,
        child: GlassCard(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          radius: 22,
          child: TypingIndicator(),
        ),
      ),
    );
  }
}
