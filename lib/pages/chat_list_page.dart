import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/chat_service.dart';
import '../services/matchmaking_api_service.dart';
import '../widgets/custom_widgets.dart';
import 'chat_room_page.dart';

class ChatListPage extends StatefulWidget {
  const ChatListPage({super.key});

  @override
  State<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends State<ChatListPage> {
  final ChatService _chatService = ChatService();
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();

  bool _isLoading = true;
  List<_ChatListContact> _contacts = [];
  String? _currentUserId;
  final Map<String, Future<List<int>>> _avatarCache = {};

  Future<List<int>> _getAvatar(String photoId) {
    return _avatarCache.putIfAbsent(
      photoId,
      () => _authService.getProfilePhotoBytes(photoId),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    try {
      final currentUser = await _authService.getCurrentUser();
      if (currentUser == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _currentUserId = currentUser.$id;
      final contacts = await _matchmakingService.getContacts(currentUser.$id);
      final acceptedContacts = contacts
          .where((contact) => contact.role == 'user')
          .toList();
      final items = await Future.wait(
        acceptedContacts.map((contact) => _buildChatListContact(contact)),
      );
      if (mounted) {
        setState(() {
          _contacts = items;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Failed to load users for chat: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<_ChatListContact> _buildChatListContact(MatchContact contact) async {
    final currentUserId = _currentUserId!;
    var name = contact.name.isNotEmpty ? contact.name : contact.id;
    String? photoId;

    try {
      final profile = await _authService.getUserProfile(contact.id);
      final profileName = profile.data['name']?.toString();
      final profilePhotoId = profile.data['photo_id']?.toString();
      if (profileName != null && profileName.isNotEmpty) name = profileName;
      if (profilePhotoId != null && profilePhotoId.isNotEmpty) {
        photoId = profilePhotoId;
      }
    } catch (_) {
      // Seed users can live only in the matching backend.
    }

    final messages = await _chatService.getMessages(
      currentUserId: currentUserId,
      contactId: contact.id,
    );
    final latestMessage = messages.isNotEmpty
        ? messages.first.content
        : (contact.context.isNotEmpty ? contact.context : '你們已經對上頻率，開場不用太完美。');

    return _ChatListContact(
      id: contact.id,
      name: name.trim().isNotEmpty ? name.trim() : contact.id,
      photoId: photoId,
      latestMessage: latestMessage,
      unread: false,
      mediatorUnreadCount: contact.mediatorUnreadCount,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _loadUsers,
            color: DreamyColors.brand(context),
            backgroundColor: DreamyColors.surface2(context),
            child: _isLoading
                ? const Center(child: TypingIndicator(label: '正在讀取同頻聊天室'))
                : _contacts.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 76, 16, 108),
                    children: [
                      SizedBox(
                        height: MediaQuery.of(context).size.height * 0.58,
                        child: DreamyEmptyState(
                          icon: Icons.chat_bubble_outline,
                          title: '還沒有開始深夜對話',
                          message: '當有人和你的頻率對上，聊天室會在這裡亮起來。',
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 76, 16, 108),
                    itemCount: _contacts.length,
                    itemBuilder: (context, index) {
                      final contact = _contacts[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: GlassCard(
                          radius: 24,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          onTap: () async {
                            if (_currentUserId == null) return;
                            await Navigator.push(
                              context,
                              _dreamRoute(
                                ChatRoomPage(
                                  currentUserId: _currentUserId!,
                                  otherUserId: contact.id,
                                  otherUserName: contact.name,
                                  otherUserPhotoId: contact.photoId,
                                  mediatorUnreadCount:
                                      contact.mediatorUnreadCount,
                                ),
                              ),
                            );
                            await _loadUsers();
                          },
                          child: Row(
                            children: [
                              _buildAvatar(contact.photoId),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      contact.name,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      contact.latestMessage,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: DreamyColors.textSubColor(
                                          context,
                                        ).withValues(alpha: 0.8),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (contact.unread)
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: DreamyColors.brand(context),
                                  ),
                                )
                              else
                                Icon(
                                  Icons.chevron_right,
                                  color: DreamyColors.textSubColor(context),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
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

  Widget _buildAvatar(String? photoId) {
    if (photoId == null || photoId.isEmpty) {
      return const GlowAvatar(size: 56, fallbackIcon: Icons.person);
    }
    return FutureBuilder<List<int>>(
      future: _getAvatar(photoId),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return GlowAvatar(
            size: 56,
            image: MemoryImage(Uint8List.fromList(snapshot.data!)),
          );
        }
        return const GlowAvatar(size: 56, fallbackIcon: Icons.person);
      },
    );
  }

  @override
  void dispose() {
    _matchmakingService.dispose();
    super.dispose();
  }
}

class _ChatListContact {
  final String id;
  final String name;
  final String? photoId;
  final String latestMessage;
  final bool unread;
  final int mediatorUnreadCount;

  const _ChatListContact({
    required this.id,
    required this.name,
    required this.photoId,
    required this.latestMessage,
    required this.unread,
    required this.mediatorUnreadCount,
  });
}
