import 'package:flutter/material.dart';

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
  final _interestController = TextEditingController();
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();

  String? _selectedGender;
  String? _selectedRegion;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.name != null) _nameController.text = widget.name!;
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
        interest: _interestController.text.trim(),
      );
      await _matchmakingService.initializeBigFiveProfile(
        userId: widget.userId,
        initialInterest: _interestController.text.trim(),
      );

      if (mounted) {
        _showSnackBar('你的第一層資料已建立。');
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
      if (mounted) _showSnackBar('建立失敗：$e');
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
      appBar: AppBar(
        title: const Text('建立個性分析'),
        automaticallyImplyLeading: false,
      ),
      body: DreamyBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 58, 24, 32),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  const GlowAvatar(
                    size: 94,
                    fallbackIcon: Icons.person_add_alt_1,
                    glowColor: DreamyColors.accent,
                    useOtterMascot: false,
                  ),
                  const SizedBox(height: 22),
                  Text(
                    '先讓 AI 認識你',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '不用完美介紹自己，留下足夠的線索就好。',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.email,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 28),
                  GlassCard(
                    radius: 28,
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      children: [
                        AnimatedInputField(
                          controller: _nameController,
                          label: '暱稱',
                          prefixIcon: Icons.person_outline,
                          validator: (v) => v?.isEmpty ?? true ? '請輸入暱稱' : null,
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
                          hint: '例如：慢熟、旅行、想找能深聊的人',
                          prefixIcon: Icons.interests_outlined,
                          validator: (v) =>
                              v?.trim().isEmpty ?? true ? '請留一點線索給 AI' : null,
                        ),
                        const SizedBox(height: 24),
                        GlowButton(
                          onPressed: _isLoading ? null : _saveProfile,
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
                              : const Text('開始建立分析'),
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
      initialValue: _selectedGender,
      dropdownColor: DreamyColors.surface2(context),
      style: TextStyle(color: DreamyColors.textPrimaryColor(context)),
      decoration: const InputDecoration(
        labelText: '性別 *',
        prefixIcon: Icon(Icons.people_outline),
      ),
      items: const [
        DropdownMenuItem(value: 'male', child: Text('男')),
        DropdownMenuItem(value: 'female', child: Text('女')),
      ],
      onChanged: (v) => setState(() => _selectedGender = v),
      validator: (v) => v == null ? '請選擇性別' : null,
    );
  }

  Widget _buildRegionDropdown() {
    return DropdownButtonFormField<String>(
      initialValue: _selectedRegion,
      dropdownColor: DreamyColors.surface2(context),
      style: TextStyle(color: DreamyColors.textPrimaryColor(context)),
      decoration: const InputDecoration(
        labelText: '地區 *',
        prefixIcon: Icon(Icons.location_on_outlined),
      ),
      items: _taiwanCities
          .map((v) => DropdownMenuItem(value: v, child: Text(v)))
          .toList(),
      onChanged: (v) => setState(() => _selectedRegion = v),
      validator: (v) => v == null ? '請選擇地區' : null,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    _interestController.dispose();
    _matchmakingService.dispose();
    super.dispose();
  }
}
