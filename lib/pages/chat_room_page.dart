import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' hide GlassCard;

import '../services/auth_service.dart';
import '../services/chat_service.dart';
import '../services/matchmaking_api_service.dart';
import '../widgets/custom_widgets.dart';
import 'mediator_private_chat_page.dart';

class ChatRoomPage extends StatefulWidget {
  final String currentUserId;
  final String otherUserId;
  final String otherUserName;
  final String? otherUserPhotoId;
  final int mediatorUnreadCount;

  const ChatRoomPage({
    super.key,
    required this.currentUserId,
    required this.otherUserId,
    required this.otherUserName,
    this.otherUserPhotoId,
    this.mediatorUnreadCount = 0,
  });

  @override
  State<ChatRoomPage> createState() => _ChatRoomPageState();
}

class _ChatRoomPageState extends State<ChatRoomPage> {
  final ChatService _chatService = ChatService();
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey<AnimatedListState> _listKey = GlobalKey<AnimatedListState>();

  List<ChatMessage> _messages = [];
  bool _isLoading = true;
  bool _isLoadingSuggestion = false;
  String? _guidanceSuggestion;
  String? _guidanceError;
  Timer? _pollingTimer;
  Timer? _mediatorUnreadTimer;
  bool _hasMediatorUnread = false;
  Future<List<int>>? _otherAvatarFuture;

  @override
  void initState() {
    super.initState();
    if (widget.otherUserPhotoId != null &&
        widget.otherUserPhotoId!.isNotEmpty) {
      _otherAvatarFuture = _authService.getProfilePhotoBytes(
        widget.otherUserPhotoId!,
      );
    }
    _hasMediatorUnread = widget.mediatorUnreadCount > 0;
    _loadMessages();
    _startPolling();
    _startMediatorUnreadPolling();
  }

  Future<void> _loadMessages() async {
    try {
      final messages = await _chatService.getMessages(
        currentUserId: widget.currentUserId,
        contactId: widget.otherUserId,
      );
      if (!mounted) return;
      if (_messages.isEmpty) {
        setState(() {
          _messages = messages;
          _isLoading = false;
        });
        return;
      }

      final pendingLocal = _messages.where((m) => m.isPending).toList();
      if (pendingLocal.isEmpty) {
        if (_messages.first.id != messages.first.id) {
          var newCount = 0;
          for (final message in messages) {
            if (message.id == _messages.first.id) break;
            newCount++;
          }
          if (newCount > 0 && newCount < messages.length) {
            for (var i = newCount - 1; i >= 0; i--) {
              _messages.insert(0, messages[i]);
              _listKey.currentState?.insertItem(
                0,
                duration: const Duration(milliseconds: 300),
              );
            }
          } else {
            setState(() {
              _messages = messages;
              _isLoading = false;
            });
          }
        }
        return;
      }

      // Pending messages exist: detect which ones the server has confirmed
      // by matching senderId + content (ids differ between local and server).
      final serverSentContents = messages
          .where((m) => m.senderId == widget.currentUserId)
          .map((m) => m.content.trim())
          .toSet();
      final stillPending = pendingLocal
          .where((m) => !serverSentContents.contains(m.content.trim()))
          .toList();

      // Remove confirmed pending locals from _messages; then prepend any
      // server messages we don't already know by id.
      final nonPending = _messages.where((m) => !m.isPending).toList();
      final knownIds = nonPending.map((m) => m.id).toSet();
      final toPrepend = messages
          .where((m) => !knownIds.contains(m.id))
          .toList();
      setState(() {
        _messages = [...stillPending, ...toPrepend, ...nonPending];
        _isLoading = false;
      });
      for (var i = 0; i < toPrepend.length; i++) {
        _listKey.currentState?.insertItem(
          stillPending.length + i,
          duration: const Duration(milliseconds: 300),
        );
      }
    } catch (e) {
      debugPrint('Error loading messages: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _startPolling() {
    _pollingTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _loadMessages(),
    );
  }

  void _startMediatorUnreadPolling() {
    _refreshMediatorUnread();
    _mediatorUnreadTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _refreshMediatorUnread(),
    );
  }

  Future<void> _refreshMediatorUnread() async {
    try {
      final contacts = await _matchmakingService.getContacts(
        widget.currentUserId,
      );
      MatchContact? contact;
      for (final item in contacts) {
        if (item.id == widget.otherUserId) {
          contact = item;
          break;
        }
      }
      if (!mounted || contact == null) return;
      final hasUnread = contact.mediatorUnreadCount > 0;
      if (hasUnread != _hasMediatorUnread) {
        setState(() => _hasMediatorUnread = hasUnread);
      }
    } catch (e) {
      debugPrint('Failed to refresh mediator unread: $e');
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;
    _messageController.clear();

    final localMsg = ChatMessage.local(
      senderId: widget.currentUserId,
      receiverId: widget.otherUserId,
      roomId: _chatService.getRoomId(widget.currentUserId, widget.otherUserId),
      content: text,
    ).copyWith(isPending: true);

    setState(() {
      _messages.insert(0, localMsg);
    });
    _listKey.currentState?.insertItem(
      0,
      duration: const Duration(milliseconds: 300),
    );
    _scrollController.animateTo(
      0.0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );

    try {
      final result = await _chatService.sendMessage(
        senderId: widget.currentUserId,
        receiverId: widget.otherUserId,
        content: text,
      );

      if (!mounted) return;
      if (result.isFailed) {
        final idx = _messages.indexWhere((m) => m.id == localMsg.id);
        if (idx >= 0) {
          setState(() {
            _messages[idx] = _messages[idx].copyWith(
              isPending: false,
              isFailed: true,
            );
          });
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('訊息因安全考量未送出')));
        return;
      }

      final idx = _messages.indexWhere((m) => m.id == localMsg.id);
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(isPending: false);
        });
      }
      unawaited(_reportGuidanceActivity());
    } catch (e) {
      debugPrint('Failed to send: $e');
      if (!mounted) return;
      final idx = _messages.indexWhere((m) => m.id == localMsg.id);
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            isPending: false,
            isFailed: true,
          );
        });
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('訊息送不出去：$e')));
    }
  }

  Future<void> _reportGuidanceActivity() async {
    try {
      await _matchmakingService.reportGuidanceActivity(
        userId: widget.currentUserId,
        contactId: widget.otherUserId,
      );
    } catch (e) {
      debugPrint('Failed to report guidance activity: $e');
    }
  }

  String _guidanceSeedText() {
    final draft = _messageController.text.trim();
    if (draft.isNotEmpty) return draft;

    for (final message in _messages) {
      final content = message.content.trim();
      if (message.senderId != widget.currentUserId && content.isNotEmpty) {
        return '對方剛剛說：「$content」，請給我自然一點的回覆建議。';
      }
    }

    return '請根據目前聊天狀態，給我一個自然、不尷尬的回覆方向。';
  }

  Future<void> _requestGuidanceSuggestion() async {
    if (_isLoadingSuggestion) return;
    setState(() {
      _isLoadingSuggestion = true;
      _guidanceError = null;
    });

    try {
      final response = await _matchmakingService.getGuidanceSuggestion(
        userId: widget.currentUserId,
        contactId: widget.otherUserId,
        inputText: _guidanceSeedText(),
      );
      if (!mounted) return;
      final suggestion = response.suggestion.trim();
      setState(() {
        _guidanceSuggestion = suggestion.isEmpty
            ? '目前沒有明確建議，可以先自然回應對方。'
            : suggestion;
      });
    } catch (e) {
      debugPrint('Failed to request guidance suggestion: $e');
      if (!mounted) return;
      setState(() => _guidanceError = '回覆建議暫時無法產生，稍後再試。');
    } finally {
      if (mounted) setState(() => _isLoadingSuggestion = false);
    }
  }

  void _applyGuidanceSuggestion() {
    final suggestion = _guidanceSuggestion?.trim();
    if (suggestion == null || suggestion.isEmpty) return;
    _messageController.text = suggestion;
    _messageController.selection = TextSelection.fromPosition(
      TextPosition(offset: suggestion.length),
    );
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
            child: AdaptiveGlass(
              quality: GlassQuality.premium,

              shape: LiquidRoundedSuperellipse(borderRadius: 24),
              settings: LiquidGlassSettings(
                blur: 1,
                glassColor: DreamyColors.isLight(context)
                    ? Colors.white.withValues(alpha: 0.15)
                    : DreamyColors.surface2(context).withValues(alpha: 0.25),
                refractiveIndex: 1.05,
                thickness: 45,
                chromaticAberration: 0.02,
                lightIntensity: 0.5,
                specularSharpness: GlassSpecularSharpness.sharp,
                shadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 8,
                  ),
                ],
                visibility: 1,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: DreamyColors.textPrimaryColor(context).withValues(
                      alpha: DreamyColors.isLight(context) ? 0.08 : 0.15,
                    ),
                    width: 0.5,
                  ),
                  borderRadius: BorderRadius.circular(24),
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
                    _buildAvatar(42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.otherUserName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: '阿月悄悄話',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _openMediatorPrivateChat,
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: DreamyColors.textPrimaryColor(
                                context,
                              ).withValues(alpha: 0.22),
                            ),
                            color: DreamyColors.brand(
                              context,
                            ).withValues(alpha: 0.18),
                          ),
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: [
                              Icon(
                                Icons.dark_mode_rounded,
                                size: 20,
                                color: DreamyColors.textPrimaryColor(context),
                              ),
                              if (_hasMediatorUnread)
                                Positioned(
                                  top: -2,
                                  right: -2,
                                  child: Container(
                                    width: 10,
                                    height: 10,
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
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          const SizedBox(height: 40),
          Expanded(
            child: _isLoading
                ? const Center(child: TypingIndicator(label: '正在打開聊天室'))
                : _messages.isEmpty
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
                : AnimatedList(
                    key: _listKey,
                    controller: _scrollController,
                    reverse: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 20,
                    ),
                    initialItemCount: _messages.length,
                    itemBuilder: (context, index, animation) {
                      final msg = _messages[index];
                      final isMe = msg.senderId == widget.currentUserId;
                      return SlideTransition(
                        position: animation.drive(
                          Tween(
                            begin: const Offset(0, 0.16),
                            end: Offset.zero,
                          ).chain(CurveTween(curve: Curves.easeOutCubic)),
                        ),
                        child: FadeTransition(
                          opacity: animation,
                          child: _buildChatBubble(
                            msg.content,
                            isMe,
                            isPending: msg.isPending,
                            isFailed: msg.isFailed,
                          ),
                        ),
                      );
                    },
                  ),
          ),
          _buildBottomInputArea(),
        ],
      ),
    );
  }

  Future<void> _openMediatorPrivateChat() async {
    if (_hasMediatorUnread) {
      setState(() => _hasMediatorUnread = false);
    }
    await Navigator.push<void>(
      context,
      PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) =>
            MediatorPrivateChatPage(
              currentUserId: widget.currentUserId,
              otherUserId: widget.otherUserId,
              otherUserName: widget.otherUserName,
            ),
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
      ),
    );
    await _refreshMediatorUnread();
  }

  Widget _buildChatBubble(
    String text,
    bool isMe, {
    bool isPending = false,
    bool isFailed = false,
  }) {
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        mainAxisAlignment: isMe
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe) ...[_buildAvatar(34), const SizedBox(width: 10)],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.74,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(22),
                  topRight: const Radius.circular(22),
                  bottomLeft: Radius.circular(isMe ? 22 : 6),
                  bottomRight: Radius.circular(isMe ? 6 : 22),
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
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      text,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 16,
                        height: 1.5,
                        decoration: isFailed
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                  if (isFailed) ...[
                    const SizedBox(width: 6),
                    Icon(
                      Icons.error_outline_rounded,
                      size: 16,
                      color: const Color(0xFFE53935).withValues(alpha: 0.8),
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

  Widget _buildAvatar(double size) {
    if (_otherAvatarFuture == null) {
      return GlowAvatar(size: size, fallbackIcon: Icons.person);
    }
    return FutureBuilder<List<int>>(
      future: _otherAvatarFuture,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return GlowAvatar(
            size: size,
            image: MemoryImage(Uint8List.fromList(snapshot.data!)),
          );
        }
        return GlowAvatar(size: size, fallbackIcon: Icons.person);
      },
    );
  }

  Widget _buildBottomInputArea() {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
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
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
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
              _buildGuidancePanel(),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      cursorColor: DreamyColors.textPrimaryColor(context),
                      style: TextStyle(
                        color: DreamyColors.textPrimaryColor(context),
                      ),
                      decoration: InputDecoration(
                        hintText: '傳一點真實的你...',
                        filled: true,
                        fillColor: DreamyColors.surface2(context),
                        hintStyle: TextStyle(
                          color: DreamyColors.aiBubbleText(
                            context,
                          ).withValues(alpha: 0.3),
                        ),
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
                    onPressed: _sendMessage,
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGuidancePanel() {
    if (_isLoadingSuggestion) {
      return const Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: GlassCard(
          radius: 18,
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: TypingIndicator(label: 'AI 正在整理回覆方向'),
        ),
      );
    }

    final suggestion = _guidanceSuggestion;
    final error = _guidanceError;
    if (suggestion == null && error == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _requestGuidanceSuggestion,
          icon: Icon(
            Icons.auto_awesome_rounded,
            size: 18,
            color: DreamyColors.textPrimaryColor(context),
          ),
          label: Text(
            '給我回覆建議',
            style: TextStyle(color: DreamyColors.textPrimaryColor(context)),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        color: DreamyColors.surface2(context).withValues(alpha: 0.9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  error == null
                      ? Icons.auto_awesome_rounded
                      : Icons.info_outline_rounded,
                  size: 18,
                  color: DreamyColors.textPrimaryColor(context),
                ),
                const SizedBox(width: 8),
                Text(
                  error == null ? 'AI 回覆建議' : '提示',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.close_rounded,
                    color: DreamyColors.aiBubbleText(
                      context,
                    ).withValues(alpha: 0.6),
                  ),
                  onPressed: () {
                    setState(() {
                      _guidanceSuggestion = null;
                      _guidanceError = null;
                    });
                  },
                ),
              ],
            ),
            Text(
              error ?? suggestion ?? '',
              style: TextStyle(
                color: DreamyColors.textPrimaryColor(context),
                height: 1.45,
              ),
            ),
            if (error == null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _applyGuidanceSuggestion,
                  child: Text(
                    '套用到輸入框',
                    style: TextStyle(
                      color: DreamyColors.textPrimaryColor(context),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _mediatorUnreadTimer?.cancel();
    _matchmakingService.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}
