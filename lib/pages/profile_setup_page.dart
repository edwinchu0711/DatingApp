import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../widgets/custom_widgets.dart';
import 'main_page.dart';

class ProfileSetupPage extends StatefulWidget {
  final String userId;
  final String email;
  final String? name;

  const ProfileSetupPage({
    super.key,
    required this.userId,
    required this.email,
    this.name,
  });

  @override
  State<ProfileSetupPage> createState() => _ProfileSetupPageState();
}

class _ProfileSetupPageState extends State<ProfileSetupPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _ageController = TextEditingController();
  final AuthService _authService = AuthService();

  String? _selectedGender;
  String? _selectedRegion;
  bool _isLoading = false;

  final List<String> _taiwanCities = [
    '台北市', '新北市', '桃園市', '台中市', '台南市', '高雄市',
    '基隆市', '新竹市', '嘉義市', '新竹縣', '苗栗縣', '彰化縣',
    '南投縣', '雲林縣', '嘉義縣', '屏東縣', '宜蘭縣', '花蓮縣',
    '台東縣', '澎湖縣', '金門縣', '連江縣',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.name != null) {
      _nameController.text = widget.name!;
    }
  }

  Future<void> _saveProfile() async {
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

    try {
      await _authService.createUserProfile(
        userId: widget.userId,
        name: _nameController.text.trim(),
        gender: _selectedGender!,
        phone: _phoneController.text.trim(),
        age: int.parse(_ageController.text),
        region: _selectedRegion!,
        photoId: null,
      );

      if (mounted) {
        _showSnackBar('資料已儲存！');
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const MainPage()),
        );
      }
    } catch (e) {
      if (mounted) _showSnackBar('儲存失敗: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('完善個人資料'),
        automaticallyImplyLeading: false,
      ),
      body: Stack(
        children: [
          // 背景
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colorScheme.surface,
                  Colors.white,
                ],
              ),
            ),
          ),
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
                    // 標題區
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withOpacity(0.9),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withOpacity(0.2),
                            blurRadius: 20,
                          ),
                        ],
                      ),
                      child: Icon(Icons.person_add, size: 60, color: colorScheme.primary),
                    ),
                    const SizedBox(height: 24),
                    
                    Text(
                      '歡迎加入！',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '請完善您的個人資料',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colorScheme.onSurface.withOpacity(0.7),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.email,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.outline,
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
                            controller: _nameController,
                            label: '姓名',
                            prefixIcon: Icons.person,
                            validator: (v) => v?.isEmpty ?? true ? '請輸入姓名' : null,
                          ),
                          const SizedBox(height: 16),
                          _buildGenderDropdown(theme, colorScheme),
                          const SizedBox(height: 16),
                          AnimatedInputField(
                            controller: _phoneController,
                            label: '電話',
                            prefixIcon: Icons.phone,
                            keyboardType: TextInputType.phone,
                            validator: (v) => v?.isEmpty ?? true ? '請輸入電話' : null,
                          ),
                          const SizedBox(height: 16),
                          AnimatedInputField(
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
                          _buildRegionDropdown(theme, colorScheme),
                          const SizedBox(height: 32),
                          GradientButton(
                            onPressed: _isLoading ? null : _saveProfile,
                            child: _isLoading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                    ),
                                  )
                                : const Text(
                                    '完成註冊',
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
        value: _selectedGender,
        decoration: InputDecoration(
          labelText: '性別 *',
          prefixIcon: Icon(Icons.people, color: colorScheme.outline),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        ),
        items: ['male', 'female'].map((v) => DropdownMenuItem(
          value: v,
          child: Text(v == 'male' ? '男' : '女'),
        )).toList(),
        onChanged: (v) => setState(() => _selectedGender = v),
        validator: (v) => v == null ? '請選擇性別' : null,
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
        value: _selectedRegion,
        decoration: InputDecoration(
          labelText: '地區 *',
          prefixIcon: Icon(Icons.location_on, color: colorScheme.outline),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        ),
        items: _taiwanCities.map((v) => DropdownMenuItem(
          value: v,
          child: Text(v),
        )).toList(),
        onChanged: (v) => setState(() => _selectedRegion = v),
        validator: (v) => v == null ? '請選擇地區' : null,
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
