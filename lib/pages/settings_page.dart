import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/custom_widgets.dart';
import 'login_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final AuthService _authService = AuthService();
  final ImagePicker _picker = ImagePicker();

  bool _isLoading = true;
  Map<String, dynamic>? _userData;
  String? _userId;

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
      if (mounted) {
        setState(() {
          _userData = profile.data;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String? _getPhotoUrl() {
    final photoId = _userData?['photo_id'];
    if (photoId == null || photoId.isEmpty) return null;
    return _authService.getProfilePhotoUrl(photoId);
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('設定'),
        elevation: 0,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16.0),
              children: [
                // 個人資料卡片
                _buildProfileCard(theme, colorScheme),
                const SizedBox(height: 24),
                // 選項列表
                _buildSettingsList(theme, colorScheme),
              ],
            ),
    );
  }

  Widget _buildProfileCard(ThemeData theme, ColorScheme colorScheme) {
    final photoUrl = _getPhotoUrl();
    
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            // 大頭貼
            Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: colorScheme.primary.withOpacity(0.3), width: 3),
              ),
              child: ClipOval(
                child: photoUrl != null
                    ? Image.network(
                        photoUrl,
                        fit: BoxFit.cover,
                        loadingBuilder: (context, child, loadingProgress) {
                          if (loadingProgress == null) return child;
                          return Container(
                            color: colorScheme.primaryContainer,
                            child: Center(
                              child: CircularProgressIndicator(
                                value: loadingProgress.expectedTotalBytes != null
                                    ? loadingProgress.cumulativeBytesLoaded /
                                        loadingProgress.expectedTotalBytes!
                                    : null,
                              ),
                            ),
                          );
                        },
                        errorBuilder: (context, error, stackTrace) {
                          return _buildDefaultAvatar(colorScheme);
                        },
                      )
                    : _buildDefaultAvatar(colorScheme),
              ),
            ),
            const SizedBox(height: 16),
            // 姓名
            Text(
              _userData?['name'] ?? '未設定',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            // Email
            Text(
              _userData?['email'] ?? '',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.outline,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDefaultAvatar(ColorScheme colorScheme) {
    return Container(
      color: colorScheme.primaryContainer,
      child: Icon(
        Icons.person,
        size: 50,
        color: colorScheme.primary,
      ),
    );
  }

  Widget _buildSettingsList(ThemeData theme, ColorScheme colorScheme) {
    return Column(
      children: [
        // 個人資料編輯
        _buildSettingsTile(
          icon: Icons.person,
          title: '個人資料編輯',
          subtitle: '修改您的個人資訊',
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
        const SizedBox(height: 12),
        // 主題選擇
        _buildSettingsTile(
          icon: Icons.palette,
          title: '主題顏色',
          subtitle: '選擇您喜歡的配色方案',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => const ThemeSelectionPage(),
            ),
          ),
        ),
        const SizedBox(height: 12),
        // 登出
        _buildSettingsTile(
          icon: Icons.logout,
          title: '登出',
          subtitle: '退出目前帳號',
          iconColor: Colors.red,
          textColor: Colors.red,
          onTap: _logout,
        ),
      ],
    );
  }

  Widget _buildSettingsTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Color? iconColor,
    Color? textColor,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: (iconColor ?? colorScheme.primary).withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            icon,
            color: iconColor ?? colorScheme.primary,
          ),
        ),
        title: Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: textColor?.withOpacity(0.7) ?? colorScheme.outline,
          ),
        ),
        trailing: Icon(
          Icons.arrow_forward_ios,
          size: 16,
          color: textColor ?? colorScheme.outline,
        ),
        onTap: onTap,
      ),
    );
  }
}

/// 個人資料編輯頁面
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
  String? _selectedRegion;

  final List<String> _taiwanCities = [
    '台北市', '新北市', '桃園市', '台中市', '台南市', '高雄市',
    '基隆市', '新竹市', '嘉義市', '新竹縣', '苗栗縣', '彰化縣',
    '南投縣', '雲林縣', '嘉義縣', '屏東縣', '宜蘭縣', '花蓮縣',
    '台東縣', '澎湖縣', '金門縣', '連江縣',
  ];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.userData?['name'] ?? '');
    _phoneController = TextEditingController(text: widget.userData?['phone'] ?? '');
    _ageController = TextEditingController(text: widget.userData?['age']?.toString() ?? '');
    _selectedRegion = widget.userData?['region'];
  }

  Future<void> _pickImage() async {
    final XFile? pickedFile = await _picker.pickImage(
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
        final file = await _authService.uploadProfilePhoto(widget.userId!, _newProfileImage!.path);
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
        },
      );

      if (mounted) {
        widget.onProfileUpdated();
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('資料已更新')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('更新失敗: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('編輯個人資料'),
        actions: [
          TextButton(
            onPressed: _isLoading ? null : _saveProfile,
            child: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('儲存'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // 大頭貼編輯
            Center(
              child: Stack(
                children: [
                  Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: colorScheme.primary.withOpacity(0.3), width: 3),
                    ),
                    child: ClipOval(
                      child: _newProfileImage != null
                          ? Image.file(_newProfileImage!, fit: BoxFit.cover)
                          : _buildNetworkImage(),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        icon: const Icon(Icons.camera_alt, color: Colors.white),
                        onPressed: _pickImage,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            // 表單
            AnimatedInputField(
              controller: _nameController,
              label: '姓名',
              prefixIcon: Icons.person,
            ),
            const SizedBox(height: 16),
            AnimatedInputField(
              controller: _phoneController,
              label: '電話',
              prefixIcon: Icons.phone,
              keyboardType: TextInputType.phone,
            ),
            const SizedBox(height: 16),
            AnimatedInputField(
              controller: _ageController,
              label: '年齡',
              prefixIcon: Icons.cake,
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 16),
            _buildRegionDropdown(theme, colorScheme),
          ],
        ),
      ),
    );
  }

  Widget _buildNetworkImage() {
    final photoId = widget.userData?['photo_id'];
    if (photoId == null || photoId.isEmpty) {
      return Container(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: Icon(Icons.person, size: 50, color: Theme.of(context).colorScheme.primary),
      );
    }
    
    return Image.network(
      _authService.getProfilePhotoUrl(photoId),
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) {
        return Container(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Icon(Icons.person, size: 50, color: Theme.of(context).colorScheme.primary),
        );
      },
    );
  }

  Widget _buildRegionDropdown(ThemeData theme, ColorScheme colorScheme) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outline.withOpacity(0.3)),
      ),
      child: DropdownButtonFormField<String>(
        value: _selectedRegion,
        decoration: InputDecoration(
          labelText: '地區',
          prefixIcon: Icon(Icons.location_on, color: colorScheme.outline),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        ),
        items: _taiwanCities.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: (v) => setState(() => _selectedRegion = v),
      ),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    super.dispose();
  }
}

/// 主題選擇頁面
class ThemeSelectionPage extends StatelessWidget {
  const ThemeSelectionPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final themeProvider = Provider.of<ThemeProvider>(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('選擇主題'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16.0),
        itemCount: ThemeType.values.length,
        itemBuilder: (context, index) {
          final type = ThemeType.values[index];
          final isSelected = themeProvider.currentTheme == type;
          final previewColors = AppTheme.getThemePreviewColors(type);
          final themeName = themeNames[type] ?? '未知主題';

          return Card(
            elevation: isSelected ? 8 : 2,
            margin: const EdgeInsets.only(bottom: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: isSelected
                  ? BorderSide(color: colorScheme.primary, width: 3)
                  : BorderSide.none,
            ),
            child: InkWell(
              onTap: () => themeProvider.setTheme(type),
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: LinearGradient(colors: previewColors),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            themeName,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: isSelected ? colorScheme.primary : null,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _getThemeDescription(type),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isSelected)
                      Icon(Icons.check_circle, color: colorScheme.primary, size: 32),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _getThemeDescription(ThemeType type) {
    switch (type) {
      case ThemeType.dreamyPurple:
        return '夢幻紫羅蘭色調，浪漫優雅';
      case ThemeType.coralOrange:
        return '珊瑚暖橘色調，活力溫暖';
      case ThemeType.sageGreen:
        return '鼠尾草綠搭配奶油白，清新自然';
      case ThemeType.midnightBlue:
        return '午夜深藍配星砂金，沉穩高貴';
    }
  }
}
