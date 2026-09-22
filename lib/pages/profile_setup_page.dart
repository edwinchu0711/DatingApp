import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/onboarding_access_controller.dart';
import '../services/profile_form_validation.dart';
import '../services/registration_flow.dart';
import '../widgets/authenticated_entry_gate.dart';
import '../widgets/custom_widgets.dart';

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
  late final RegistrationFlow _registrationFlow;

  String? _selectedGender;
  String? _selectedRegion;
  bool _isLoading = false;
  bool _isRestoring = true;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _registrationFlow = RegistrationFlow(auth: _authService);
    if (widget.name != null) _nameController.text = widget.name!;
    _restoreProfileDraft();
  }

  Future<void> _restoreProfileDraft() async {
    try {
      final checkpoint = await _registrationFlow.restore();
      if (!mounted || checkpoint?.userId != widget.userId) return;
      final details = checkpoint!.details;
      _nameController.text = details.name;
      _phoneController.text = details.phone;
      _ageController.text = details.age.toString();
      _interestController.text = details.interest;
      _selectedGender = details.gender;
      _selectedRegion = details.region;
    } catch (_) {
      if (mounted) _saveError = '此裝置的資料草稿暫時無法讀取，仍可重新填寫基本資料。';
    } finally {
      if (mounted) setState(() => _isRestoring = false);
    }
  }

  Future<void> _saveProfile() async {
    if (_isLoading || _isRestoring) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selectedGender == null) {
      _showSnackBar('請選擇性別');
      return;
    }
    if (_selectedRegion == null) {
      _showSnackBar('請選擇地區');
      return;
    }

    setState(() {
      _isLoading = true;
      _saveError = null;
    });
    try {
      final outcome = await _registrationFlow.completeProfile(
        userId: widget.userId,
        details: RegistrationDetails(
          email: widget.email,
          name: _nameController.text.trim(),
          gender: _selectedGender!,
          phone: _phoneController.text.trim(),
          age: int.parse(_ageController.text.trim()),
          region: _selectedRegion!,
          interest: _interestController.text.trim(),
        ),
      );
      if (mounted && outcome.photoUploadFailed) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('基本資料已建立'),
            content: const Text('先前選擇的照片尚未上傳成功，稍後可到個人資料重新選擇照片。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('繼續'),
              ),
            ],
          ),
        );
      }
      if (!mounted) return;
      OnboardingAccessController.instance.requireFor(widget.userId);

      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (context) => const AuthenticatedEntryGate(),
          ),
          (_) => false,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _saveError = _registrationFlow.checkpoint?.profileSaved == true
              ? '基本資料已儲存，阿月初次對話暫時還沒準備完成。請重試，不用重新填寫。'
              : '帳號已建立，基本資料暫時無法完成。這次填寫仍保留在畫面，請檢查網路後重試。',
        );
      }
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
      body: _isRestoring
          ? const Center(child: CircularProgressIndicator())
          : AbsorbPointer(
              absorbing: _isLoading,
              child: DreamyBackground(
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
                            '先讓 阿月認識你',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '帳號已建立 → 完成基本資料 → 阿月初次對話',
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
                                if (_registrationFlow
                                        .checkpoint
                                        ?.profileSaved !=
                                    true) ...[
                                  AnimatedInputField(
                                    controller: _nameController,
                                    label: '暱稱',
                                    prefixIcon: Icons.person_outline,
                                    validator: ProfileFormValidation.name,
                                  ),
                                  const SizedBox(height: 16),
                                  _buildGenderDropdown(),
                                  const SizedBox(height: 16),
                                  AnimatedInputField(
                                    controller: _phoneController,
                                    label: '電話',
                                    prefixIcon: Icons.phone_outlined,
                                    keyboardType: TextInputType.phone,
                                    validator: ProfileFormValidation.phone,
                                  ),
                                  const SizedBox(height: 16),
                                  AnimatedInputField(
                                    controller: _ageController,
                                    label: '年齡',
                                    prefixIcon: Icons.cake_outlined,
                                    keyboardType: TextInputType.number,
                                    validator: ProfileFormValidation.age,
                                  ),
                                  const SizedBox(height: 16),
                                  _buildRegionDropdown(),
                                  const SizedBox(height: 16),
                                  AnimatedInputField(
                                    controller: _interestController,
                                    label: '平常的興趣與休閒活動',
                                    hint: '例如：平常喜歡看電影、爬山或做甜點',
                                    prefixIcon: Icons.interests_outlined,
                                    validator: (v) => v?.trim().isEmpty ?? true
                                        ? '請留一點線索給 AI'
                                        : null,
                                  ),
                                ],
                                if (_saveError != null) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    _saveError!,
                                    style: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                    ),
                                  ),
                                ],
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
                                      : const Text('儲存資料並開始初次對話'),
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
            ),
    );
  }

  Widget _buildGenderDropdown() {
    return OtterDropdownField<String>(
      value: _selectedGender,
      labelText: '性別 *',
      prefixIcon: Icons.people_outline,
      hintText: '請選擇性別',
      items: const [
        DropdownMenuItem(value: 'male', child: Text('男')),
        DropdownMenuItem(value: 'female', child: Text('女')),
      ],
      onChanged: (v) => setState(() => _selectedGender = v),
      validator: (v) => v == null ? '請選擇性別' : null,
    );
  }

  Widget _buildRegionDropdown() {
    return OtterDropdownField<String>(
      value: _selectedRegion,
      labelText: '地區 *',
      prefixIcon: Icons.location_on_outlined,
      hintText: '請選擇地區',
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
    super.dispose();
  }
}
