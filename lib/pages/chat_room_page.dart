import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/chat_service.dart';
import '../widgets/custom_widgets.dart';

class ChatRoomPage extends StatefulWidget {
  final String currentUserId;
  final String otherUserId;
  final String otherUserName;
  final String? otherUserPhotoId;

  const ChatRoomPage({
    super.key,
    required this.currentUserId,
    required this.otherUserId,
    required this.otherUserName,
    this.otherUserPhotoId,
  });

  @override
  State<ChatRoomPage> createState() => _ChatRoomPageState();
}

class _ChatRoomPageState extends State<ChatRoomPage> {
  final ChatService _chatService = ChatService();
  final AuthService _authService = AuthService();
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey<AnimatedListState> _listKey = GlobalKey<AnimatedListState>();

  List<ChatMessage> _messages = [];
  bool _isLoading = true;
  Timer? _pollingTimer;
  late String _roomId;
  Future<List<int>>? _otherAvatarFuture;

  @override
  void initState() {
    super.initState();
    _roomId = _chatService.getRoomId(widget.currentUserId, widget.otherUserId);
    if (widget.otherUserPhotoId != null &&
        widget.otherUserPhotoId!.isNotEmpty) {
      _otherAvatarFuture = _authService.getProfilePhotoBytes(
        widget.otherUserPhotoId!,
      );
    }
    _loadMessages();
    _startPolling();
  }

  Future<void> _loadMessages() async {
    try {
      final messages = await _chatService.getMessages(_roomId);
      if (!mounted) return;
      if (_messages.isEmpty) {
        setState(() {
          _messages = messages;
          _isLoading = false;
        });
      } else if (messages.isNotEmpty &&
          _messages.first.id != messages.first.id) {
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

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;
    _messageController.clear();

    try {
      final msg = await _chatService.sendMessage(
        senderId: widget.currentUserId,
        receiverId: widget.otherUserId,
        content: text,
      );

      if (mounted) {
        final exists = _messages.any((m) => m.id == msg.id);
        if (!exists) {
          _messages.insert(0, msg);
          _listKey.currentState?.insertItem(
            0,
            duration: const Duration(milliseconds: 300),
          );
        }
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      debugPrint('Failed to send: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('訊息送不出去：$e')));
      }
    }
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
                ],
              ),
            ),
          ),
        ),
      ),
      body: DreamyBackground(
        topBlur: false,
        child: Column(
          children: [
            const SizedBox(height: 92),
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
                            child: _buildChatBubble(msg.content, isMe),
                          ),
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

  Widget _buildChatBubble(String text, bool isMe) {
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
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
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
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(),
                  cursorColor: DreamyColors.accent,
                  style: const TextStyle(color: DreamyColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: '傳一點真實的你...',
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
                onPressed: _sendMessage,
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

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}
