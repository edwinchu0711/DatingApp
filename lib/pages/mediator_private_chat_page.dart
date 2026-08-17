import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/chat_media.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/matchmaking_api_service.dart';
import '../widgets/chat_gif_content.dart';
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
  final AyueV3ApiService _ayueV3Service = AyueV3ApiService();
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<_PrivateChatEntry> _messages = [];
  bool _isLoading = true;
  bool _isSending = false;
  Timer? _pollingTimer;

  static const List<String> _quickActions = ['幫我們協調約會', '你看完我們最近聊天，有什麼觀察？'];

  final StringBuffer _streamingBuffer = StringBuffer();
  int? _streamingPendingIndex;

  @override
  void initState() {
    super.initState();
    _loadMessages();
    _startPolling();
  }

  void _startPolling() {
    _pollingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _loadMessages(silent: true);
    });
  }

  bool get _isNearBottom {
    if (!_scrollController.hasClients) return true;
    final max = _scrollController.position.maxScrollExtent;
    final current = _scrollController.offset;
    return (max - current) < 120;
  }

  Future<void> _loadMessages({bool silent = false}) async {
    try {
      final messages = await _matchmakingService.getMediatorPrivateMessages(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
      );
      if (!mounted) return;

      final newEntries = messages
          .map(
            (message) => _PrivateChatEntry(
              text: message.content,
              isMe: message.senderId == widget.currentUserId,
              media: message.media,
            ),
          )
          .toList();

      bool hasChanged = false;
      final currentConfirmed = _messages.where((m) => !m.isPending).toList();
      if (newEntries.length != currentConfirmed.length) {
        hasChanged = true;
      } else {
        for (var i = 0; i < newEntries.length; i++) {
          if (newEntries[i].text != currentConfirmed[i].text ||
              newEntries[i].isMe != currentConfirmed[i].isMe ||
              newEntries[i].media?.uri != currentConfirmed[i].media?.uri) {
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

        if (!silent || (hasChanged && _isNearBottom)) {
          _scrollToEnd();
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      if (!silent) _showError(e.toString());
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
        const _PrivateChatEntry(text: '阿月看一下...', isMe: false, isPending: true),
      );
      _isSending = true;
    });
    _scrollToEnd();

    try {
      AyueV3FinalResponse? response;
      await for (final event in _ayueV3Service.streamPrivateMessage(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
        message: text,
      )) {
        if (!mounted) return;
        if (event.type == 'tool_started' &&
            event.text?.trim().isNotEmpty == true &&
            pendingIndex < _messages.length) {
          setState(() {
            _messages[pendingIndex] = _PrivateChatEntry(
              text: event.text!.trim(),
              isMe: false,
              isPending: true,
            );
          });
        } else if (event.type == 'token') {
          _streamingPendingIndex ??= pendingIndex;
          _appendStreamingToken(event.text ?? '', pendingIndex);
        } else if (event.type == 'final') {
          response = event.response;
        } else if (event.type == 'error') {
          throw AyueV3ApiException(event.reply ?? '阿月悄悄話暫時無法回覆。');
        }
      }
      final streamingIndex = _streamingPendingIndex;
      _streamingPendingIndex = null;
      _streamingBuffer.clear();
      if (response == null) {
        throw const AyueV3ApiException('阿月悄悄話連線中斷，請稍後再試。');
      }
      if (!mounted) return;
      setState(() {
        final shouldReplace =
            streamingIndex != null &&
            streamingIndex < _messages.length &&
            _messages[streamingIndex].isPending;
        if (shouldReplace) {
          _messages[streamingIndex] = _PrivateChatEntry(
            text: response!.reply,
            isMe: false,
          );
        } else {
          _messages.add(_PrivateChatEntry(text: response!.reply, isMe: false));
        }
      });
      _scrollToEnd();
    } catch (e) {
      if (mounted &&
          pendingIndex < _messages.length &&
          _messages[pendingIndex].isPending) {
        setState(() => _messages.removeAt(pendingIndex));
      }
      _streamingPendingIndex = null;
      _streamingBuffer.clear();
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _appendStreamingToken(String fragment, int pendingIndex) {
    if (!mounted || fragment.isEmpty) return;
    setState(() {
      _streamingBuffer.write(fragment);
      if (pendingIndex < _messages.length) {
        _messages[pendingIndex] = _PrivateChatEntry(
          text: _streamingBuffer.toString(),
          isMe: false,
          isPending: true,
        );
      }
    });
    _scrollToEnd();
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
                color: DreamyColors.isLight(context)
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
                          image: AssetImage('assets/images/講悄悄話.webp'),
                          fallbackIcon: Icons.dark_mode_rounded,
                          clipCircle: false,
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
          ),
        ),
      ),
      body: DreamyBackground(
        child: Column(
          children: [
            SizedBox(height: totalHeaderHeight + 8),
            Expanded(
              child: _isLoading
                  ? const Center(child: TypingIndicator(label: '阿月看一下...'))
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
                      itemCount: _messages.length,
                      itemBuilder: (context, index) {
                        final message = _messages[index];
                        final bool? nextIsMe = (index + 1 < _messages.length)
                            ? _messages[index + 1].isMe
                            : null;
                        final bool? isNextSameSender = nextIsMe != null
                            ? (nextIsMe == message.isMe)
                            : null;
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
    final isDrift = DreamyColors.isEtherealDrift(context);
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
            onPressed: _isSending ? null : () => _sendMessage(action),
            child: Text(
              action,
              style: TextStyle(
                fontSize: isDrift ? 12.5 : 13.5,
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
    final isDrift = DreamyColors.isEtherealDrift(context);
    final double bottomMargin = isNextSameSender == true
        ? (isDrift ? 4.0 : 6.0)
        : (isNextSameSender == false
              ? (isDrift ? 14.0 : 22.0)
              : (isDrift ? 6.0 : 10.0));
    return Padding(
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
                image: const AssetImage('assets/images/講悄悄話.webp'),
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
              child: entry.isPending
                  ? const TypingIndicator(label: '阿月看一下...')
                  : entry.media != null
                  ? ChatGifContent(
                      media: entry.media!,
                      caption: text,
                      textColor: isMe
                          ? DreamyColors.userBubbleText(context)
                          : DreamyColors.aiBubbleText(context),
                    )
                  : MarkdownMessageText(
                      text: text,
                      color: isMe
                          ? DreamyColors.userBubbleText(context)
                          : DreamyColors.aiBubbleText(context),
                      fontSize: isDrift ? 15 : 16,
                      height: isDrift ? 1.4 : 1.5,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputArea() {
    final isDrift = DreamyColors.isEtherealDrift(context);
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(isDrift ? 20 : 28),
      ),
      child: Container(
        padding: EdgeInsets.fromLTRB(
          12,
          isDrift ? 6 : 10,
          12,
          isDrift ? 6 : 10,
        ),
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
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    fontSize: isDrift ? 15 : 16,
                  ),
                  decoration: InputDecoration(
                    hintText: '問阿月關於這個人...',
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
                      borderRadius: BorderRadius.circular(isDrift ? 18 : 24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GlowButton(
                onPressed: _isSending ? null : () => _sendMessage(),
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
    _ayueV3Service.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}

class _PrivateChatEntry {
  final String text;
  final bool isMe;
  final bool isPending;
  final ChatMedia? media;

  const _PrivateChatEntry({
    required this.text,
    required this.isMe,
    this.isPending = false,
    this.media,
  });
}
