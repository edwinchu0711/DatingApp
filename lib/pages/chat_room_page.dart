import 'dart:async';
import 'package:flutter/material.dart';
import 'dart:typed_data';
import '../services/auth_service.dart';
import '../services/chat_service.dart';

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
    if (widget.otherUserPhotoId != null && widget.otherUserPhotoId!.isNotEmpty) {
      _otherAvatarFuture = _authService.getProfilePhotoBytes(widget.otherUserPhotoId!);
    }
    _loadMessages();
    _startPolling();
  }

  Future<void> _loadMessages() async {
    try {
      final messages = await _chatService.getMessages(_roomId);
      if (mounted) {
        if (_messages.isEmpty) {
          setState(() {
            _messages = messages;
            _isLoading = false;
          });
        } else if (messages.isNotEmpty && _messages.first.id != messages.first.id) {
          // Identify newly arrived messages when polling
          int newCount = 0;
          for (var m in messages) {
            if (m.id == _messages.first.id) break;
            newCount++;
          }
          
          if (newCount > 0 && newCount < messages.length) {
            // Animate these new items in
            for (int i = newCount - 1; i >= 0; i--) {
              _messages.insert(0, messages[i]);
              _listKey.currentState?.insertItem(0, duration: const Duration(milliseconds: 300));
            }
          } else {
            setState(() {
              _messages = messages;
              _isLoading = false;
            });
          }
        }
      }
    } catch (e) {
      print('❌ Error loading messages: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _startPolling() {
    // Poll the database every 3 seconds as a fallback for Appwrite Realtime
    _pollingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _loadMessages();
    });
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
      
      // Optimistic UI update
      if (mounted) {
        final exists = _messages.any((m) => m.id == msg.id);
        if (!exists) {
          _messages.insert(0, msg);
          _listKey.currentState?.insertItem(0, duration: const Duration(milliseconds: 300));
        }
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      print('❌ Failed to send: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('發送失敗: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    
    // Background color matching the mock-up
    final backgroundColor = const Color(0xFFF4F7F9); 
    final headerColor = colorScheme.secondary.withOpacity(0.8);

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(60.0),
        child: AppBar(
          backgroundColor: headerColor,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
          title: Row(
            children: [
              _buildAvatar(40, colorScheme),
              const SizedBox(width: 12),
              Text(
                widget.otherUserName,
                style: const TextStyle(
                  color: Colors.black87,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: colorScheme.primary))
                : AnimatedList(
                    key: _listKey,
                    controller: _scrollController,
                    reverse: true,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                    initialItemCount: _messages.length,
                    itemBuilder: (context, index, animation) {
                      final msg = _messages[index];
                      final isMe = msg.senderId == widget.currentUserId;
                      
                      return SlideTransition(
                        position: animation.drive(Tween(begin: const Offset(0.0, 0.2), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic))),
                        child: FadeTransition(
                          opacity: animation,
                          child: SizeTransition(
                            sizeFactor: animation.drive(Tween(begin: 0.8, end: 1.0).chain(CurveTween(curve: Curves.easeOutCubic))),
                            axisAlignment: -1.0,
                            child: _buildChatBubble(msg.content, isMe, colorScheme),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          _buildBottomInputArea(colorScheme),
        ],
      ),
    );
  }

  Widget _buildChatBubble(String text, bool isMe, ColorScheme colorScheme) {
    // Colors matching the mock-up
    final myBubbleColor = colorScheme.secondary.withOpacity(0.7); // Light blue for me
    final friendBubbleColor = colorScheme.primary; // Darker blue for friend
    
    return Padding(
      padding: const EdgeInsets.only(bottom: 24.0),
      child: Row(
        mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe) ...[
            _buildAvatar(36, colorScheme),
            const SizedBox(width: 12),
          ],
          
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: isMe ? myBubbleColor : friendBubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: isMe ? const Radius.circular(16) : const Radius.circular(4),
                  bottomRight: isMe ? const Radius.circular(4) : const Radius.circular(16),
                ),
              ),
              child: Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  height: 1.3,
                ),
              ),
            ),
          ),
          
          // No extra padding on the right for 'isMe' so it hugs the right edge!
          if (!isMe) const SizedBox(width: 48), // Keep friend's bubble from reaching the far right edge
        ],
      ),
    );
  }

  Widget _buildAvatar(double size, ColorScheme colorScheme) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: ClipOval(
        child: _otherAvatarFuture != null
            ? FutureBuilder<List<int>>(
                future: _otherAvatarFuture,
                builder: (context, snapshot) {
                  if (snapshot.hasData) {
                    return Image.memory(
                      Uint8List.fromList(snapshot.data!),
                      fit: BoxFit.cover,
                    );
                  }
                  return Icon(Icons.person, size: size * 0.6, color: colorScheme.primary);
                },
              )
            : Icon(Icons.person, size: size * 0.6, color: colorScheme.primary),
      ),
    );
  }

  Widget _buildBottomInputArea(ColorScheme colorScheme) {
    final inputBarColor = colorScheme.secondary.withOpacity(0.8);
    
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      decoration: BoxDecoration(
        color: inputBarColor,
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: TextField(
                  controller: _messageController,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(),
                  decoration: const InputDecoration(
                    hintText: '輸入訊息...',
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            GestureDetector(
              onTap: _sendMessage,
              child: Container(
                padding: const EdgeInsets.all(12),
                child: const Icon(
                  Icons.send,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
