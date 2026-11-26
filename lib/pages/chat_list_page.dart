import '../navigation/app_page_route.dart';
import 'package:dating_app/theme/app_typography.dart';
import 'dart:async';
import 'package:appwrite/models.dart' as models;
import '../services/app_data_coordinator.dart';
import '../services/contact_cache_repository.dart';
import '../services/profile_cache_repository.dart';
import '../services/app_session.dart';
import '../widgets/cached_app_image.dart';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/app_voice/app_voice_interaction.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_surface.dart';
import '../services/chat_list_cache.dart';
import '../services/matchmaking_api_service.dart';
import '../services/public_display_name.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import 'ayue_calendar_page.dart';
import 'chat_room_page.dart';
import 'public_profile_page.dart';

class ChatListPage extends StatefulWidget {
  final AuthService? authService;
  final MatchmakingApiService? apiService;
  const ChatListPage({super.key, this.authService, this.apiService});

  @override
  State<ChatListPage> createState() => ChatListPageState();
}

class ChatListPageState extends State<ChatListPage> {
  late final AuthService _authService = widget.authService ?? AuthService();
  late final MatchmakingApiService _matchmakingService =
      widget.apiService ?? MatchmakingApiService();
  final ChatListCacheService _chatListCache = ChatListCacheService();

  bool _isLoading = true;
  List<_ChatListContact> _contacts = [];
  String? _currentUserId;
  String? _loadError;
  bool _refreshing = false;
  DateTime? _lastSuccessfulRefreshAt;
  int _loadGeneration = 0;
  final int _sessionEpoch = AppSession.instance.epoch;
  StreamSubscription<ProfileUpdate>? _profileSubscription;
  StreamSubscription<ContactsUpdate>? _contactsSubscription;
  Timer? _saveTimer;

  bool get _currentSession =>
      mounted && AppSession.instance.epoch == _sessionEpoch;

  /// Public refresh trigger so the parent tab bar can reload the list without
  /// recreating this page (which would re-show the loading spinner).
  void refreshFromParent() {
    if (_refreshing) return;
    final lastRefresh = _lastSuccessfulRefreshAt;
    if (lastRefresh != null &&
        DateTime.now().difference(lastRefresh) < const Duration(seconds: 15)) {
      return;
    }
    unawaited(_refreshFromNetwork(forceContacts: true));
  }

  @override
  void initState() {
    super.initState();
    _profileSubscription = AuthService.profileUpdates.listen((update) {
      if (!_currentSession ||
          update.owner != _currentUserId ||
          update.epoch != _sessionEpoch) {
        return;
      }
      _applyProfile(update.userId, update.document);
    });
    _contactsSubscription = ContactCacheRepository.instance.updates.listen(
      _onContactsUpdate,
    );
    _loadUsers();
  }

  void _onContactsUpdate(ContactsUpdate update) {
    final currentUserId = AppSession.instance.userId;
    if (!mounted ||
        currentUserId == null ||
        update.ownerId != currentUserId ||
        AppSession.instance.epoch != _sessionEpoch) {
      return;
    }
    final generation = ++_loadGeneration;
    final accepted = update.snapshot.userContacts;
    final previous = {for (final item in _contacts) item.id: item};
    _currentUserId = currentUserId;
    setState(() {
      _contacts = accepted
          .map((contact) => _basicContact(contact, previous[contact.id]))
          .toList();
      _isLoading = false;
      _loadError = null;
    });
    _lastSuccessfulRefreshAt = DateTime.now();
    _queueCacheSave();
    unawaited(_enrichContacts(accepted, generation, false));
  }

  Future<void> _loadUsers() async {
    await _showCachedList();
    await _refreshFromNetwork();
  }

  Future<void> _showCachedList() async {
    final userId = AppSession.instance.userId;
    if (userId == null) return;
    final cached = await _chatListCache.load(userId);
    if (cached == null) return;
    if (!_currentSession ||
        AppSession.instance.userId != userId ||
        _contacts.isNotEmpty) {
      return;
    }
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

  Future<void> _refreshFromNetwork({
    bool forceProfiles = false,
    bool forceContacts = false,
  }) async {
    if (_refreshing || !_currentSession) return;
    _refreshing = true;
    final generation = ++_loadGeneration;
    try {
      final currentUser = await _authService.getCurrentUser();
      if (!_currentSession) return;
      if (currentUser == null) {
        setState(() {
          _isLoading = false;
          _loadError = '請先登入，再讀取聊天室。';
        });
        return;
      }
      _currentUserId = currentUser.$id;
      await _chatListCache.saveUserId(currentUser.$id);
      final contacts = widget.apiService == null
          ? (await AppDataCoordinator.instance.loadContacts(
              currentUser.$id,
              fetch: () => _matchmakingService.getContacts(currentUser.$id),
              forceRefresh: forceContacts,
            )).items
          : await _matchmakingService.getContacts(currentUser.$id);
      if (!_currentSession || generation != _loadGeneration) return;
      final accepted = contacts
          .where((contact) => contact.role == 'user')
          .toList();
      final previous = {for (final item in _contacts) item.id: item};
      setState(() {
        _contacts = accepted
            .map((contact) => _basicContact(contact, previous[contact.id]))
            .toList();
        _isLoading = false;
        _loadError = null;
      });
      _lastSuccessfulRefreshAt = DateTime.now();
      _queueCacheSave();
      // Display the authoritative contact list before waiting on optional profiles.
      unawaited(_enrichContacts(accepted, generation, forceProfiles));
    } catch (error) {
      if (_currentSession) {
        setState(() {
          _isLoading = false;
          _loadError = _contacts.isEmpty
              ? '目前無法讀取聊天室，請再試一次。'
              : '更新失敗，暫時顯示上次的聊天室。';
        });
      }
    } finally {
      _refreshing = false;
    }
  }

  _ChatListContact _basicContact(
    MatchContact contact,
    _ChatListContact? previous,
  ) => _ChatListContact(
    id: contact.id,
    name: contactNameForDisplay(
      contact.name,
      cached: previous?.name,
      userId: contact.id,
      nameAvailable: contact.nameAvailable,
    ),
    photoId: previous?.photoId,
    latestMessage: contact.latestMessage.trim().isNotEmpty
        ? contact.latestMessage
        : '目前沒有訊息',
    unread: contact.unread,
    mediatorUnreadCount: contact.mediatorUnreadCount,
  );

  Future<void> _enrichContacts(
    List<MatchContact> contacts,
    int generation,
    bool force,
  ) async {
    var next = 0;
    Future<void> worker() async {
      while (_currentSession &&
          generation == _loadGeneration &&
          next < contacts.length) {
        final contact = contacts[next++];
        try {
          final profile = await _authService
              .getUserProfile(contact.id, forceRefresh: force)
              .timeout(const Duration(seconds: 10));
          if (!_currentSession || generation != _loadGeneration) return;
          _applyProfile(contact.id, profile);
        } catch (_) {
          /* Contact name and cached avatar remain usable. */
        }
      }
    }

    await Future.wait(
      List.generate(contacts.length.clamp(0, 4), (_) => worker()),
    );
  }

  void _applyProfile(String id, models.Document profile) {
    final index = _contacts.indexWhere((item) => item.id == id);
    if (index < 0 || !_currentSession) return;
    final previous = _contacts[index];
    final name = profile.data['name']?.toString().trim();
    final photoId = profile.data['photo_id']?.toString();
    final nextName = contactNameForDisplay(
      name,
      cached: previous.name,
      userId: id,
    );
    final nextPhoto = photoId?.isNotEmpty == true ? photoId : null;
    if (nextName == previous.name && nextPhoto == previous.photoId) return;
    setState(() {
      _contacts[index] = _ChatListContact(
        id: id,
        name: nextName,
        photoId: nextPhoto,
        latestMessage: previous.latestMessage,
        unread: previous.unread,
        mediatorUnreadCount: previous.mediatorUnreadCount,
      );
    });
    _queueCacheSave();
  }

  void _queueCacheSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 200), () {
      final owner = _currentUserId;
      if (!_currentSession ||
          owner == null ||
          AppSession.instance.userId != owner) {
        return;
      }
      unawaited(
        _chatListCache.save(
          owner,
          _contacts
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
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final page = DreamyColors.isEtherealDrift(context)
        ? _buildDrift(context)
        : _buildClassic(context);
    final userId = _currentUserId ?? AppSession.instance.userId;
    if (userId == null) return page;
    return AppVoiceSurface(
      ownerId: userId,
      scope: 'chat_list',
      ready: !_isLoading,
      actions: const <String>[
        'contacts.query',
        'chat.open',
        'chat.request_send',
        'ayue.private_open',
        'ayue.private_query',
        'safety.block_user',
        'ui.target.select',
      ],
      targets: <AppVoiceTarget>[
        for (final contact in _contacts)
          AppVoiceTarget(
            key: contact.id,
            kind: 'contact',
            label: contact.name,
            localId: contact.id,
            actions: const <String>[
              'chat.open',
              'chat.request_send',
              'ayue.private_open',
              'ayue.private_query',
              'safety.block_user',
              'ui.target.select',
            ],
          ),
      ],
      screenContent: <String, dynamic>{
        'kind': 'chat_list',
        'content_permission': 'chat_list',
        'title': '聊天',
        'item_count': _contacts.length,
        'items': <Map<String, dynamic>>[
          for (final contact in _contacts.take(20))
            <String, dynamic>{
              'title': contact.name,
              'status': contact.unread ? '有未讀訊息' : '已讀',
            },
        ],
      },
      child: page,
    );
  }

  Widget _buildClassic(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          bottom: false,
          child: _isLoading
              ? const Center(child: TypingIndicator(label: '正在讀取同頻聊天室'))
              : _contacts.isEmpty && _loadError != null
              ? _buildErrorView(context)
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
                      child: AppVoiceTargetAnchor(
                        targetKey: contact.id,
                        additionalAnchorIds: <String>[
                          'voice.chat.contact.${contact.id}',
                        ],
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
              : _contacts.isEmpty && _loadError != null
              ? _buildErrorView(context)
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
                                fontSize: AppFontSize.large,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '當有人和你的頻率對上，聊天室會在這裡亮起來。',
                              style: TextStyle(
                                color: DreamyColors.textSubColor(context),
                                fontSize: AppFontSize.medium,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : CustomScrollView(
                  physics: const ClampingScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        kDriftContainerPaddingMobile,
                        16,
                        kDriftContainerPaddingMobile,
                        14,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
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
                                      fontSize: AppFontSize.small,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.05,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  SizedBox(
                                    height:
                                        54 +
                                        MediaQuery.textScalerOf(
                                              context,
                                            ).scale(AppFontSize.small) *
                                            1.6,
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
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        kDriftContainerPaddingMobile,
                        0,
                        kDriftContainerPaddingMobile,
                        108,
                      ),
                      sliver: DecoratedSliver(
                        decoration: BoxDecoration(
                          color: OtterTokens.of(context).surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(kDriftRadiusLg),
                          border: Border.all(
                            color: OtterTokens.of(
                              context,
                            ).outlineVariant.withValues(alpha: 0.5),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: OtterTokens.of(context).warmShadow,
                              blurRadius: 30,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        sliver: SliverPadding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 2,
                          ),
                          sliver: SliverList.builder(
                            itemCount: _contacts.length,
                            itemBuilder: (context, index) => Column(
                              children: [
                                _buildDriftMessageRow(_contacts[index]),
                                if (index < _contacts.length - 1)
                                  Container(
                                    height: 1,
                                    margin: const EdgeInsets.only(left: 54),
                                    color: DreamyColors.surface2(
                                      context,
                                    ).withValues(alpha: 0.6),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildHeaderRow(BuildContext context) {
    return Column(
      children: [
        if (_loadError != null && _contacts.isNotEmpty) _buildErrorNotice(),
        SizedBox(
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
                    fontSize: AppFontSize.large,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: AppVoiceInteractionAnchor(
                    anchorIds: const <String>['voice.chat.calendar'],
                    child: IconButton(
                      tooltip: '阿月行事曆',
                      onPressed: _currentUserId == null ? null : _openCalendar,
                      icon: const Icon(Icons.calendar_month_outlined),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildErrorNotice() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(_loadError ?? '', key: const ValueKey('chat-list-error')),
        ),
        TextButton(
          onPressed: () => _refreshFromNetwork(forceProfiles: true),
          child: const Text('重試'),
        ),
      ],
    ),
  );

  Widget _buildErrorView(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 76, 20, 108),
    children: [
      _buildHeaderRow(context),
      const SizedBox(height: 48),
      _buildErrorNotice(),
    ],
  );

  void _openCalendar() {
    final userId = _currentUserId;
    if (userId == null) return;
    Navigator.push(context, _dreamRoute(AyueCalendarPage(userId: userId)));
  }

  Widget _buildDriftMatchAvatar(_ChatListContact contact) {
    return AppVoiceTargetAnchor(
      targetKey: contact.id,
      additionalAnchorIds: <String>['voice.chat.contact.${contact.id}'],
      child: Builder(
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
                  child: ClipOval(
                    child: _driftAvatarImage(contact.photoId, 46),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  contact.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    fontSize: AppFontSize.small,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.05,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Uniform tile width for the recent-matches strip: every entry shares the
  /// widest name's width, clamped to [56, 80]. Over-long names ellipsize.
  double get _matchTileWidth {
    const nameStyle = TextStyle(
      fontSize: AppFontSize.small,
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
    return AppVoiceTargetAnchor(
      targetKey: contact.id,
      additionalAnchorIds: <String>['voice.chat.contact.${contact.id}'],
      child: InkWell(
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
                        Expanded(
                          child: Text(
                            contact.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: DreamyColors.textPrimaryColor(context),
                              fontSize: AppFontSize.medium,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (contact.unread) ...[
                          const SizedBox(width: 8),
                          Text(
                            '未讀',
                            style: TextStyle(
                              color: DreamyColors.brand(context),
                              fontSize: AppFontSize.small,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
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
                        fontSize: AppFontSize.medium,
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
      ),
    );
  }

  Widget _driftAvatarImage(String? photoId, double size) {
    if (photoId == null || photoId.isEmpty) {
      return Image.asset(
        'assets/images/navbar_profile.webp',
        fit: BoxFit.cover,
        width: size,
        height: size,
      );
    }
    return CachedAppImage(
      id: photoId,
      fit: BoxFit.cover,
      width: size,
      height: size,
    );
  }

  Route<T> _dreamRoute<T>(Widget page) {
    return AppPageRoute<T>(builder: (_) => page);
  }

  Widget _buildAvatar(String? photoId) {
    if (photoId == null || photoId.isEmpty) {
      return const GlowAvatar(
        size: 56,
        fallbackIcon: Icons.person,
        useOtterMascot: true,
      );
    }
    return GlowAvatar(
      size: 56,
      image: AppImageProvider(photoId),
      useOtterMascot: true,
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
    _loadGeneration++;
    _saveTimer?.cancel();
    _profileSubscription?.cancel();
    _contactsSubscription?.cancel();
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
