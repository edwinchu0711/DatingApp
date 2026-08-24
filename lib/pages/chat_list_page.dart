import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/appwrite_config.dart';
import '../services/chat_image_cache.dart';
import '../services/chat_list_cache.dart';
import '../services/matchmaking_api_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import 'ayue_calendar_page.dart';
import 'chat_room_page.dart';
import 'public_profile_page.dart';

class ChatListPage extends StatefulWidget {
  const ChatListPage({super.key});

  @override
  State<ChatListPage> createState() => ChatListPageState();
}

class ChatListPageState extends State<ChatListPage> {
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();
  final ChatListCacheService _chatListCache = ChatListCacheService();

  bool _isLoading = true;
  List<_ChatListContact> _contacts = [];
  String? _currentUserId;
  final Map<String, Future<List<int>>> _avatarCache = {};

  /// Public refresh trigger so the parent tab bar can reload the list without
  /// recreating this page (which would re-show the loading spinner).
  void refreshFromParent() {
    if (_isLoading) return;
    _refreshFromNetwork();
  }

  Future<List<int>> _getAvatar(String photoId) {
    return _avatarCache.putIfAbsent(
      photoId,
      () => ChatImageCacheService().getImageBytes(
        photoId,
        bucketId: AppwriteConfig.bucketId,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    await _showCachedList();
    await _refreshFromNetwork();
  }

  Future<void> _showCachedList() async {
    final userId = await _chatListCache.loadUserId();
    if (userId == null) return;
    final cached = await _chatListCache.load(userId);
    if (cached == null) return;
    if (!mounted || _contacts.isNotEmpty) return;
    setState(() {
      _currentUserId = userId;
      _contacts = cached
          .map(
            (c) => _ChatListContact(
              id: c.id,
              name: c.name,
              photoId: c.photoId,
              latestMessage: c.latestMessage,
              unread: c.unread,
              mediatorUnreadCount: c.mediatorUnreadCount,
            ),
          )
          .toList();
      _isLoading = false;
    });
  }

  Future<void> _refreshFromNetwork() async {
    try {
      final currentUser = await _authService.getCurrentUser();
      if (currentUser == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _currentUserId = currentUser.$id;
      await _chatListCache.saveUserId(currentUser.$id);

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
      await _chatListCache.save(
        currentUser.$id,
        items
            .map(
              (c) => CachedChatContact(
                id: c.id,
                name: c.name,
                photoId: c.photoId,
                latestMessage: c.latestMessage,
                unread: c.unread,
                mediatorUnreadCount: c.mediatorUnreadCount,
              ),
            )
            .toList(),
      );
    } catch (e) {
      debugPrint('Failed to load users for chat: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<_ChatListContact> _buildChatListContact(MatchContact contact) async {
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

    final latestMessage = contact.latestMessage.isNotEmpty
        ? contact.latestMessage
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
    if (DreamyColors.isEtherealDrift(context)) return _buildDrift(context);
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          bottom: false,
          child: _isLoading
              ? const Center(child: TypingIndicator(label: '正在讀取同頻聊天室'))
              : _contacts.isEmpty
              ? ListView(
                  physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 76, 16, 108),
                  children: [
                    _buildHeaderRow(context),
                    const SizedBox(height: 14),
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
                  physics: const ClampingScrollPhysics(),
                  itemCount: _contacts.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _buildHeaderRow(context),
                      );
                    }
                    final contact = _contacts[index - 1];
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
                            Builder(
                              builder: (avatarCtx) => GestureDetector(
                                onLongPress: () =>
                                    _showProfileMenu(avatarCtx, contact),
                                child: _buildAvatar(contact.photoId),
                              ),
                            ),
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
    );
  }

  Widget _buildDrift(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          bottom: false,
          child: _isLoading
              ? const Center(child: TypingIndicator(label: '正在讀取同頻聊天室'))
              : _contacts.isEmpty
              ? ListView(
                  physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    kDriftContainerPaddingMobile,
                    16,
                    kDriftContainerPaddingMobile,
                    108,
                  ),
                  children: [
                    _buildHeaderRow(context),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: MediaQuery.of(context).size.height * 0.58,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.chat_bubble_outline,
                              size: 64,
                              color: DreamyColors.brand(context),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              '還沒有開始深夜對話',
                              style: TextStyle(
                                color: DreamyColors.textPrimaryColor(context),
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '當有人和你的頻率對上，聊天室會在這裡亮起來。',
                              style: TextStyle(
                                color: DreamyColors.textSubColor(context),
                                fontSize: 16,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : ListView(
                  physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    kDriftContainerPaddingMobile,
                    16,
                    kDriftContainerPaddingMobile,
                    108,
                  ),
                    children: [
                      _buildHeaderRow(context),
                      const SizedBox(height: 14),
                      // Recent matches strip in a tonal card.
                      DriftCard(
                        radius: kDriftRadiusLg,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '最近配對',
                              style: TextStyle(
                                color: DreamyColors.textSubColor(context),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.05,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 70,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: _contacts.length,
                                separatorBuilder: (context, index) =>
                                    const SizedBox(width: 12),
                                itemBuilder: (context, index) {
                                  final contact = _contacts[index];
                                  return _buildDriftMatchAvatar(contact);
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Messages list inside a tonal card, with 1px dividers.
                      DriftCard(
                        radius: kDriftRadiusLg,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 2,
                        ),
                        child: Column(
                          children: _contacts.asMap().entries.expand((entry) {
                            final contact = entry.value;
                            final isLast = entry.key == _contacts.length - 1;
                            return [
                              _buildDriftMessageRow(contact),
                              if (!isLast)
                                Container(
                                  height: 1,
                                  margin: const EdgeInsets.only(left: 54),
                                  color: DreamyColors.surface2(
                                    context,
                                  ).withValues(alpha: 0.6),
                                ),
                            ];
                          }).toList(),
                        ),
                      ),
                    ],
                   ),
         ),
       ),
     );
  }

  Widget _buildHeaderRow(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ShaderMask(
            shaderCallback: (bounds) => LinearGradient(
              colors: [
                DreamyColors.brand(context),
                DreamyColors.tertiary(context),
              ],
            ).createShader(bounds),
            child: const Text(
              '聊天',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
              ),
            ),
          ),
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: '阿月行事曆',
                onPressed: _currentUserId == null ? null : _openCalendar,
                icon: const Icon(Icons.calendar_month_outlined),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openCalendar() {
    final userId = _currentUserId;
    if (userId == null) return;
    Navigator.push(context, _dreamRoute(AyueCalendarPage(userId: userId)));
  }

  Widget _buildDriftMatchAvatar(_ChatListContact contact) {
    return Builder(
      builder: (avatarCtx) => GestureDetector(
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
                mediatorUnreadCount: contact.mediatorUnreadCount,
              ),
            ),
          );
          await _loadUsers();
        },
        onLongPress: () => _showProfileMenu(avatarCtx, contact),
        child: SizedBox(
          width: _matchTileWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: DreamyColors.bubbleUser(context),
                    width: 1.5,
                  ),
                ),
                child: ClipOval(child: _driftAvatarImage(contact.photoId, 46)),
              ),
              const SizedBox(height: 4),
              Text(
                contact.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: DreamyColors.textPrimaryColor(context),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.05,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Uniform tile width for the recent-matches strip: every entry shares the
  /// widest name's width, clamped to [56, 80]. Over-long names ellipsize.
  double get _matchTileWidth {
    const nameStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.05,
    );
    var widest = 0.0;
    for (final contact in _contacts) {
      final painter = TextPainter(
        text: TextSpan(text: contact.name, style: nameStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      if (painter.width > widest) widest = painter.width;
    }
    return widest.clamp(56.0, 80.0);
  }

  Widget _buildDriftMessageRow(_ChatListContact contact) {
    return InkWell(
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
              mediatorUnreadCount: contact.mediatorUnreadCount,
            ),
          ),
        );
        await _loadUsers();
      },
      borderRadius: BorderRadius.circular(kDriftRadiusDefault),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Builder(
              builder: (avatarCtx) => GestureDetector(
                onLongPress: () => _showProfileMenu(avatarCtx, contact),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: ClipOval(
                    child: _driftAvatarImage(contact.photoId, 40),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        contact.name,
                        style: TextStyle(
                          color: DreamyColors.textPrimaryColor(context),
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        contact.unread ? '12:05' : '昨天',
                        style: TextStyle(
                          color: contact.unread
                              ? DreamyColors.brand(context)
                              : DreamyColors.textSubColor(context),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.05,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    contact.latestMessage,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: contact.unread
                          ? DreamyColors.textPrimaryColor(context)
                          : DreamyColors.textSubColor(context),
                      fontSize: 13,
                      fontWeight: contact.unread
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            if (contact.unread) ...[
              const SizedBox(width: 8),
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: kDriftPrimary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _driftAvatarImage(String? photoId, double size) {
    if (photoId == null || photoId.isEmpty) {
      return Image.asset(
        'assets/images/NavBar 使用者主頁.webp',
        fit: BoxFit.cover,
        width: size,
        height: size,
      );
    }
    return FutureBuilder<List<int>>(
      future: _getAvatar(photoId),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return Image.memory(
            Uint8List.fromList(snapshot.data!),
            fit: BoxFit.cover,
            width: size,
            height: size,
          );
        }
        return Image.asset(
          'assets/images/NavBar 使用者主頁.webp',
          fit: BoxFit.cover,
          width: size,
          height: size,
        );
      },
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
      return const GlowAvatar(
        size: 56,
        fallbackIcon: Icons.person,
        useOtterMascot: true,
      );
    }
    return FutureBuilder<List<int>>(
      future: _getAvatar(photoId),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return GlowAvatar(
            size: 56,
            image: MemoryImage(Uint8List.fromList(snapshot.data!)),
            useOtterMascot: true,
          );
        }
        return const GlowAvatar(
          size: 56,
          fallbackIcon: Icons.person,
          useOtterMascot: true,
        );
      },
    );
  }

  void _showProfileMenu(BuildContext avatarContext, _ChatListContact contact) {
    final RenderBox? box = avatarContext.findRenderObject() as RenderBox?;
    final Offset targetOffset = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final Size targetSize = box?.size ?? const Size(44, 44);

    showAvatarContextMenu(
      context: avatarContext,
      targetOffset: targetOffset,
      targetSize: targetSize,
      userName: contact.name,
      onViewProfile: () {
        Navigator.push(
          avatarContext,
          _dreamRoute(
            PublicProfilePage(
              userId: contact.id,
              userName: contact.name,
              userPhotoId: contact.photoId,
            ),
          ),
        );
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
