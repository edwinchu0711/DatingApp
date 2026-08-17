import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:appwrite/appwrite.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/auth_service.dart';
import '../services/chat_image_cache.dart';
import '../services/chat_service.dart';
import '../services/matchmaking_api_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/chat_gif_content.dart';
import '../widgets/chat_image_content.dart';
import '../widgets/chat_image_picker_sheet.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/relationship_date_coordination_card.dart';
import 'ayue_calendar_page.dart';
import 'mediator_private_chat_page.dart';
import 'public_profile_page.dart';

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
  final FocusNode _messageFocusNode = FocusNode();
  List<ChatMessage> _messages = [];
  bool _isLoading = true;
  bool _userScrolledAway = false;
  Timer? _pollingTimer;
  Timer? _mediatorUnreadTimer;
  bool _hasMediatorUnread = false;
  bool _isSendingImage = false;
  bool _showImagePicker = false;
  RealtimeSubscription? _realtimeSubscription;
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
    _scrollController.addListener(_onScrollChanged);
    _loadMessages();
    _startPolling();
    _startMediatorUnreadPolling();
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final current = _scrollController.offset;
    if (current > 40) {
      _userScrolledAway = true;
    } else if (_userScrolledAway && current < 10) {
      _userScrolledAway = false;
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _userScrolledAway = true;
    }
    return false;
  }

  void _scrollToBottomIfNear() {
    if (!_scrollController.hasClients) return;
    if (_userScrolledAway) return;
    final current = _scrollController.offset;
    if (current < 200) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _loadMessages() async {
    try {
      final messages = await _chatService.getMessages(
        currentUserId: widget.currentUserId,
        contactId: widget.otherUserId,
      );
      if (!mounted) return;
      final reconciled = reconcileChatMessages(_messages, messages);
      final changed = _isLoading || !_sameMessages(_messages, reconciled);
      if (!changed) return;
      if (_isLoading) {
        await _prefetchRemoteImages(reconciled);
        if (!mounted) return;
      }
      setState(() {
        _messages = reconciled;
        _isLoading = false;
      });
      _scrollToBottomIfNear();
    } catch (e) {
      debugPrint('Error loading messages: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _prefetchRemoteImages(List<ChatMessage> messages) async {
    final cache = ChatImageCacheService();
    final fileIds = <String>{
      for (final message in messages)
        if (message.media?.appwriteFileId != null &&
            message.media!.appwriteFileId!.isNotEmpty)
          message.media!.appwriteFileId!,
    };
    if (fileIds.isEmpty) return;
    try {
      await Future.wait(
        fileIds.map(
          (id) => cache.prefetch(id).catchError((_) {}),
        ),
      ).timeout(
        const Duration(seconds: 4),
        onTimeout: () => <void>[],
      );
    } catch (_) {
      // Never block showing the chat on image prefetch failures.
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
      _userScrolledAway = false;
    });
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
        clientMessageId: localMsg.id,
      );

      if (!mounted) return;
      if (result.isFailed) {
        final idx = _messages.indexWhere((m) => m.id == localMsg.id);
        if (idx >= 0) {
          setState(() {
            _messages[idx] = _messages[idx].copyWith(
              isPending: false,
              isFailed: true,
              riskLevel: result.riskLevel,
              riskDelivery: result.riskDelivery,
            );
          });
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.riskLevel == 'unavailable'
                  ? '安全檢查暫時無法完成，訊息未送出'
                  : '訊息因安全考量未送出',
            ),
          ),
        );
        return;
      }

      final idx = _messages.indexWhere((m) => m.id == localMsg.id);
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            isPending: false,
            riskLevel: result.riskLevel,
            riskDelivery: result.riskDelivery,
          );
        });
      }
      if ({'warning', 'restricted'}.contains(result.riskLevel) && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('這則訊息已送出，安全系統建議留意對方的界線。')));
      }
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

  void _toggleImagePicker() {
    if (_isSendingImage) return;
    if (!_showImagePicker) {
      FocusScope.of(context).unfocus();
    }
    setState(() {
      _showImagePicker = !_showImagePicker;
    });
  }

  Future<void> _onImagePickedFromInline(XFile picked) async {
    setState(() {
      _showImagePicker = false;
    });
    await _uploadAndSendImage(picked);
  }

  Future<void> _uploadAndSendImage(XFile picked) async {
    if (_isSendingImage) return;
    setState(() => _isSendingImage = true);
    late final ChatMessage localMsg;
    try {
      final bytes = await picked.readAsBytes();
      if (!mounted) return;

      localMsg = ChatMessage.image(
        senderId: widget.currentUserId,
        receiverId: widget.otherUserId,
        roomId: _chatService.getRoomId(widget.currentUserId, widget.otherUserId),
        fileId: '',
        localPath: picked.path,
      ).copyWith(isPending: true);

      setState(() {
        _messages.insert(0, localMsg);
        _userScrolledAway = false;
      });
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );

      final fileId = await _chatService.uploadChatImage(
        bytes,
        filename: picked.name.isNotEmpty
            ? picked.name
            : 'chat_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      if (!mounted) return;
      final result = await _chatService.sendMessage(
        senderId: widget.currentUserId,
        receiverId: widget.otherUserId,
        content: '',
        clientMessageId: localMsg.id,
        fileId: fileId,
      );
      if (!mounted) return;
      final idx = _messages.indexWhere((m) => m.id == localMsg.id);
      if (result.isFailed) {
        if (idx >= 0) {
          setState(() {
            _messages[idx] = _messages[idx].copyWith(
              isPending: false,
              isFailed: true,
              riskLevel: result.riskLevel,
              riskDelivery: result.riskDelivery,
            );
          });
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('圖片因安全考量未送出')),
        );
        return;
      }
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(isPending: false);
        });
      }
    } catch (e) {
      debugPrint('Failed to send image: $e');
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('圖片送不出去：$e')),
      );
    } finally {
      if (mounted) setState(() => _isSendingImage = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDrift = DreamyColors.isEtherealDrift(context);
    final topPadding = MediaQuery.of(context).padding.top;
    final headerContentHeight = isDrift ? 52.0 : 64.0;
    final totalHeaderHeight = topPadding + headerContentHeight;

    final headerContent = Container(
      decoration: BoxDecoration(
        color: DreamyColors.isLight(context)
            ? Colors.white.withValues(alpha: kIsWeb ? 0.95 : 0.85)
            : DreamyColors.surface2(context).withValues(alpha: kIsWeb ? 0.92 : 0.75),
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
          height: headerContentHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: _buildAppBarContent(context),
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
                  : NotificationListener<ScrollNotification>(
                      onNotification: _onScrollNotification,
                      child: ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: isDrift ? 10 : 20,
                        ),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          final msg = _messages[index];
                          final isMe = msg.senderId == widget.currentUserId;
                          final bool? isNextSameSender = index > 0
                              ? (_messages[index - 1].senderId == msg.senderId)
                              : null;
                          return _buildChatBubble(
                            msg,
                            isMe,
                            isNextSameSender: isNextSameSender,
                            key: ValueKey(msg.id),
                          );
                        },
                      ),
                    ),
            ),
            _buildBottomInputArea(),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeInOut,
              child: _showImagePicker
                  ? Container(
                      decoration: BoxDecoration(
                        color: DreamyColors.surface(context),
                        border: Border(
                          top: BorderSide(
                            color: DreamyColors.border(context).withValues(alpha: 0.5),
                            width: 0.5,
                          ),
                        ),
                      ),
                      child: ChatImagePickerSheet(
                        onImagePicked: _onImagePickedFromInline,
                        onClose: () {
                          setState(() {
                            _showImagePicker = false;
                          });
                        },
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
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

  void _navigateToOtherUserProfile(BuildContext context) {
    Navigator.push(
      context,
      _dreamRoute(
        PublicProfilePage(
          userId: widget.otherUserId,
          userName: widget.otherUserName,
          userPhotoId: widget.otherUserPhotoId,
        ),
      ),
    );
  }

  void _openOtherUserProfileMenu(BuildContext avatarContext) {
    final RenderBox? box = avatarContext.findRenderObject() as RenderBox?;
    final Offset targetOffset = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final Size targetSize = box?.size ?? const Size(40, 40);

    showAvatarContextMenu(
      context: avatarContext,
      targetOffset: targetOffset,
      targetSize: targetSize,
      userName: widget.otherUserName,
      onViewProfile: () => _navigateToOtherUserProfile(avatarContext),
    );
  }

  Widget _buildAppBarContent(BuildContext context) {
    final isDrift = DreamyColors.isEtherealDrift(context);
    return Row(
      children: [
        IconButton(
          icon: Icon(
            Icons.arrow_back,
            color: DreamyColors.textPrimaryColor(context),
            size: isDrift ? 20 : 24,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _navigateToOtherUserProfile(context),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildAvatar(isDrift ? 32 : 42),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    widget.otherUserName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: DreamyColors.textPrimaryColor(context),
                      fontSize: isDrift ? 16 : 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: '阿月悄悄話',
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _openMediatorPrivateChat,
            child: SizedBox(
              width: isDrift ? 36 : 40,
              height: isDrift ? 36 : 40,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Image.asset(
                    'assets/images/講悄悄話.webp',
                    width: isDrift ? 32 : 36,
                    height: isDrift ? 32 : 36,
                    fit: BoxFit.contain,
                  ),
                  if (_hasMediatorUnread)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Container(
                        width: 8,
                        height: 8,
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
    );
  }

  Widget _buildChatBubble(
    ChatMessage message,
    bool isMe, {
    bool? isNextSameSender,
    Key? key,
  }) {
    final eventType = message.metadata['event_type']?.toString() ?? '';
    if (message.messageType == 'mediator_card' &&
        const {
          'date_coordination_invite',
          'date_coordination_form',
          'date_coordination_success',
          'date_coordination_cancelled',
        }.contains(eventType)) {
      final coordinationId =
          message.metadata['coordination_id']?.toString() ?? message.id;
      return RelationshipDateCoordinationCard(
        key: ValueKey('date-coordination-$coordinationId'),
        currentUserId: widget.currentUserId,
        otherUserId: widget.otherUserId,
        metadata: message.metadata,
        description: message.content,
        onChanged: _loadMessages,
        onOpenCalendar: () => Navigator.push(
          context,
          _dreamRoute(AyueCalendarPage(userId: widget.currentUserId)),
        ),
      );
    }
    final text = message.content;
    final isFailed = message.isFailed;
    final riskLevel = message.riskLevel;
    final isDrift = DreamyColors.isEtherealDrift(context);
    final double bottomMargin = isNextSameSender == true
        ? (isDrift ? 4.0 : 6.0)
        : (isNextSameSender == false
              ? (isDrift ? 14.0 : 22.0)
              : (isDrift ? 6.0 : 10.0));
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
    final isImage = message.media != null && message.messageType == 'image';
    final timeStr = _formatMessageTime(message.timestamp);

    final timeWidget = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Text(
        timeStr,
        style: TextStyle(
          color: DreamyColors.textSubColor(context).withValues(alpha: 0.7),
          fontSize: 11,
          fontWeight: FontWeight.w400,
        ),
      ),
    );

    Widget messageBody;
    if (isImage) {
      messageBody = ChatImageContent(
        media: message.media!,
        caption: text,
        textColor: textColor,
        isPending: message.isPending,
      );
    } else {
      messageBody = Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: isDrift ? 12 : 16,
          vertical: isDrift ? 7 : 12,
        ),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMe ? 18 : 4),
            bottomRight: Radius.circular(isMe ? 4 : 18),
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
        child: message.media != null
            ? ChatGifContent(
                media: message.media!,
                caption: text,
                textColor: textColor,
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: MarkdownMessageText(
                      text: text,
                      color: textColor,
                      fontSize: isDrift ? 15 : 16,
                      height: isDrift ? 1.4 : 1.5,
                      decoration: isFailed
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  if (isFailed) ...[
                    const SizedBox(width: 6),
                    Icon(
                      Icons.error_outline_rounded,
                      size: 14,
                      color: const Color(
                        0xFFE53935,
                      ).withValues(alpha: 0.8),
                    ),
                  ] else if ({
                    'warning',
                    'restricted',
                  }.contains(riskLevel)) ...[
                    const SizedBox(width: 6),
                    Tooltip(
                      message: '已送出；安全系統建議留意互動界線',
                      child: Icon(
                        Icons.shield_outlined,
                        size: 14,
                        color: DreamyColors.textSubColor(context),
                      ),
                    ),
                  ],
                ],
              ),
      );
    }

    return Padding(
      key: key,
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
              Builder(
                builder: (avatarCtx) => GestureDetector(
                  onTap: () => _openOtherUserProfileMenu(avatarCtx),
                  onLongPress: () => _openOtherUserProfileMenu(avatarCtx),
                  child: _buildAvatar(isDrift ? 32 : 40),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ],
          if (isMe) timeWidget,
          Flexible(
            child: messageBody,
          ),
          if (!isMe) timeWidget,
        ],
      ),
    );
  }

  String _formatMessageTime(DateTime dt) {
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  bool _sameMessages(List<ChatMessage> left, List<ChatMessage> right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      final a = left[i];
      final b = right[i];
      if (a.id != b.id ||
          a.content != b.content ||
          a.isPending != b.isPending ||
          a.isFailed != b.isFailed ||
          a.riskLevel != b.riskLevel ||
          a.messageType != b.messageType ||
          a.metadata.toString() != b.metadata.toString() ||
          a.media?.uri != b.media?.uri) {
        return false;
      }
    }
    return true;
  }

  Widget _buildAvatar(double size) {
    if (_otherAvatarFuture == null) {
      return GlowAvatar(
        size: size,
        fallbackIcon: Icons.person,
        useOtterMascot: true,
      );
    }
    return FutureBuilder<List<int>>(
      future: _otherAvatarFuture,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return GlowAvatar(
            size: size,
            image: MemoryImage(Uint8List.fromList(snapshot.data!)),
            useOtterMascot: true,
          );
        }
        return GlowAvatar(
          size: size,
          fallbackIcon: Icons.person,
          useOtterMascot: true,
        );
      },
    );
  }

  Widget _buildBottomInputArea() {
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
              Row(
                children: [
                  IconButton(
                    tooltip: '傳送圖片',
                    onPressed: _isSendingImage ? null : _toggleImagePicker,
                    icon: Icon(
                      _showImagePicker
                          ? Icons.keyboard_hide_outlined
                          : Icons.image_outlined,
                    ),
                    color: _showImagePicker
                        ? DreamyColors.brand(context)
                        : DreamyColors.textSubColor(context),
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      focusNode: _messageFocusNode,
                      onTap: () {
                        if (_showImagePicker) {
                          setState(() {
                            _showImagePicker = false;
                          });
                        }
                      },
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
                        hintText: '傳一點真實的你...',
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
                            isDrift ? 18 : 24,
                          ),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GlowButton(
                    onPressed: _sendMessage,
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
    );
  }

  @override
  void dispose() {
    _realtimeSubscription?.close();
    _pollingTimer?.cancel();
    _mediatorUnreadTimer?.cancel();
    _matchmakingService.dispose();
    _messageController.dispose();
    _messageFocusNode.dispose();
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    super.dispose();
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
}
