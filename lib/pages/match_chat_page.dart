import 'dart:async';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/matchmaking_api_service.dart';
import '../widgets/custom_widgets.dart';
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
      await _appendAiReplyTyping(_softenAiCopy(response.reply));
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
      const Duration(seconds: 30),
      (_) => _checkProactiveMessage(),
    );
  }

  Future<void> _checkProactiveMessage() async {
    final userId = _userId;
    if (userId == null || _isSending) return;
    try {
      final response = await _matchmakingService.proactiveCheck(userId);
      if (!mounted || !response.hasNew || response.message.isEmpty) return;
      await _appendAiReplyTyping(_softenAiCopy(response.message));
    } catch (_) {
      // Proactive checks should not interrupt the chat UI.
    }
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
    await _showAutoMatchStartedDialog();
    if (!mounted) return;
    if (started) {
      Navigator.pop(context, true);
      return;
    }
    await Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (context) => const MatchResultsPage(autoStart: true),
      ),
    );
  }

  Future<void> _showAutoMatchStartedDialog() {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('已自動配對....'),
        content: const Text('已自動配對，正在為你整理推薦結果....'),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('查看結果'),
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
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(78),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: GlassCard(
              radius: 24,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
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
                          'Match Maker',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const Text(
                          '深夜 AI 顧問',
                          style: TextStyle(
                            color: DreamyColors.textMuted,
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
      body: DreamyBackground(
        child: Column(
          children: [
            const SizedBox(height: 92),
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
                        return _ChatBubble(
                          text: message.text,
                          isMe: message.isMe,
                        );
                      },
                    ),
            ),
            _buildBottomInputArea(),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomInputArea() {
    final disabled = _isInitializing || _userId == null;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
          ),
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
                  cursorColor: DreamyColors.accent,
                  style: const TextStyle(color: DreamyColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: '說一點最近的你...',
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.055),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GlowButton(
                onPressed: disabled || _isSending ? null : _sendMessage,
                height: 48,
                radius: 24,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: const Icon(Icons.send_rounded, color: Colors.white),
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

  const _ChatEntry({required this.text, required this.isMe});
}

class _ChatBubble extends StatelessWidget {
  final String text;
  final bool isMe;

  const _ChatBubble({required this.text, required this.isMe});

  @override
  Widget build(BuildContext context) {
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
        padding: const EdgeInsets.only(bottom: 18),
        child: Row(
          mainAxisAlignment: isMe
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!isMe) ...[
              const GlowAvatar(
                size: 36,
                fallbackIcon: Icons.auto_awesome,
                glowColor: DreamyColors.accent,
              ),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width * 0.74,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  gradient: isMe
                      ? const LinearGradient(
                          colors: [DreamyColors.primary, DreamyColors.hotPink],
                        )
                      : null,
                  color: isMe ? null : Colors.white.withValues(alpha: 0.055),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(22),
                    topRight: const Radius.circular(22),
                    bottomLeft: Radius.circular(isMe ? 22 : 6),
                    bottomRight: Radius.circular(isMe ? 6 : 22),
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  boxShadow: isMe
                      ? [
                          BoxShadow(
                            color: DreamyColors.primary.withValues(alpha: 0.28),
                            blurRadius: 22,
                            offset: const Offset(0, 10),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  text,
                  style: const TextStyle(
                    color: DreamyColors.textPrimary,
                    fontSize: 16,
                    height: 1.5,
                  ),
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
