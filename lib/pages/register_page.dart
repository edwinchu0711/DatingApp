import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/auth_service.dart';
import '../services/matchmaking_api_service.dart';
import '../widgets/custom_widgets.dart';
import 'personality_chat_page.dart';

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
  final _interestController = TextEditingController();

  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();
  final ImagePicker _picker = ImagePicker();

  String? _selectedGender;
  String? _selectedRegion;
  File? _profileImage;
  bool _isLoading = false;
  bool _obscurePassword = true;

  Future<void> _pickImage() async {
    final pickedFile = await _picker.pickImage(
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
        debugPrint('Auto-login failed: $e');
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
          debugPrint('Photo upload failed: $e');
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
        interest: _interestController.text.trim(),
      );
      await _matchmakingService.initializeBigFiveProfile(
        userId: userId,
        initialInterest: _interestController.text.trim(),
      );

      if (mounted) {
        _showSnackBar('帳號建立完成，接著讓阿月更懂你。');
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => PersonalityChatPage(
              forceOnboarding: true,
              initialInterest: _interestController.text.trim(),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) _showSnackBar('註冊失敗：$e');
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
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(),
      body: DreamyBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  Text(
                    '建立你的資料',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '先留下基本線索，AI 會用聊天把你理解得更完整。',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 26),
                  Center(
                    child: Stack(
                      children: [
                        PressableScale(
                          onTap: _pickImage,
                          child: GlowAvatar(
                            size: 118,
                            image: _profileImage != null
                                ? FileImage(_profileImage!)
                                : null,
                            fallbackIcon: Icons.person,
                            useOtterMascot: false,
                          ),
                        ),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: GlowButton(
                            key: const Key('photo_picker_button'),
                            onPressed: _pickImage,
                            height: 42,
                            radius: DreamyColors.isPixelSnes(context) ? 0 : 22,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: const Icon(Icons.camera_alt, size: 19),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  GlassCard(
                    radius: 28,
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      children: [
                        AnimatedInputField(
                          key: const Key('name_field'),
                          controller: _nameController,
                          label: '暱稱',
                          prefixIcon: Icons.person_outline,
                          validator: (v) => v?.isEmpty ?? true ? '請輸入暱稱' : null,
                        ),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          controller: _emailController,
                          label: 'Email',
                          prefixIcon: Icons.alternate_email,
                          keyboardType: TextInputType.emailAddress,
                          validator: (v) {
                            if (v?.isEmpty ?? true) return '請輸入 Email';
                            if (!v!.contains('@')) return 'Email 格式不太對';
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          controller: _passwordController,
                          label: '密碼',
                          prefixIcon: Icons.lock_outline,
                          suffixIcon: _obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          onSuffixTap: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                          obscureText: _obscurePassword,
                          validator: (v) {
                            if (v?.isEmpty ?? true) return '請輸入密碼';
                            if (v!.length < 8) return '密碼至少 8 個字';
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildGenderDropdown(),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          controller: _phoneController,
                          label: '電話',
                          prefixIcon: Icons.phone_outlined,
                          keyboardType: TextInputType.phone,
                          validator: (v) => v?.isEmpty ?? true ? '請輸入電話' : null,
                        ),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          key: const Key('age_field'),
                          controller: _ageController,
                          label: '年齡',
                          prefixIcon: Icons.cake_outlined,
                          keyboardType: TextInputType.number,
                          validator: (v) {
                            if (v?.isEmpty ?? true) return '請輸入年齡';
                            final age = int.tryParse(v!);
                            if (age == null || age < 18 || age > 120) {
                              return '年齡需介於 18-120';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildRegionDropdown(),
                        const SizedBox(height: 16),
                        AnimatedInputField(
                          controller: _interestController,
                          label: '最近在意的事',
                          hint: '寫一點你希望被懂的地方',
                          prefixIcon: Icons.interests_outlined,
                          validator: (v) =>
                              v?.trim().isEmpty ?? true ? '請留一點線索給 AI' : null,
                        ),
                        const SizedBox(height: 24),
                        GlowButton(
                          key: const Key('register_button'),
                          onPressed: _isLoading ? null : _register,
                          child: _isLoading
                              ? SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: DreamyColors.brandForeground(
                                      context,
                                    ),
                                  ),
                                )
                              : const Text('建立帳號'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGenderDropdown() {
    return DropdownButtonFormField<String>(
      key: const Key('gender_dropdown'),
      initialValue: _selectedGender,
      dropdownColor: DreamyColors.surface2(context),
      style: TextStyle(color: DreamyColors.textPrimaryColor(context)),
      decoration: const InputDecoration(
        labelText: '性別',
        prefixIcon: Icon(Icons.people_outline),
      ),
      items: const [
        DropdownMenuItem(value: 'male', child: Text('男')),
        DropdownMenuItem(value: 'female', child: Text('女')),
      ],
      onChanged: (v) => setState(() => _selectedGender = v),
    );
  }

  Widget _buildRegionDropdown() {
    return DropdownButtonFormField<String>(
      key: const Key('region_dropdown'),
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
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    _interestController.dispose();
    _matchmakingService.dispose();
    super.dispose();
  }
}
