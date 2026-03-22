import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/auth_service.dart';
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
  bool _isEditing = false;
  bool _isSaving = false;

  Map<String, dynamic>? _userData;
  String? _userId;

  // Controllers for editing
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _ageController = TextEditingController();
  String? _selectedRegion;
  File? _newProfileImage;

  // Taiwan cities list
  final List<String> _taiwanCities = [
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

  @override
  void initState() {
    super.initState();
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

        // Initialize controllers
        _nameController.text = _userData?['name'] ?? '';
        _phoneController.text = _userData?['phone'] ?? '';
        _ageController.text = _userData?['age']?.toString() ?? '';
        _selectedRegion = _userData?['region'];
      });
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('載入資料失敗: $e')));
      }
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
      setState(() {
        _newProfileImage = File(pickedFile.path);
      });
    }
  }

  Future<void> _saveProfile() async {
    if (_userId == null) return;

    setState(() => _isSaving = true);
    try {
      // Upload new photo if selected
      String? photoId = _userData?['photo_id'];
      if (_newProfileImage != null) {
        final file = await _authService.uploadProfilePhoto(
          _userId!,
          _newProfileImage!.path,
        );
        photoId = file.$id;
      }

      // Update profile
      await _authService.updateUserProfile(
        userId: _userId!,
        data: {
          'name': _nameController.text.trim(),
          'phone': _phoneController.text.trim(),
          'age': int.tryParse(_ageController.text) ?? _userData?['age'],
          'region': _selectedRegion ?? _userData?['region'],
          'photo_id': ?photoId,
        },
      );

      // Reload data
      await _loadUserData();

      setState(() {
        _isEditing = false;
        _newProfileImage = null;
      });

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('資料已更新')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('更新失敗: $e')));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _logout() async {
    try {
      await _authService.logout();
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const LoginPage()),
          (route) => false,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('登出失敗: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('個人資料'),
        backgroundColor: Colors.teal.shade400,
        foregroundColor: Colors.white,
        actions: [
          if (!_isLoading)
            IconButton(
              icon: Icon(_isEditing ? Icons.close : Icons.edit),
              onPressed: () {
                setState(() {
                  if (_isEditing) {
                    // Cancel editing - reset values
                    _nameController.text = _userData?['name'] ?? '';
                    _phoneController.text = _userData?['phone'] ?? '';
                    _ageController.text = _userData?['age']?.toString() ?? '';
                    _selectedRegion = _userData?['region'];
                    _newProfileImage = null;
                  }
                  _isEditing = !_isEditing;
                });
              },
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.teal.shade50, Colors.white],
                ),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    // Profile Photo
                    Center(
                      child: Stack(
                        children: [
                          CircleAvatar(
                            radius: 60,
                            backgroundColor: Colors.teal.shade100,
                            backgroundImage: _newProfileImage != null
                                ? FileImage(_newProfileImage!)
                                : null,
                            child: _newProfileImage == null
                                ? Icon(
                                    Icons.person,
                                    size: 60,
                                    color: Colors.teal.shade400,
                                  )
                                : null,
                          ),
                          if (_isEditing)
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: CircleAvatar(
                                backgroundColor: Colors.teal.shade400,
                                radius: 20,
                                child: IconButton(
                                  icon: const Icon(
                                    Icons.camera_alt,
                                    size: 20,
                                    color: Colors.white,
                                  ),
                                  onPressed: _pickImage,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Profile Info Card
                    Card(
                      elevation: 4,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          children: [
                            _buildInfoTile(
                              icon: Icons.person,
                              label: '姓名',
                              value: _userData?['name'] ?? '未設定',
                              isEditing: _isEditing,
                              controller: _nameController,
                            ),
                            const Divider(),
                            _buildInfoTile(
                              icon: Icons.people,
                              label: '性別',
                              value: _userData?['gender'] == 'male' ? '男' : '女',
                              isEditing: false, // Gender not editable
                            ),
                            const Divider(),
                            _buildInfoTile(
                              icon: Icons.phone,
                              label: '電話',
                              value: _userData?['phone'] ?? '未設定',
                              isEditing: _isEditing,
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                            ),
                            const Divider(),
                            _buildInfoTile(
                              icon: Icons.cake,
                              label: '年齡',
                              value: _userData?['age']?.toString() ?? '未設定',
                              isEditing: _isEditing,
                              controller: _ageController,
                              keyboardType: TextInputType.number,
                            ),
                            const Divider(),
                            _buildRegionTile(),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Save Button (when editing)
                    if (_isEditing)
                      ElevatedButton(
                        onPressed: _isSaving ? null : _saveProfile,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal.shade400,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 48,
                            vertical: 16,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: _isSaving
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                            : const Text(
                                '儲存變更',
                                style: TextStyle(fontSize: 16),
                              ),
                      ),

                    const SizedBox(height: 32),

                    // Logout Button
                    OutlinedButton.icon(
                      onPressed: _logout,
                      icon: const Icon(Icons.logout),
                      label: const Text('登出'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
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
        leading: Icon(icon, color: Colors.teal.shade400),
        title: TextField(
          controller: controller,
          keyboardType: keyboardType,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
      );
    }

    return ListTile(
      leading: Icon(icon, color: Colors.teal.shade400),
      title: Text(
        label,
        style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
      ),
      subtitle: Text(value, style: const TextStyle(fontSize: 16)),
    );
  }

  Widget _buildRegionTile() {
    if (_isEditing) {
      return ListTile(
        leading: Icon(Icons.location_on, color: Colors.teal.shade400),
        title: DropdownButtonFormField<String>(
          initialValue: _selectedRegion,
          decoration: const InputDecoration(
            labelText: '地區',
            border: OutlineInputBorder(),
          ),
          items: _taiwanCities.map((String value) {
            return DropdownMenuItem<String>(value: value, child: Text(value));
          }).toList(),
          onChanged: (String? newValue) {
            setState(() => _selectedRegion = newValue);
          },
        ),
      );
    }

    return ListTile(
      leading: Icon(Icons.location_on, color: Colors.teal.shade400),
      title: Text(
        '地區',
        style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
      ),
      subtitle: Text(
        _userData?['region'] ?? '未設定',
        style: const TextStyle(fontSize: 16),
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
