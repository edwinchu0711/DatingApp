import 'package:dating_app/theme/app_typography.dart';
import '../widgets/cached_app_image.dart';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_surface.dart';
import '../services/chat_service.dart';
import '../widgets/custom_widgets.dart';

class BlockedUsersPage extends StatefulWidget {
  final String userId;

  const BlockedUsersPage({super.key, required this.userId});

  @override
  State<BlockedUsersPage> createState() => _BlockedUsersPageState();
}

class _BlockedUserView {
  final String id;
  final String name;
  final String? photoId;

  const _BlockedUserView({required this.id, required this.name, this.photoId});
}

class _BlockedUsersPageState extends State<BlockedUsersPage> {
  final ChatService _chatService = ChatService();
  final AuthService _authService = AuthService();
  List<_BlockedUserView> _users = const <_BlockedUserView>[];
  final Set<String> _unblockingIds = <String>{};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final ids = await _chatService.getBlockedUserIds(widget.userId);
      final users = await Future.wait(
        ids.map((id) async {
          try {
            final profile = await _authService.getUserProfile(id);
            final name = profile.data['name']?.toString().trim() ?? '';
            final photoId = profile.data['photo_id']?.toString().trim() ?? '';
            return _BlockedUserView(
              id: id,
              name: name.isEmpty ? '使用者' : name,
              photoId: photoId.isEmpty ? null : photoId,
            );
          } catch (_) {
            return _BlockedUserView(id: id, name: '使用者');
          }
        }),
      );
      if (!mounted) return;
      setState(() {
        _users = users;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '目前無法載入已封鎖使用者。';
      });
    }
  }

  Future<void> _unblock(_BlockedUserView user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('解除封鎖？'),
        content: Text('解除後，${user.name} 可能重新出現在聯絡人與配對中。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('解除封鎖'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _unblockingIds.add(user.id));
    try {
      await _chatService.unblockUser(
        blockerId: widget.userId,
        blockedId: user.id,
      );
      if (!mounted) return;
      setState(() {
        _users = _users.where((item) => item.id != user.id).toList();
        _unblockingIds.remove(user.id);
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已解除封鎖')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _unblockingIds.remove(user.id));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('解除封鎖失敗，請稍後再試。')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppVoiceSurface(
      ownerId: widget.userId,
      scope: 'blocked_users',
      ready: !_loading && _error == null,
      actions: const <String>[
        'safety.blocked_users_query',
        'safety.unblock_user',
        'ui.target.select',
      ],
      targets: <AppVoiceTarget>[
        for (final user in _users)
          AppVoiceTarget(
            key: user.id,
            kind: 'blocked_user',
            label: user.name,
            localId: user.id,
            actions: const <String>['safety.unblock_user', 'ui.target.select'],
          ),
      ],
      screenContent: <String, dynamic>{
        'kind': 'blocked_users',
        'content_permission': 'safety_actions',
        'title': '封鎖名單',
        'item_count': _users.length,
        'items': <Map<String, dynamic>>[
          for (final user in _users)
            <String, dynamic>{'title': user.name, 'status': '已封鎖'},
        ],
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('安全與隱私')),
        body: RefreshIndicator(onRefresh: _load, child: _buildBody(context)),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return ListView(
        physics: AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 220),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }
    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 120),
          Icon(
            Icons.error_outline_rounded,
            size: 42,
            color: DreamyColors.textSubColor(context),
          ),
          const SizedBox(height: 12),
          Center(child: Text(_error!)),
          const SizedBox(height: 12),
          Center(
            child: OutlinedButton(onPressed: _load, child: const Text('重試')),
          ),
        ],
      );
    }
    if (_users.isEmpty) {
      return ListView(
        physics: AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: const [
          SizedBox(height: 120),
          Icon(Icons.verified_user_outlined, size: 48),
          SizedBox(height: 12),
          Center(child: Text('目前沒有已封鎖使用者')),
        ],
      );
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: _users.length + 1,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        if (index == 0) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(4, 8, 4, 16),
            child: Text(
              '已封鎖使用者',
              style: TextStyle(
                fontSize: AppFontSize.large,
                fontWeight: FontWeight.w700,
              ),
            ),
          );
        }
        final user = _users[index - 1];
        final busy = _unblockingIds.contains(user.id);
        return AppVoiceTargetAnchor(
          targetKey: user.id,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 6,
            ),
            leading: _BlockedUserAvatar(
              photoId: user.photoId,
              authService: _authService,
            ),
            title: Text(user.name),
            subtitle: const Text('已封鎖'),
            trailing: TextButton(
              onPressed: busy ? null : () => _unblock(user),
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('解除封鎖'),
            ),
          ),
        );
      },
    );
  }
}

class _BlockedUserAvatar extends StatelessWidget {
  final String? photoId;
  final AuthService authService;

  const _BlockedUserAvatar({required this.photoId, required this.authService});

  @override
  Widget build(BuildContext context) {
    final id = photoId;
    if (id == null) return const CircleAvatar(child: Icon(Icons.person));
    return CircleAvatar(
      backgroundImage: const AssetImage(GlowAvatar.kDefaultUserAvatarAsset),
      foregroundImage: AppImageProvider(id),
      onForegroundImageError: (_, _) {},
    );
  }
}
