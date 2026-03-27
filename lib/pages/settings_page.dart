import 'dart:io';
import 'dart:typed_data';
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

  String? _getPhotoId() {
    final photoId = _userData?['photo_id'];
    if (photoId == null || photoId.isEmpty) return null;
    return photoId;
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
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                // Top Light Purple Background
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 220,
                  child: Container(
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withOpacity(0.5),
                    ),
                  ),
                ),
                // Main Scrollable Content
                SafeArea(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const SizedBox(height: 50),
                        // Avatar Overlapping Background
                        _buildMainProfileAvatar(colorScheme),
                        const SizedBox(height: 12),
                        // Name and Edit Icon
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _userData?['name'] ?? '未設定',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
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
                              child: Icon(Icons.edit, color: colorScheme.outline, size: 20),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        // Bio Card
                        _buildBioCard(theme, colorScheme),
                        const SizedBox(height: 16),
                        // Keywords Card
                        _buildKeywordsCard(theme, colorScheme),
                        const SizedBox(height: 32),
                        // Settings List (Switches)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildSettingsSwitchRow('AI輔助', true, (v) {}, colorScheme),
                              const Divider(height: 1, thickness: 1),
                              _buildSettingsSwitchRow('闇黑模式', false, (v) {}, colorScheme),
                              const Divider(height: 1, thickness: 1),
                              _buildSettingsActionRow('通知', () {}, colorScheme),
                              const Divider(height: 1, thickness: 1),
                              _buildSettingsActionRow('...', () {}, colorScheme),
                              const Divider(height: 1, thickness: 1),
                              const SizedBox(height: 16),
                              // Topic Selection
                              ListTile(
                                leading: Icon(Icons.palette, color: colorScheme.primary),
                                title: const Text('主題選擇'),
                                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => const ThemeSelectionPage(),
                                  ),
                                ),
                              ),
                              // Logout
                              ListTile(
                                leading: const Icon(Icons.logout, color: Colors.red),
                                title: const Text('登出', style: TextStyle(color: Colors.red)),
                                onTap: _logout,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildMainProfileAvatar(ColorScheme colorScheme) {
    final photoId = _getPhotoId();
    
    return Container(
      width: 130,
      height: 130,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: Colors.white, width: 4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            spreadRadius: 2,
          ),
        ],
      ),
      child: ClipOval(
        child: photoId != null
            ? FutureBuilder<List<int>>(
                future: _authService.getProfilePhotoBytes(photoId),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Container(
                      color: colorScheme.primaryContainer,
                      child: const Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError || !snapshot.hasData) {
                    return Icon(Icons.person, size: 60, color: colorScheme.primary);
                  }
                  return Image.memory(
                    Uint8List.fromList(snapshot.data!),
                    fit: BoxFit.cover,
                    width: 130,
                    height: 130,
                  );
                },
              )
            : Icon(Icons.person, size: 60, color: colorScheme.primary),
      ),
    );
  }

  Widget _buildBioCard(ThemeData theme, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24.0),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: colorScheme.primary.withOpacity(0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '自介',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Icon(Icons.edit, color: colorScheme.outline, size: 20),
              ],
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                _userData?['userinfo'] ?? '尚未填寫自介...',
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeywordsCard(ThemeData theme, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24.0),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: colorScheme.primary.withOpacity(0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '配對關鍵字',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                _userData?['match_keywords'] ?? '愛交朋友/外向/...',
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsSwitchRow(String title, bool value, Function(bool) onChanged, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeColor: colorScheme.primary,
            activeTrackColor: colorScheme.primary.withOpacity(0.2),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsActionRow(String title, VoidCallback onTap, ColorScheme colorScheme) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16.0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ],
        ),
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
  late final TextEditingController _userinfoController;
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
    _userinfoController = TextEditingController(text: widget.userData?['userinfo'] ?? '');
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
          'userinfo': _userinfoController.text.trim(),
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
            const SizedBox(height: 16),
            AnimatedInputField(
              controller: _userinfoController,
              label: '自介 (最多500字)',
              prefixIcon: Icons.description,
              maxLines: 5,
              maxLength: 500,
            ),
            const SizedBox(height: 32),
            GradientButton(
              onPressed: _isLoading ? null : _saveProfile,
              child: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text(
                      '儲存修改',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
            ),
            const SizedBox(height: 40),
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
    
    return FutureBuilder<List<int>>(
      future: _authService.getProfilePhotoBytes(photoId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: const Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Container(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Icon(Icons.person, size: 50, color: Theme.of(context).colorScheme.primary),
          );
        }
        return Image.memory(
          Uint8List.fromList(snapshot.data!),
          fit: BoxFit.cover,
          width: 120,
          height: 120,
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
    _userinfoController.dispose();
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
      case ThemeType.sakuraPink:
        return '浪漫櫻花粉色，甜美動人';
      case ThemeType.oceanBreeze:
        return '清爽海洋微風，寧靜舒適';
      case ThemeType.mintGreen:
        return '清新薄荷綠，充滿活力';
      case ThemeType.sunsetGold:
        return '溫暖夕陽金色，奢華質感';
    }
  }
}
