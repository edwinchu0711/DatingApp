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

class _SettingsPageState extends State<SettingsPage>
    with SingleTickerProviderStateMixin {
  final AuthService _authService = AuthService();
  final ImagePicker _picker = ImagePicker();

  bool _isLoading = true;
  bool _isEditing = false;
  bool _isSaving = false;

  Map<String, dynamic>? _userData;
  String? _userId;

  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _ageController = TextEditingController();
  String? _selectedRegion;
  File? _newProfileImage;

  final List<String> _taiwanCities = [
    '台北市', '新北市', '桃園市', '台中市', '台南市', '高雄市',
    '基隆市', '新竹市', '嘉義市', '新竹縣', '苗栗縣', '彰化縣',
    '南投縣', '雲林縣', '嘉義縣', '屏東縣', '宜蘭縣', '花蓮縣',
    '台東縣', '澎湖縣', '金門縣', '連江縣',
  ];

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    try {
      final user = await _authService.getCurrentUser();
      if (user == null) {
        setState(() => _isLoading = false);
        return;
      }
      _userId = user.$id;

      final profile = await _authService.getUserProfile(user.$id);
      setState(() {
        _userData = profile.data;
        _isLoading = false;
        _nameController.text = _userData?['name'] ?? '';
        _phoneController.text = _userData?['phone'] ?? '';
        _ageController.text = _userData?['age']?.toString() ?? '';
        _selectedRegion = _userData?['region'];
      });
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _pickImage() async {
    final XFile? pickedFile = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 85,
    );

    if (pickedFile != null) {
      setState(() => _newProfileImage = File(pickedFile.path));
    }
  }

  Future<void> _saveProfile() async {
    if (_userId == null) return;

    setState(() => _isSaving = true);
    try {
      String? photoId = _userData?['photo_id'];
      if (_newProfileImage != null) {
        final file = await _authService.uploadProfilePhoto(_userId!, _newProfileImage!.path);
        photoId = file.$id;
      }

      await _authService.updateUserProfile(
        userId: _userId!,
        data: {
          'name': _nameController.text.trim(),
          'phone': _phoneController.text.trim(),
          'age': int.tryParse(_ageController.text) ?? _userData?['age'],
          'region': _selectedRegion ?? _userData?['region'],
          'photo_id': photoId,
        },
      );

      await _loadUserData();
      setState(() {
        _isEditing = false;
        _newProfileImage = null;
      });

      if (mounted) {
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
      if (mounted) setState(() => _isSaving = false);
    }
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

  String? _getPhotoUrl() {
    final photoId = _userData?['photo_id'];
    if (photoId == null || photoId.isEmpty) return null;
    return _authService.getProfilePhotoUrl(photoId);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('設定'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.person), text: '個人資料'),
            Tab(icon: Icon(Icons.palette), text: '主題顏色'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildProfileTab(theme, colorScheme),
                _buildThemeTab(theme, colorScheme),
              ],
            ),
    );
  }

  Widget _buildProfileTab(ThemeData theme, ColorScheme colorScheme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        children: [
          const SizedBox(height: 16),
          // 大頭貼（使用新元件）
          Center(
            child: Stack(
              children: [
                ProfilePhoto(
                  imageUrl: _newProfileImage == null ? _getPhotoUrl() : null,
                  imageFile: _newProfileImage,
                  size: 120,
                ),
                if (_isEditing)
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withOpacity(0.3),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: IconButton(
                        icon: const Icon(Icons.camera_alt, size: 20, color: Colors.white),
                        onPressed: _pickImage,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // 資料卡片
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: colorScheme.primary.withOpacity(0.1),
                  blurRadius: 10,
                ),
              ],
            ),
            child: Column(
              children: [
                _buildInfoTile(
                  icon: Icons.person,
                  label: '姓名',
                  value: _userData?['name'] ?? '未設定',
                  isEditing: _isEditing,
                  controller: _nameController,
                ),
                const Divider(height: 1),
                _buildInfoTile(
                  icon: Icons.people,
                  label: '性別',
                  value: _userData?['gender'] == 'male' ? '男' : '女',
                  isEditing: false,
                ),
                const Divider(height: 1),
                _buildInfoTile(
                  icon: Icons.phone,
                  label: '電話',
                  value: _userData?['phone'] ?? '未設定',
                  isEditing: _isEditing,
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                ),
                const Divider(height: 1),
                _buildInfoTile(
                  icon: Icons.cake,
                  label: '年齡',
                  value: _userData?['age']?.toString() ?? '未設定',
                  isEditing: _isEditing,
                  controller: _ageController,
                  keyboardType: TextInputType.number,
                ),
                const Divider(height: 1),
                _buildRegionTile(theme, colorScheme),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // 按鈕
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (!_isEditing)
                ElevatedButton.icon(
                  onPressed: () => setState(() => _isEditing = true),
                  icon: const Icon(Icons.edit),
                  label: const Text('編輯資料'),
                )
              else ...[
                OutlinedButton.icon(
                  onPressed: () {
                    setState(() {
                      _nameController.text = _userData?['name'] ?? '';
                      _phoneController.text = _userData?['phone'] ?? '';
                      _ageController.text = _userData?['age']?.toString() ?? '';
                      _selectedRegion = _userData?['region'];
                      _newProfileImage = null;
                      _isEditing = false;
                    });
                  },
                  icon: const Icon(Icons.cancel),
                  label: const Text('取消'),
                ),
                const SizedBox(width: 16),
                ElevatedButton.icon(
                  onPressed: _isSaving ? null : _saveProfile,
                  icon: _isSaving
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Icon(Icons.save),
                  label: const Text('儲存'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 32),

          // 登出
          OutlinedButton.icon(
            onPressed: _logout,
            icon: const Icon(Icons.logout, color: Colors.red),
            label: const Text('登出', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Widget _buildThemeTab(ThemeData theme, ColorScheme colorScheme) {
    final themeProvider = Provider.of<ThemeProvider>(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '選擇主題顏色',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '點擊下方卡片切換主題，變更會立即生效',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 24),

          ...ThemeType.values.map((type) => _buildThemeCard(
            type,
            themeProvider,
            theme,
            colorScheme,
          )),
        ],
      ),
    );
  }

  Widget _buildThemeCard(
    ThemeType type,
    ThemeProvider themeProvider,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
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
                  gradient: LinearGradient(
                    colors: previewColors,
                  ),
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

  Widget _buildInfoTile({
    required IconData icon,
    required String label,
    required String value,
    required bool isEditing,
    TextEditingController? controller,
    TextInputType? keyboardType,
  }) {
    if (isEditing && controller != null) {
      return ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: TextField(
          controller: controller,
          keyboardType: keyboardType,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
        ),
      );
    }

    return ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(label, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
      subtitle: Text(value, style: const TextStyle(fontSize: 16)),
    );
  }

  Widget _buildRegionTile(ThemeData theme, ColorScheme colorScheme) {
    if (_isEditing) {
      return ListTile(
        leading: Icon(Icons.location_on, color: colorScheme.primary),
        title: DropdownButtonFormField<String>(
          value: _selectedRegion,
          decoration: const InputDecoration(
            labelText: '地區',
            border: OutlineInputBorder(),
          ),
          items: _taiwanCities.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
          onChanged: (v) => setState(() => _selectedRegion = v),
        ),
      );
    }

    return ListTile(
      leading: Icon(Icons.location_on, color: colorScheme.primary),
      title: Text('地區', style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
      subtitle: Text(_userData?['region'] ?? '未設定', style: const TextStyle(fontSize: 16)),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    super.dispose();
  }
}
