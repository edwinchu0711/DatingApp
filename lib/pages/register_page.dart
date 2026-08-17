import 'dart:io';

import 'package:flutter/foundation.dart';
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
  Uint8List? _profileImageBytes;
  bool _isLoading = false;
  bool _obscurePassword = true;

  Future<void> _pickImage() async {
    final pickedFile = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 85,
    );

    if (pickedFile == null) return;
    if (kIsWeb) {
      final bytes = await pickedFile.readAsBytes();
      setState(() => _profileImageBytes = bytes);
    } else {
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
      final profileImageBytes = _profileImageBytes;
      if (_profileImage != null || profileImageBytes != null) {
        try {
          final file = kIsWeb
              ? await _authService.uploadProfilePhotoBytes(
                  userId,
                  profileImageBytes!,
                  filename: 'profile_$userId.jpg',
                )
              : await _authService.uploadProfilePhoto(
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
      body: DreamyBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: Icon(
                            Icons.arrow_back_ios_new_rounded,
                            color: DreamyColors.textPrimaryColor(context),
                            size: 20,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 40,
                            minHeight: 40,
                          ),
                        ),
                      ),
                      Text(
                        '建立你的資料',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontWeight: FontWeight.bold,
                              fontSize: 22,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '先留下基本線索，\nAI 會用聊天把你理解得更完整',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: Stack(
                      children: [
                        PressableScale(
                          onTap: _pickImage,
                          child: GlowAvatar(
                            size: 78,
                            image: kIsWeb
                                ? (_profileImageBytes != null
                                      ? MemoryImage(_profileImageBytes!)
                                      : null)
                                : (_profileImage != null
                                      ? FileImage(_profileImage!)
                                      : null),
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
                            height: 30,
                            radius: 15,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: const Icon(Icons.camera_alt, size: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  GlassCard(
                    radius: 20,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        AnimatedInputField(
                          key: const Key('name_field'),
                          controller: _nameController,
                          label: '暱稱',
                          prefixIcon: Icons.person_outline,
                          validator: (v) => v?.isEmpty ?? true ? '請輸入暱稱' : null,
                        ),
                        const SizedBox(height: 10),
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
                        const SizedBox(height: 10),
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
                        const SizedBox(height: 10),
                        _buildGenderDropdown(),
                        const SizedBox(height: 10),
                        AnimatedInputField(
                          controller: _phoneController,
                          label: '電話',
                          prefixIcon: Icons.phone_outlined,
                          keyboardType: TextInputType.phone,
                          validator: (v) => v?.isEmpty ?? true ? '請輸入電話' : null,
                        ),
                        const SizedBox(height: 10),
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
                        const SizedBox(height: 10),
                        _buildRegionDropdown(),
                        const SizedBox(height: 10),
                        AnimatedInputField(
                          controller: _interestController,
                          label: '最近在意的事',
                          hint: '寫一點你希望被懂的地方',
                          prefixIcon: Icons.interests_outlined,
                          validator: (v) =>
                              v?.trim().isEmpty ?? true ? '請留一點線索給 AI' : null,
                        ),
                        const SizedBox(height: 14),
                        GlowButton(
                          key: const Key('register_button'),
                          height: 42,
                          radius: 14,
                          onPressed: _isLoading ? null : _register,
                          child: _isLoading
                              ? SizedBox(
                                  height: 16,
                                  width: 16,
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
      style: TextStyle(
        color: DreamyColors.textPrimaryColor(context),
        fontSize: 14,
      ),
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        labelText: '性別',
        labelStyle: TextStyle(
          fontSize: 13,
          color: DreamyColors.textSubColor(context),
        ),
        prefixIcon: const Icon(Icons.people_outline, size: 18),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 36,
        ),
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
      style: TextStyle(
        color: DreamyColors.textPrimaryColor(context),
        fontSize: 14,
      ),
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        labelText: '地區',
        labelStyle: TextStyle(
          fontSize: 13,
          color: DreamyColors.textSubColor(context),
        ),
        prefixIcon: const Icon(Icons.location_on_outlined, size: 18),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 36,
        ),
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
