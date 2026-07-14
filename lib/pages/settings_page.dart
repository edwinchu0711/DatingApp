import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../services/matchmaking_api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/custom_widgets.dart';
import 'login_page.dart';

const List<String> _taiwanCities = [
  '台北市',
  '新北市',
  '桃園市',
  '台中市',
  '台南市',
  '高雄市',
  '基隆市',
  '新竹市',
  '嘉義市',
  '新竹縣',
  '苗栗縣',
  '彰化縣',
  '南投縣',
  '雲林縣',
  '嘉義縣',
  '屏東縣',
  '宜蘭縣',
  '花蓮縣',
  '台東縣',
  '澎湖縣',
  '金門縣',
  '連江縣',
];

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();

  bool _isLoading = true;
  bool _isSavingFrequency = false;
  Map<String, dynamic>? _userData;
  String? _userId;
  String _proactiveFrequency = 'none';

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    try {
      final user = await _authService.getCurrentUser();
      if (user == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _userId = user.$id;

      final profile = await _authService.getUserProfile(user.$id);
      var proactiveFrequency = 'none';
      try {
        final analysis = await _matchmakingService.getMatchingAnalysis(
          user.$id,
        );
        proactiveFrequency = analysis.proactiveFrequency;
      } catch (_) {
        proactiveFrequency = 'none';
      }
      if (mounted) {
        setState(() {
          _userData = profile.data;
          _proactiveFrequency = _normalizeFrequency(proactiveFrequency);
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String? _getPhotoId() {
    final photoId = _userData?['photo_id'];
    if (photoId == null || photoId.toString().isEmpty) return null;
    return photoId.toString();
  }

  Future<void> _logout() async {
    await _authService.logout();
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const LoginPage()),
        (route) => false,
      );
    }
  }

  String _normalizeFrequency(String value) {
    const allowed = {'none', '60', '600', '86400'};
    return allowed.contains(value) ? value : 'none';
  }

  Future<void> _updateProactiveFrequency(String value) async {
    final userId = _userId;
    if (userId == null || _isSavingFrequency) return;
    setState(() {
      _proactiveFrequency = value;
      _isSavingFrequency = true;
    });
    try {
      await _matchmakingService.updateSettings(
        userId: userId,
        proactiveFrequency: value,
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('AI 關心頻率已更新。')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('更新失敗：$e')));
      }
    } finally {
      if (mounted) setState(() => _isSavingFrequency = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: _isLoading
            ? const Center(child: TypingIndicator(label: '正在讀取你的設定'))
            : SafeArea(
                bottom: false,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 76, 16, 108),
                  children: [
                    _buildProfileCard(),
                    const SizedBox(height: 18),
                    _buildSettingsGroup(),
                    const SizedBox(height: 18),
                    _buildLogoutButton(),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildProfileCard() {
    return GlassCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          _buildMainProfileAvatar(),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _userData?['name']?.toString().isNotEmpty == true
                      ? _userData!['name'].toString()
                      : '還沒命名的你',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    VibeTag(
                      _userData?['region']?.toString().isNotEmpty == true
                          ? _userData!['region'].toString()
                          : '還沒選地區',
                    ),
                    VibeTag(_frequencyLabel(_proactiveFrequency)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsGroup() {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return GlassCard(
      radius: 28,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          _settingTile(
            icon: Icons.person_outline,
            title: '編輯個人資料',
            subtitle: '讓 AI 看見更立體的你',
            trailing: Icon(
              Icons.chevron_right,
              color: DreamyColors.textSubColor(context),
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => ProfileEditPage(
                  userData: _userData,
                  userId: _userId,
                  onProfileUpdated: _loadUserData,
                ),
              ),
            ),
          ),
          _settingTile(
            icon: Icons.notifications_active_outlined,
            title: 'AI 主動關心',
            subtitle: 'AI 主動關心：${_frequencyLabel(_proactiveFrequency)}',
            trailing: _isSavingFrequency
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _proactiveFrequency,
                      dropdownColor: DreamyColors.surface2(context),
                      style: TextStyle(
                        color: DreamyColors.textPrimaryColor(context),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'none', child: Text('已暫停')),
                        DropdownMenuItem(value: '60', child: Text('1 分鐘')),
                        DropdownMenuItem(value: '600', child: Text('10 分鐘')),
                        DropdownMenuItem(value: '86400', child: Text('每天')),
                      ],
                      onChanged: (value) {
                        if (value != null) _updateProactiveFrequency(value);
                      },
                    ),
                  ),
          ),
          _settingTile(
            icon: Icons.smart_toy_outlined,
            title: 'AI 戀愛顧問',
            subtitle: '保持開啟，讓推薦更有情緒脈絡',
            trailing: Switch(
              value: true,
              onChanged: (_) {},
              activeThumbColor: DreamyColors.brand(context),
              activeTrackColor: DreamyColors.brand(
                context,
              ).withValues(alpha: 0.36),
            ),
          ),
          _settingTile(
            icon: Icons.blur_on_outlined,
            title: '流體玻璃導覽列',
            subtitle: '啟用毛玻璃背景與果凍滑動效果',
            trailing: Switch(
              value: themeProvider.enableLiquidGlass,
              onChanged: (value) {
                themeProvider.setLiquidGlassEnabled(value);
              },
              activeThumbColor: DreamyColors.brand(context),
              activeTrackColor: DreamyColors.brand(
                context,
              ).withValues(alpha: 0.36),
            ),
          ),
          _settingTile(
            icon: Icons.palette_outlined,
            title: '選擇主題',
            subtitle: '切換不同的深夜氛圍',
            trailing: Icon(
              Icons.chevron_right,
              color: DreamyColors.textSubColor(context),
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const ThemeSelectionPage(),
              ),
            ),
          ),
          _settingTile(
            icon: Icons.warning_amber_outlined,
            title: '安全與隱私',
            subtitle: '管理帳號與互動安全',
            trailing: Icon(
              Icons.chevron_right,
              color: DreamyColors.textSubColor(context),
            ),
            onTap: () {},
          ),
          _settingTile(
            icon: Icons.help_outline,
            title: '使用說明',
            subtitle: '了解 AI 如何校準推薦',
            trailing: Icon(
              Icons.chevron_right,
              color: DreamyColors.textSubColor(context),
            ),
            onTap: () {},
          ),
          _settingTile(
            icon: Icons.info_outline,
            title: '關於 App',
            subtitle: 'AI 深夜配對',
            onTap: () {},
          ),
        ],
      ),
    );
  }

  Widget _settingTile({
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return PressableScale(
      onTap: onTap,
      pressedScale: 0.98,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).cardTheme.color,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          children: [
            GlowAvatar(
              size: 38,
              fallbackIcon: icon,
              glowColor: DreamyColors.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 3),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }

  Widget _buildLogoutButton() {
    return GlowButton(
      onPressed: _logout,
      outlined: true,
      icon: Icons.logout,
      child: const Text('登出', style: TextStyle(color: Color(0xFFFF9BAE))),
    );
  }

  Widget _buildMainProfileAvatar() {
    final photoId = _getPhotoId();
    if (photoId == null) {
      return const GlowAvatar(size: 92, fallbackIcon: Icons.person);
    }
    return FutureBuilder<List<int>>(
      future: _authService.getProfilePhotoBytes(photoId),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return GlowAvatar(
            size: 92,
            image: MemoryImage(Uint8List.fromList(snapshot.data!)),
          );
        }
        return const GlowAvatar(size: 92, fallbackIcon: Icons.person);
      },
    );
  }

  String _frequencyLabel(String value) {
    switch (value) {
      case '60':
        return '每 1 分鐘';
      case '600':
        return '每 10 分鐘';
      case '86400':
        return '每天';
      case 'none':
      default:
        return '已暫停';
    }
  }

  @override
  void dispose() {
    _matchmakingService.dispose();
    super.dispose();
  }
}

class ProfileEditPage extends StatefulWidget {
  final Map<String, dynamic>? userData;
  final String? userId;
  final VoidCallback onProfileUpdated;

  const ProfileEditPage({
    super.key,
    this.userData,
    this.userId,
    required this.onProfileUpdated,
  });

  @override
  State<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<ProfileEditPage> {
  final AuthService _authService = AuthService();
  final ImagePicker _picker = ImagePicker();
  bool _isLoading = false;
  File? _newProfileImage;

  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _ageController;
  late final TextEditingController _userinfoController;
  String? _selectedRegion;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.userData?['name'] ?? '',
    );
    _phoneController = TextEditingController(
      text: widget.userData?['phone'] ?? '',
    );
    _ageController = TextEditingController(
      text: widget.userData?['age']?.toString() ?? '',
    );
    _userinfoController = TextEditingController(
      text: widget.userData?['userinfo'] ?? '',
    );
    _selectedRegion = widget.userData?['region'];
  }

  Future<void> _pickImage() async {
    final pickedFile = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 85,
    );

    if (pickedFile != null && mounted) {
      setState(() => _newProfileImage = File(pickedFile.path));
    }
  }

  Future<void> _saveProfile() async {
    if (widget.userId == null) return;
    if (mounted) setState(() => _isLoading = true);

    try {
      String? photoId = widget.userData?['photo_id'];
      if (_newProfileImage != null) {
        final file = await _authService.uploadProfilePhoto(
          widget.userId!,
          _newProfileImage!.path,
        );
        photoId = file.$id;
      }

      await _authService.updateUserProfile(
        userId: widget.userId!,
        data: {
          'name': _nameController.text.trim(),
          'phone': _phoneController.text.trim(),
          'age': int.tryParse(_ageController.text) ?? widget.userData?['age'],
          'region': _selectedRegion ?? widget.userData?['region'],
          'photo_id': photoId,
          'userinfo': _userinfoController.text.trim(),
        },
      );

      if (mounted) {
        widget.onProfileUpdated();
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('個人資料已更新。')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('更新失敗：$e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('編輯個人資料')),
      body: DreamyBackground(
        child: SafeArea(
          child: Stack(
            children: [
              ListView(
                padding: const EdgeInsets.fromLTRB(16, 76, 16, 104),
                children: [
                  Center(
                    child: Stack(
                      children: [
                        PressableScale(
                          onTap: _pickImage,
                          child: _buildEditableAvatar(),
                        ),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: GlowButton(
                            onPressed: _pickImage,
                            height: 44,
                            radius: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: const Icon(Icons.camera_alt, size: 20),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  GlassCard(
                    radius: 28,
                    child: Column(
                      children: [
                        AnimatedInputField(
                          controller: _nameController,
                          label: '暱稱',
                          prefixIcon: Icons.person_outline,
                        ),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          controller: _phoneController,
                          label: '電話',
                          prefixIcon: Icons.phone_outlined,
                          keyboardType: TextInputType.phone,
                        ),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          controller: _ageController,
                          label: '年齡',
                          prefixIcon: Icons.cake_outlined,
                          keyboardType: TextInputType.number,
                        ),
                        const SizedBox(height: 16),
                        _buildRegionDropdown(),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          controller: _userinfoController,
                          label: '自介',
                          hint: '寫一點只有懂你的人才會懂的事',
                          prefixIcon: Icons.description_outlined,
                          maxLines: 5,
                          maxLength: 500,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 12,
                child: SafeArea(
                  top: false,
                  child: GlowButton(
                    onPressed: _isLoading ? null : _saveProfile,
                    child: _isLoading
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: DreamyColors.brandForeground(context),
                            ),
                          )
                        : const Text('儲存更新'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEditableAvatar() {
    if (_newProfileImage != null) {
      return GlowAvatar(
        size: 124,
        child: Image.file(_newProfileImage!, fit: BoxFit.cover),
      );
    }
    final photoId = widget.userData?['photo_id'];
    if (photoId == null || photoId.toString().isEmpty) {
      return const GlowAvatar(size: 124, fallbackIcon: Icons.person);
    }
    return FutureBuilder<List<int>>(
      future: _authService.getProfilePhotoBytes(photoId.toString()),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return GlowAvatar(
            size: 124,
            image: MemoryImage(Uint8List.fromList(snapshot.data!)),
          );
        }
        return const GlowAvatar(size: 124, fallbackIcon: Icons.person);
      },
    );
  }

  Widget _buildRegionDropdown() {
    return DropdownButtonFormField<String>(
      initialValue: _selectedRegion,
      dropdownColor: DreamyColors.surface2(context),
      style: TextStyle(color: DreamyColors.textPrimaryColor(context)),
      decoration: const InputDecoration(
        labelText: '地區',
        prefixIcon: Icon(Icons.location_on_outlined),
      ),
      items: _taiwanCities
          .map((v) => DropdownMenuItem(value: v, child: Text(v)))
          .toList(),
      onChanged: (v) => setState(() => _selectedRegion = v),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    _userinfoController.dispose();
    super.dispose();
  }
}

class ThemeSelectionPage extends StatelessWidget {
  const ThemeSelectionPage({super.key});

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('選擇主題')),
      body: DreamyBackground(
        child: SafeArea(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 76, 16, 28),
            itemCount: ThemeType.values.length,
            itemBuilder: (context, index) {
              final type = ThemeType.values[index];
              final isSelected = themeProvider.currentTheme == type;
              final themeName = themeNames[type] ?? '主題';

              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: GlassCard(
                    radius: 28,
                    border: Border.all(
                      color: isSelected
                          ? Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: 0.55)
                          : Theme.of(
                              context,
                            ).colorScheme.onSurface.withValues(alpha: 0.12),
                      width: isSelected ? 1.6 : 1,
                    ),
                    onTap: () => themeProvider.setTheme(type),
                    child: Row(
                      children: [
                        Container(
                          width: 96,
                          height: 74,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: Theme.of(context).colorScheme.surface,
                          ),
                          child: Icon(
                            AppTheme.getThemeIcon(type),
                            color: Theme.of(context).colorScheme.primary,
                            size: 34,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                themeName,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _getThemeDescription(type),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          Icon(
                            Icons.check_circle,
                            color: Theme.of(context).colorScheme.primary,
                            size: 30,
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

  String _getThemeDescription(ThemeType type) {
    switch (type) {
      case ThemeType.dark:
        return '黑底、淺色文字與奶油黃重點，適合深夜使用。';
      case ThemeType.light:
        return '白底、淺灰卡片與黑色文字，保留奶油黃品牌重點。';
      case ThemeType.nightBlue:
        return '深藍黑底、藍色重點與 GitHub 風格細框線。';
      case ThemeType.retroAyue:
        return '米白點陣、蜜桃描邊與像素復古字體。';
    }
  }
}
