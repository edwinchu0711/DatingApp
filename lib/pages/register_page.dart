import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/auth_service.dart';
import '../widgets/custom_widgets.dart';
import 'main_page.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _ageController = TextEditingController();

  final AuthService _authService = AuthService();
  final ImagePicker _picker = ImagePicker();

  String? _selectedGender;
  String? _selectedRegion;
  File? _profileImage;
  bool _isLoading = false;
  bool _obscurePassword = true;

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

  Future<void> _pickImage() async {
    final XFile? pickedFile = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 85,
    );

    if (pickedFile != null) {
      setState(() => _profileImage = File(pickedFile.path));
    }
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedGender == null) {
      _showSnackBar('請選擇性別');
      return;
    }
    if (_selectedRegion == null) {
      _showSnackBar('請選擇地區');
      return;
    }

    setState(() => _isLoading = true);
    String? userId;

    try {
      final credential = await _authService.register(
        _emailController.text.trim(),
        _passwordController.text,
        _nameController.text.trim(),
      );

      userId = credential.$id;

      try {
        await _authService.login(
          _emailController.text.trim(),
          _passwordController.text,
        );
      } catch (e) {
        print('Auto-login failed: $e');
      }

      String? photoId;
      if (_profileImage != null) {
        try {
          final file = await _authService.uploadProfilePhoto(
            userId,
            _profileImage!.path,
          );
          photoId = file.$id;
        } catch (e) {
          print('Photo upload failed: $e');
        }
      }

      await _authService.createUserProfile(
        userId: userId,
        name: _nameController.text.trim(),
        gender: _selectedGender!,
        phone: _phoneController.text.trim(),
        age: int.parse(_ageController.text),
        region: _selectedRegion!,
        photoId: photoId,
      );

      if (mounted) {
        _showSnackBar('註冊成功！');
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const MainPage()),
        );
      }
    } catch (e) {
      if (mounted) _showSnackBar('註冊失敗: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: colorScheme.primary,
      ),
      body: Stack(
        children: [
          // 漸層背景
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [colorScheme.surface, Colors.white],
              ),
            ),
          ),
          // 裝飾
          DecorativeBackground(
            primaryColor: colorScheme.primary,
            secondaryColor: colorScheme.secondary,
          ),
          // 內容
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    const SizedBox(height: 20),
                    // 標題
                    Text(
                      '建立帳號',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 32),

                    // 大頭貼
                    Center(
                      child: Stack(
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: colorScheme.primary.withOpacity(0.2),
                                  blurRadius: 15,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: CircleAvatar(
                              radius: 60,
                              backgroundColor: colorScheme.primaryContainer,
                              backgroundImage: _profileImage != null
                                  ? FileImage(_profileImage!)
                                  : null,
                              child: _profileImage == null
                                  ? Icon(
                                      Icons.person,
                                      size: 60,
                                      color: colorScheme.primary,
                                    )
                                  : null,
                            ),
                          ),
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
                                key: const Key('photo_picker_button'),
                                icon: const Icon(
                                  Icons.camera_alt,
                                  color: Colors.white,
                                ),
                                onPressed: _pickImage,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 32),

                    // 表單卡片
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.95),
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withOpacity(0.1),
                            blurRadius: 20,
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          AnimatedInputField(
                            key: const Key('name_field'),
                            controller: _nameController,
                            label: '姓名',
                            prefixIcon: Icons.person,
                            validator: (v) =>
                                v?.isEmpty ?? true ? '請輸入姓名' : null,
                          ),
                          const SizedBox(height: 16),
                          AnimatedInputField(
                            controller: _emailController,
                            label: '電子郵件',
                            prefixIcon: Icons.email,
                            keyboardType: TextInputType.emailAddress,
                            validator: (v) {
                              if (v?.isEmpty ?? true) return '請輸入電子郵件';
                              if (!v!.contains('@')) return '請輸入有效的電子郵件';
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          AnimatedInputField(
                            controller: _passwordController,
                            label: '密碼',
                            prefixIcon: Icons.lock,
                            suffixIcon: _obscurePassword
                                ? Icons.visibility_off
                                : Icons.visibility,
                            onSuffixTap: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            obscureText: _obscurePassword,
                            validator: (v) {
                              if (v?.isEmpty ?? true) return '請輸入密碼';
                              if (v!.length < 8) return '密碼至少需要 8 個字元';
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          // 性別
                          _buildGenderDropdown(theme, colorScheme),
                          const SizedBox(height: 16),
                          AnimatedInputField(
                            controller: _phoneController,
                            label: '電話',
                            prefixIcon: Icons.phone,
                            keyboardType: TextInputType.phone,
                            validator: (v) =>
                                v?.isEmpty ?? true ? '請輸入電話' : null,
                          ),
                          const SizedBox(height: 16),
                          AnimatedInputField(
                            key: const Key('age_field'),
                            controller: _ageController,
                            label: '年齡',
                            prefixIcon: Icons.cake,
                            keyboardType: TextInputType.number,
                            validator: (v) {
                              if (v?.isEmpty ?? true) return '請輸入年齡';
                              final age = int.tryParse(v!);
                              if (age == null || age < 18 || age > 120) {
                                return '請輸入有效年齡 (18-120)';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          // 地區
                          _buildRegionDropdown(theme, colorScheme),
                          const SizedBox(height: 32),
                          GradientButton(
                            key: const Key('register_button'),
                            onPressed: _isLoading ? null : _register,
                            child: _isLoading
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
                                    '註冊',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGenderDropdown(ThemeData theme, ColorScheme colorScheme) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outline.withOpacity(0.3)),
      ),
      child: DropdownButtonFormField<String>(
        key: const Key('gender_dropdown'),
        value: _selectedGender,
        decoration: InputDecoration(
          labelText: '性別',
          prefixIcon: Icon(Icons.people, color: colorScheme.outline),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 18,
          ),
        ),
        items: ['male', 'female']
            .map(
              (v) => DropdownMenuItem(
                value: v,
                child: Text(v == 'male' ? '男' : '女'),
              ),
            )
            .toList(),
        onChanged: (v) => setState(() => _selectedGender = v),
      ),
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
        key: const Key('region_dropdown'),
        value: _selectedRegion,
        decoration: InputDecoration(
          labelText: '地區',
          prefixIcon: Icon(Icons.location_on, color: colorScheme.outline),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 18,
          ),
        ),
        items: _taiwanCities
            .map((v) => DropdownMenuItem(value: v, child: Text(v)))
            .toList(),
        onChanged: (v) => setState(() => _selectedRegion = v),
      ),
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    super.dispose();
  }
}
