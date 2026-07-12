import 'dart:async';

import 'package:flutter/material.dart';

import '../services/matchmaking_api_service.dart';
import '../widgets/custom_widgets.dart';

class MediatorPrivateChatPage extends StatefulWidget {
  final String currentUserId;
  final String otherUserId;
  final String otherUserName;

  const MediatorPrivateChatPage({
    super.key,
    required this.currentUserId,
    required this.otherUserId,
    required this.otherUserName,
  });

  @override
  State<MediatorPrivateChatPage> createState() =>
      _MediatorPrivateChatPageState();
}

class _MediatorPrivateChatPageState extends State<MediatorPrivateChatPage> {
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<_PrivateChatEntry> _messages = [];
  final Map<String, String> _quizAnswers = {};
  bool _isLoading = true;
  bool _isSending = false;
  bool _isQuizBusy = false;
  Timer? _pollingTimer;
  RelationshipFunState? _funState;

  static const List<String> _quickActions = [
    '幫我探探他的口風',
    '幫我問一件他的有趣小事',
    '幫我們協調約會',
    '你看完我們最近聊天，有什麼觀察？',
  ];

  @override
  void initState() {
    super.initState();
    _loadMessages();
    _startPolling();
  }

  void _startPolling() {
    _pollingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _loadMessages(silent: true);
      _loadRelationshipFun(silent: true);
    });
  }

  Future<void> _loadMessages({bool silent = false}) async {
    try {
      final messages = await _matchmakingService.getMediatorPrivateMessages(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
      );
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(
            messages.map(
              (message) => _PrivateChatEntry(
                text: message.content,
                isMe: message.senderId == widget.currentUserId,
              ),
            ),
          );
        _isLoading = false;
      });
      _scrollToEnd();
      if (!silent) unawaited(_loadRelationshipFun());
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      if (!silent) _showError(e.toString());
    }
  }

  Future<void> _loadRelationshipFun({bool silent = false}) async {
    try {
      final state = await _matchmakingService.getRelationshipFunState(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
      );
      if (!mounted) return;
      setState(() {
        _funState = state.isVisible ? state : null;
        _syncQuizAnswers(state);
      });
    } catch (e) {
      if (!silent && mounted) _showError(e.toString());
    }
  }

  void _syncQuizAnswers(RelationshipFunState state) {
    if (state.status != 'active' || state.myCompleted) return;
    for (final question in state.questions) {
      final saved = state.myAnswers[question.id];
      final current = _quizAnswers[question.id];
      if (saved != null && saved.isNotEmpty) {
        _quizAnswers[question.id] = saved;
      } else if (current == null && question.options.isNotEmpty) {
        _quizAnswers[question.id] = question.options.first;
      }
    }
  }

  Future<void> _sendMessage([String? overrideText]) async {
    final text = (overrideText ?? _messageController.text).trim();
    if (text.isEmpty || _isSending) return;
    _messageController.clear();
    final pendingIndex = _messages.length + 1;
    setState(() {
      _messages.add(_PrivateChatEntry(text: text, isMe: true));
      _messages.add(
        const _PrivateChatEntry(
          text: '阿月看一下...',
          isMe: false,
          isPending: true,
        ),
      );
      _isSending = true;
    });
    _scrollToEnd();

    try {
      final response = await _matchmakingService.sendMediatorPrivateMessage(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
        message: text,
      );
      if (!mounted) return;
      setState(() {
        if (pendingIndex < _messages.length &&
            _messages[pendingIndex].isPending) {
          _messages[pendingIndex] = _PrivateChatEntry(
            text: response.reply,
            isMe: false,
          );
        } else {
          _messages.add(_PrivateChatEntry(text: response.reply, isMe: false));
        }
      });
      _scrollToEnd();
    } catch (e) {
      if (mounted &&
          pendingIndex < _messages.length &&
          _messages[pendingIndex].isPending) {
        setState(() => _messages.removeAt(pendingIndex));
      }
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _startRelationshipQuiz() async {
    if (_isQuizBusy) return;
    setState(() => _isQuizBusy = true);
    try {
      final state = await _matchmakingService.startRelationshipQuiz(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
      );
      if (!mounted) return;
      setState(() {
        _funState = state;
        _syncQuizAnswers(state);
      });
      _scrollToEnd();
    } catch (e) {
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isQuizBusy = false);
    }
  }

  Future<void> _submitRelationshipQuiz() async {
    final state = _funState;
    if (state == null || _isQuizBusy) return;
    setState(() => _isQuizBusy = true);
    try {
      final answers = <String, String>{};
      for (final question in state.questions) {
        final answer = _quizAnswers[question.id];
        if (answer != null && answer.isNotEmpty) {
          answers[question.id] = answer;
        }
      }
      final nextState = await _matchmakingService.answerRelationshipQuiz(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
        answers: answers,
      );
      if (!mounted) return;
      setState(() => _funState = nextState);
      _scrollToEnd();
    } catch (e) {
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isQuizBusy = false);
    }
  }

  Future<void> _drawRelationshipTopic() async {
    if (_isQuizBusy) return;
    setState(() => _isQuizBusy = true);
    try {
      final state = await _matchmakingService.drawRelationshipTopic(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
      );
      if (!mounted) return;
      setState(() => _funState = state);
      _scrollToEnd();
    } catch (e) {
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isQuizBusy = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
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
              color: DreamyColors.isLight(context)
                  ? Colors.white.withValues(alpha: 0.9)
                  : DreamyColors.surface2(context).withValues(alpha: 0.85),
              blur: true,
              border: Border.all(
                color: DreamyColors.textPrimaryColor(context).withValues(
                  alpha: DreamyColors.isLight(context) ? 0.08 : 0.15,
                ),
                width: 0.5,
              ),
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
                    fallbackIcon: Icons.dark_mode_rounded,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '阿月悄悄話',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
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
              child: _isLoading
                  ? const Center(child: TypingIndicator(label: '阿月看一下...'))
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
                      itemCount: _messages.length,
                      itemBuilder: (context, index) {
                        final message = _messages[index];
                        return _buildBubble(message);
                      },
                    ),
            ),
            _buildRelationshipQuizCard(),
            _buildQuickActions(),
            _buildInputArea(),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActions() {
    final actions = [..._quickActions, '默契小測驗'];
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemBuilder: (context, index) {
          final action = actions[index];
          return OutlinedButton(
            onPressed: _isSending || _isQuizBusy
                ? null
                : action == '默契小測驗'
                ? _startRelationshipQuiz
                : () => _sendMessage(action),
            child: Text(action),
          );
        },
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemCount: actions.length,
      ),
    );
  }

  Widget _buildRelationshipQuizCard() {
    final state = _funState;
    if (state == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: GlassCard(
        radius: 18,
        padding: const EdgeInsets.all(14),
        color: DreamyColors.surface2(context).withValues(alpha: 0.94),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('來玩個默契小測驗吧！',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            if (state.status == 'active' && state.myCompleted)
              Text(
                '你已經作答，等對方也完成後阿月會帶回結果。',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else if (state.status == 'active')
              _buildActiveQuiz(state)
            else if (state.status == 'completed')
              _buildCompletedQuiz(state)
            else
              Text('這輪測驗已結束，可以再開一輪。',
                  style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveQuiz(RelationshipFunState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...state.questions.map((question) {
          final value = _quizAnswers[question.id] ??
              (question.options.isNotEmpty ? question.options.first : '');
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DropdownButtonFormField<String>(
              initialValue: value.isEmpty ? null : value,
              decoration: InputDecoration(
                labelText: question.text,
                isDense: true,
                filled: true,
                fillColor: DreamyColors.surface(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              items: question.options
                  .map(
                    (option) => DropdownMenuItem(
                      value: option,
                      child: Text(option),
                    ),
                  )
                  .toList(),
              onChanged: _isQuizBusy
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() => _quizAnswers[question.id] = value);
                    },
            ),
          );
        }),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isQuizBusy ? null : _submitRelationshipQuiz,
            child: _isQuizBusy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('送出答案'),
          ),
        ),
      ],
    );
  }

  Widget _buildCompletedQuiz(RelationshipFunState state) {
    final result = state.result;
    final matched = result?.matchedAnswers.join('、') ?? '';
    final topic = state.topic.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          result == null
              ? '測驗完成。'
              : '你們這輪默契是 ${result.matchCount}/${result.total}'
                    '${matched.isNotEmpty ? '：$matched' : '。'}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (topic.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(topic, style: Theme.of(context).textTheme.bodyMedium),
        ],
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isQuizBusy ? null : _drawRelationshipTopic,
            child: Text(topic.isEmpty ? '抽一個話題' : '再看今天話題'),
          ),
        ),
      ],
    );
  }

  Widget _buildBubble(_PrivateChatEntry entry) {
    final text = entry.text;
    final isMe = entry.isMe;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        mainAxisAlignment: isMe
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe) ...[
            const GlowAvatar(size: 32, fallbackIcon: Icons.dark_mode_rounded),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.74,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: isMe
                    ? DreamyColors.bubbleUser(context)
                    : DreamyColors.bubbleAI(context),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(22),
                  topRight: const Radius.circular(22),
                  bottomLeft: Radius.circular(isMe ? 22 : 6),
                  bottomRight: Radius.circular(isMe ? 6 : 22),
                ),
                border: Border.all(
                  color: DreamyColors.textPrimaryColor(context).withValues(
                    alpha: DreamyColors.isLight(context) ? 0.08 : 0.15,
                  ),
                  width: 0.5,
                ),
              ),
              child: entry.isPending
                  ? const TypingIndicator(label: '阿月看一下...')
                  : Text(
                      text,
                      style: TextStyle(
                        color: isMe
                            ? DreamyColors.userBubbleText(context)
                            : DreamyColors.aiBubbleText(context),
                        fontSize: 16,
                        height: 1.5,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputArea() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: DreamyColors.isLight(context)
            ? Colors.white.withValues(alpha: 0.95)
            : DreamyColors.surface2(context).withValues(alpha: 0.9),
        border: Border(
          top: BorderSide(
            color: DreamyColors.textPrimaryColor(
              context,
            ).withValues(alpha: DreamyColors.isLight(context) ? 0.08 : 0.15),
            width: 0.5,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _messageController,
                minLines: 1,
                maxLines: 5,
                enabled: !_isSending,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendMessage(),
                cursorColor: DreamyColors.textPrimaryColor(context),
                decoration: InputDecoration(
                  hintText: '問阿月關於這個人...',
                  filled: true,
                  fillColor: DreamyColors.surface2(context),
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
              onPressed: _isSending ? null : () => _sendMessage(),
              height: 48,
              radius: 24,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Icon(
                Icons.send_rounded,
                color: DreamyColors.textPrimaryColor(context),
              ),
            ),
          ],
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
    _pollingTimer?.cancel();
    _matchmakingService.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}

class _PrivateChatEntry {
  final String text;
  final bool isMe;
  final bool isPending;

  const _PrivateChatEntry({
    required this.text,
    required this.isMe,
    this.isPending = false,
  });
}
