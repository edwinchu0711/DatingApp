import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:typed_data';
import '../services/auth_service.dart';
import '../services/chat_service.dart';
import '../theme/app_theme.dart';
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
  
  bool _isLoading = true;
  List<dynamic> _users = [];
  String? _currentUserId;
  final Map<String, Future<List<int>>> _avatarCache = {};

  Future<List<int>> _getAvatar(String photoId) {
    if (!_avatarCache.containsKey(photoId)) {
      _avatarCache[photoId] = _authService.getProfilePhotoBytes(photoId);
    }
    return _avatarCache[photoId]!;
  }

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    try {
      final currentUser = await _authService.getCurrentUser();
      if (currentUser != null) {
        _currentUserId = currentUser.$id;
        final users = await _chatService.getUsers(currentUser.$id);
        if (mounted) {
          setState(() {
            _users = users;
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      print('❌ Failed to load users for chat: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final themeProvider = Provider.of<ThemeProvider>(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text('聊天', style: TextStyle(color: colorScheme.primary, fontWeight: FontWeight.bold)),
        elevation: 0,
        backgroundColor: Colors.transparent,
      ),
      body: Stack(
        children: [
          GradientBackground(
            colors: themeProvider.config.gradientColors,
            child: const SizedBox.expand(),
          ),
          DecorativeBackground(
            primaryColor: colorScheme.primary,
            secondaryColor: colorScheme.secondary,
          ),
          SafeArea(
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: colorScheme.primary))
                : _users.isEmpty
                    ? Center(
                        child: Text(
                          '目前沒有使用者可以聊天...',
                          style: TextStyle(color: colorScheme.outline, fontSize: 16),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        itemCount: _users.length,
                        itemBuilder: (context, index) {
                          final user = _users[index];
                          final photoId = user.data['photo_id'];
                          final name = user.data['name'] ?? '未命名';
                          
                          return Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            elevation: 4,
                            shadowColor: colorScheme.primary.withOpacity(0.1),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              leading: Container(
                                width: 56,
                                height: 56,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: colorScheme.primaryContainer,
                                  border: Border.all(color: colorScheme.primary.withOpacity(0.2), width: 2),
                                ),
                                child: ClipOval(
                                  child: photoId != null && photoId.toString().isNotEmpty
                                      ? FutureBuilder<List<int>>(
                                          future: _getAvatar(photoId.toString()),
                                          builder: (context, snapshot) {
                                            if (snapshot.connectionState == ConnectionState.waiting) {
                                              return const Center(
                                                child: SizedBox(
                                                  width: 20, height: 20, 
                                                  child: CircularProgressIndicator(strokeWidth: 2),
                                                )
                                              );
                                            }
                                            if (snapshot.hasError || !snapshot.hasData) {
                                              return Icon(Icons.person, color: colorScheme.primary);
                                            }
                                            return Image.memory(
                                              Uint8List.fromList(snapshot.data!),
                                              fit: BoxFit.cover,
                                            );
                                          },
                                        )
                                      : Icon(Icons.person, color: colorScheme.primary),
                                ),
                              ),
                              title: Text(
                                name,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                '點擊開始聊天',
                                style: TextStyle(color: colorScheme.outline),
                              ),
                              trailing: Icon(Icons.chevron_right, color: colorScheme.primary.withOpacity(0.5)),
                              onTap: () {
                                if (_currentUserId != null) {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => ChatRoomPage(
                                        currentUserId: _currentUserId!,
                                        otherUserId: user.$id,
                                        otherUserName: name,
                                        otherUserPhotoId: photoId,
                                      ),
                                    ),
                                  );
                                }
                              },
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
