import 'package:dating_app/theme/app_typography.dart';
import '../widgets/avatar_image_picker.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appwrite/appwrite.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/onboarding_access_controller.dart';
import '../services/profile_form_validation.dart';
import '../services/registration_flow.dart';
import '../services/registration_voice_service.dart';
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

@visibleForTesting
bool registrationVoiceQuickFillSupported({
  bool? isWeb,
  TargetPlatform? platform,
}) {
  if (isWeb ?? kIsWeb) return false;
  return switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.windows || TargetPlatform.linux => false,
    _ => true,
  };
}

class RegisterPage extends StatefulWidget {
  final RegistrationVoiceClient? voiceClient;
  final RegistrationFlow? registrationFlow;

  const RegisterPage({super.key, this.voiceClient, this.registrationFlow});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _ageController = TextEditingController();
  final _interestController = TextEditingController();
  final _passwordFocusNode = FocusNode();

  late final RegistrationFlow _registrationFlow;
  AuthService get _authService => _registrationFlow.auth;
  late final RegistrationVoiceClient _voiceClient;
  StreamSubscription<RegistrationVoiceEvent>? _voiceSubscription;
  Timer? _voiceFormSyncDebounce;
  late final AnimationController _voicePulseController;
  late final Animation<double> _voicePulseAnimation;

  String? _selectedGender;
  String? _selectedRegion;
  File? _profileImage;
  Uint8List? _profileImageBytes;
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _applyingVoicePatch = false;
  bool _voiceWasUsed = false;
  int _formRevision = 0;
  RegistrationVoicePhase _voicePhase = RegistrationVoicePhase.idle;
  String _voiceStatus = '點擊麥克風後，可以不照欄位順序說';
  final Set<String> _voiceFilledFields = {};
  final Set<String> _sessionVoiceModifiedFields = {};
  final Map<String, dynamic> _pendingVoiceChanges = {};
  bool _isRestoring = true;
  bool _allowPop = false;
  bool _leaveDialogOpen = false;
  String? _registrationError;
  bool _needsLogin = false;
  RegistrationStage _stage = RegistrationStage.account;
  String _savedForm = '';
  bool get _profileSaved => _registrationFlow.checkpoint?.profileSaved == true;

  String get _formSnapshot => jsonEncode({
    ..._safeVoiceForm(),
    'password': _passwordController.text,
    'photo': _profileImage?.path,
    'hasPhotoBytes': _profileImageBytes != null,
  });
  bool get _hasUnsavedChanges => _formSnapshot != _savedForm;

  bool get _voiceActive => switch (_voicePhase) {
    RegistrationVoicePhase.connecting ||
    RegistrationVoicePhase.listening ||
    RegistrationVoicePhase.processing => true,
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    _registrationFlow = widget.registrationFlow ?? RegistrationFlow();
    _savedForm = _formSnapshot;
    _passwordController.addListener(_noteFormChange);
    unawaited(_restoreRegistration());
    _voiceClient = widget.voiceClient ?? RegistrationVoiceService();
    _voiceSubscription = _voiceClient.events.listen(_handleVoiceEvent);

    _voicePulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _voicePulseAnimation = CurvedAnimation(
      parent: _voicePulseController,
      curve: Curves.easeInOut,
    );

    for (final entry in <TextEditingController, String>{
      _nameController: 'nickname',
      _emailController: 'email',
      _phoneController: 'phone',
      _ageController: 'age',
      _interestController: 'interest',
    }.entries) {
      entry.key.addListener(() => _noteManualEdit(entry.value));
    }
    _passwordFocusNode.addListener(() {
      if (_passwordFocusNode.hasFocus && _voiceActive) {
        unawaited(_voiceClient.stop());
        if (mounted) {
          setState(() {
            _voicePhase = RegistrationVoicePhase.idle;
            _voiceStatus = '已停止錄音；密碼請手動輸入';
            _sessionVoiceModifiedFields.clear();
          });
          _syncVoiceAnimationState();
        }
      }
    });
  }

  void _noteFormChange() {
    if (mounted) setState(() {});
  }

  Future<void> _restoreRegistration() async {
    try {
      final checkpoint = await _registrationFlow.restore();
      if (!mounted || checkpoint == null) return;
      final details = checkpoint.details;
      _applyingVoicePatch = true;
      _emailController.text = details.email;
      _nameController.text = details.name;
      _phoneController.text = details.phone;
      _ageController.text = details.age.toString();
      _interestController.text = details.interest;
      _selectedGender = details.gender;
      _selectedRegion = details.region;
      _stage = checkpoint.profileSaved
          ? RegistrationStage.analysis
          : RegistrationStage.signIn;
      _savedForm = _formSnapshot;
    } catch (_) {
      if (mounted) {
        _registrationError = '暫時無法讀取此裝置上的設定進度。已有帳號可直接回到登入繼續。';
      }
    } finally {
      _applyingVoicePatch = false;
      if (mounted) setState(() => _isRestoring = false);
    }
  }

  Future<void> _requestLeave() async {
    if (_isLoading || _isRestoring || _leaveDialogOpen) return;
    if (_hasUnsavedChanges) {
      _leaveDialogOpen = true;
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('離開目前的填寫內容？'),
          content: Text(
            _registrationFlow.checkpoint == null
                ? '尚未建立帳號，離開後這次填寫的內容會消失。'
                : '帳號已建立，已提交的基本資料會保留在此裝置。這次尚未提交的修改不會保留，密碼也不會儲存。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('繼續填寫'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('離開'),
            ),
          ],
        ),
      );
      _leaveDialogOpen = false;
      if (discard != true || !mounted) return;
    }
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  void _syncVoiceAnimationState() {
    if (!mounted) return;
    if (_voiceActive) {
      if (!_voicePulseController.isAnimating) {
        _voicePulseController.repeat(reverse: true);
      }
    } else {
      if (_voicePulseController.isAnimating ||
          _voicePulseController.value > 0) {
        _voicePulseController.stop();
        _voicePulseController.reset();
      }
      if (_sessionVoiceModifiedFields.isNotEmpty) {
        setState(() {
          _sessionVoiceModifiedFields.clear();
        });
      }
    }
  }

  bool _isVoiceModified(String field) =>
      _voiceActive && _sessionVoiceModifiedFields.contains(field);

  Color? _fieldBorderColor(BuildContext context, String field) {
    if (!_isVoiceModified(field)) return null;
    return Theme.of(context).colorScheme.primary;
  }

  double? _fieldBorderWidth(String field) {
    if (!_isVoiceModified(field)) return null;
    return 2.0;
  }

  Color? _fieldFillColor(BuildContext context, String field) {
    if (!_isVoiceModified(field)) return null;
    return Theme.of(context).colorScheme.primary.withValues(alpha: 0.08);
  }

  List<BoxShadow>? _fieldBoxShadow(BuildContext context, String field) {
    if (!_isVoiceModified(field)) return null;
    final primary = Theme.of(context).colorScheme.primary;
    return [
      BoxShadow(
        color: primary.withValues(alpha: 0.25),
        blurRadius: 8,
        spreadRadius: 0.5,
      ),
    ];
  }

  Map<String, dynamic> _safeVoiceForm() => {
    'nickname': _nameController.text.trim(),
    'email': _emailController.text.trim(),
    'gender': _selectedGender,
    'phone': _phoneController.text.trim(),
    'age': int.tryParse(_ageController.text),
    'region': _selectedRegion,
    'interest': _interestController.text.trim(),
  };

  void _noteManualEdit(String field) {
    if (_applyingVoicePatch) return;
    _formRevision++;
    _voiceFilledFields.remove(field);
    _sessionVoiceModifiedFields.remove(field);
    _pendingVoiceChanges.remove(field);
    if (mounted) setState(() {});
    if (!_voiceActive) return;
    _voiceFormSyncDebounce?.cancel();
    _voiceFormSyncDebounce = Timer(const Duration(milliseconds: 250), () {
      _voiceClient.updateForm(_safeVoiceForm(), _formRevision);
    });
  }

  void _handleVoiceEvent(RegistrationVoiceEvent event) {
    if (!mounted) return;
    if (event.type == 'state') {
      final phaseName = event.data['phase']?.toString();
      final phase = RegistrationVoicePhase.values.where(
        (value) => value.name == phaseName,
      );
      if (phase.isNotEmpty) {
        setState(() {
          _voicePhase = phase.first;
          _voiceStatus = _statusForPhase(
            phase.first,
            event.data['message']?.toString(),
          );
          if (!_voiceActive) {
            _sessionVoiceModifiedFields.clear();
          }
        });
        _syncVoiceAnimationState();
      }
      return;
    }
    if (event.type == 'form_patch') {
      _handleVoicePatch(event);
      return;
    }
    if (event.type == 'error') {
      final message = _voiceErrorMessage(event.data['code']?.toString() ?? '');
      setState(() {
        _voicePhase = RegistrationVoicePhase.failed;
        _voiceStatus = message;
        _sessionVoiceModifiedFields.clear();
      });
      _syncVoiceAnimationState();
      _showSnackBar(message);
      return;
    }
    if (event.type == 'closed') {
      setState(() {
        _voicePhase = RegistrationVoicePhase.idle;
        _voiceStatus = '語音填寫完成，請檢查後再建立帳號';
        _sessionVoiceModifiedFields.clear();
      });
      _syncVoiceAnimationState();
    }
  }

  String _statusForPhase(
    RegistrationVoicePhase phase,
    String? providerMessage,
  ) {
    return switch (phase) {
      RegistrationVoicePhase.idle =>
        _voiceFilledFields.isEmpty ? '點擊麥克風後，可以不照欄位順序說' : '語音填寫完成，請檢查後再建立帳號',
      RegistrationVoicePhase.connecting => providerMessage ?? '正在連線語音服務',
      RegistrationVoicePhase.listening => '正在聆聽，可以繼續說或直接手動修改',
      RegistrationVoicePhase.processing => '正在整理最後的內容',
      RegistrationVoicePhase.failed => providerMessage ?? '語音服務暫時無法使用',
    };
  }

  String _voiceErrorMessage(String code) => switch (code) {
    'microphone_permission_denied' => '未取得麥克風權限，仍可手動填寫',
    'voice_local_rate_limit' || 'local_rate_limit' => '語音使用次數已達目前上限，請手動填寫',
    'provider_unavailable' => '語音服務連線暫時中斷，請再試一次或手動填寫',
    'connection_timeout' => '語音連線逾時，請稍後重試或手動填寫',
    'voice_registration_unavailable' => '語音填寫目前尚未開放',
    _ => '語音服務暫時無法使用，仍可手動填寫',
  };

  void _handleVoicePatch(RegistrationVoiceEvent event) {
    final changes = event.changes;
    if (event.baseRevision != _formRevision) {
      setState(() {
        _pendingVoiceChanges.addAll(changes);
        _voiceStatus = '你剛剛手動修改過資料，請決定是否套用新的語音建議';
      });
    } else {
      _applyVoiceChanges(changes, event.revision);
    }

    final notices = <String>[];
    for (final rejected in event.rejected) {
      notices.add(switch (rejected['code']) {
        'age_out_of_range' => '年齡必須介於 18–120 歲，這次沒有填入',
        'invalid_email' => 'Email 沒有聽清楚，請手動確認',
        'invalid_phone' => '電話格式沒有聽清楚，請手動確認',
        'unsupported_region' => '目前只能填寫台灣縣市',
        _ => '有一個語音欄位無法安全填入',
      });
    }
    if (event.warnings.contains('password_spoken')) {
      notices.add('為了安全，語音不會填入密碼；請改用手動輸入');
    }
    if (event.warnings.contains('district_not_stored')) {
      notices.add('目前地區欄位只保存縣市，不保存鄉鎮區');
    }
    if (event.warnings.contains('unsupported_language')) {
      notices.add('這段語音無法辨識，請重新說一次或手動填寫');
    }
    if (notices.isNotEmpty) _showSnackBar(notices.join('\n'));
  }

  void _applyVoiceChanges(Map<String, dynamic> changes, int revision) {
    _applyingVoicePatch = true;
    setState(() {
      void assign(TextEditingController controller, dynamic value) {
        final text = value?.toString() ?? '';
        controller.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }

      if (changes.containsKey('nickname')) {
        assign(_nameController, changes['nickname']);
      }
      if (changes.containsKey('email')) {
        assign(_emailController, changes['email']);
      }
      if (changes.containsKey('phone')) {
        assign(_phoneController, changes['phone']);
      }
      if (changes.containsKey('age')) assign(_ageController, changes['age']);
      if (changes.containsKey('interest')) {
        assign(_interestController, changes['interest']);
      }
      if (changes.containsKey('gender')) {
        _selectedGender = changes['gender']?.toString();
      }
      if (changes.containsKey('region')) {
        _selectedRegion = changes['region']?.toString();
      }
      _voiceFilledFields.addAll(changes.keys);
      if (_voiceActive) {
        _sessionVoiceModifiedFields.addAll(changes.keys);
      }
      _pendingVoiceChanges.removeWhere((key, _) => changes.containsKey(key));
      if (changes.isNotEmpty) {
        _formRevision = revision > _formRevision ? revision : _formRevision + 1;
      }
      _voiceStatus = changes.isEmpty
          ? _voiceStatus
          : '已更新 ${changes.length} 個欄位，仍可手動修改';
    });
    _applyingVoicePatch = false;
  }

  Future<void> _startVoice() async {
    FocusScope.of(context).unfocus();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        final textTheme = Theme.of(dialogContext).textTheme;
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          title: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.mic_none_rounded,
                  color: colorScheme.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '語音快速填寫',
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: colorScheme.primary.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '可以這樣說',
                        style: textTheme.labelLarge?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '「我叫小歌，25 歲，住台東縣，平常喜歡看電影和打球。」',
                        style: textTheme.bodyMedium?.copyWith(height: 1.45),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _VoiceDialogInfoRow(
                  icon: Icons.edit_note_rounded,
                  text: '暱稱、Email、性別、電話、年齡、地區與興趣都可協助填寫，可以不照欄位順序說',
                ),
                const SizedBox(height: 10),
                const _VoiceDialogInfoRow(
                  icon: Icons.schedule_rounded,
                  text: '每次最多錄音 1 分鐘，送出前都能手動修改',
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 18,
                        color: colorScheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '密碼請使用鍵盤輸入，請不要說出密碼。',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onErrorContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Divider(color: colorScheme.outlineVariant),
                const SizedBox(height: 6),
                Text(
                  '你主動說出的內容與音訊會經由本服務後端傳送至 '
                  'Google AI Studio；免費服務內容可能用於改善 Google 產品。',
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: AppFontSize.small,
                    height: 1.4,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.78),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const Key('voice_consent_accept_button'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('同意並開始'),
            ),
          ],
        );
      },
    );
    if (accepted != true || !mounted) return;
    setState(() {
      _voiceWasUsed = true;
      _pendingVoiceChanges.clear();
      _sessionVoiceModifiedFields.clear();
    });
    await _voiceClient.start(form: _safeVoiceForm(), revision: _formRevision);
  }

  void _applyPendingVoiceChanges() {
    if (_pendingVoiceChanges.isEmpty) return;
    final changes = Map<String, dynamic>.from(_pendingVoiceChanges);
    _applyVoiceChanges(changes, _formRevision + 1);
    _voiceClient.updateForm(_safeVoiceForm(), _formRevision);
  }

  Future<void> _pickImage() async {
    final pickedFile = await pickAvatarImage(context);

    if (pickedFile == null) return;
    if (kIsWeb) {
      final bytes = await pickedFile.readAsBytes();
      setState(() => _profileImageBytes = bytes);
    } else {
      setState(() => _profileImage = File(pickedFile.path));
    }
  }

  Future<void> _register() async {
    if (_isLoading || _isRestoring) return;
    if (_voiceActive) await _voiceClient.stop();
    if (!mounted) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selectedGender == null || _selectedRegion == null) {
      setState(
        () => _registrationError = _selectedGender == null ? '請選擇性別' : '請選擇地區',
      );
      _showSnackBar(_registrationError!);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _registrationError = null;
      _needsLogin = false;
    });
    try {
      final outcome = await _registrationFlow.submit(
        details: RegistrationDetails(
          email: _emailController.text.trim(),
          name: _nameController.text.trim(),
          gender: _selectedGender!,
          phone: _phoneController.text.trim(),
          age: int.parse(_ageController.text.trim()),
          region: _selectedRegion!,
          interest: _interestController.text.trim(),
        ),
        password: _passwordController.text,
        uploadPhoto: _profileImage != null || _profileImageBytes != null
            ? (userId) async {
                final file = kIsWeb
                    ? await _authService.uploadProfilePhotoBytes(
                        userId,
                        _profileImageBytes!,
                        filename: 'profile_$userId.jpg',
                      )
                    : await _authService.uploadProfilePhoto(
                        userId,
                        _profileImage!.path,
                      );
                return file.$id;
              }
            : null,
        onStage: (stage) {
          if (mounted) setState(() => _stage = stage);
        },
      );
      if (!mounted) return;
      _savedForm = _formSnapshot;
      if (outcome.photoUploadFailed) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Text('帳號與基本資料已建立'),
            content: const Text('照片這次沒有上傳成功。你可以先繼續，稍後到個人資料重新選擇照片。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('繼續認識阿月'),
              ),
            ],
          ),
        );
      }
      if (!mounted) return;
      OnboardingAccessController.instance.requireFor(outcome.userId);
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const AuthenticatedEntryGate()),
        (_) => false,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (error is RegistrationFlowException) {
          _registrationError = error.message;
          _needsLogin = error.needsLogin;
        } else if (_registrationFlow.checkpoint != null) {
          _registrationError = error is AppwriteException && error.code == 401
              ? '帳號已建立。請確認密碼後繼續完成設定。'
              : '帳號已建立，後續設定暫時沒有完成。請檢查網路後按「繼續完成設定」，不會重新建立帳號。';
        } else {
          _registrationError = error is AppwriteException && error.code == 429
              ? '嘗試次數過多，請稍後再試。'
              : '目前無法確認帳號是否建立成功。請檢查網路後重試；若 Email 已有帳號，請回到登入繼續。';
        }
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildVoiceAssistantCard(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final listening = _voicePhase == RegistrationVoicePhase.listening;
    final busy =
        _voicePhase == RegistrationVoicePhase.connecting ||
        _voicePhase == RegistrationVoicePhase.processing;
    final showSessionDetails =
        _voiceWasUsed &&
        (_voiceActive ||
            _voicePhase == RegistrationVoicePhase.failed ||
            _pendingVoiceChanges.isNotEmpty);

    return GlassCard(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colorScheme.primary.withValues(alpha: 0.12),
                  colorScheme.secondary.withValues(alpha: 0.06),
                ],
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colorScheme.primary.withValues(alpha: 0.15),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: colorScheme.surface.withValues(alpha: 0.85),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colorScheme.primary.withValues(alpha: 0.16),
                    ),
                  ),
                  child: Icon(
                    listening
                        ? Icons.graphic_eq_rounded
                        : Icons.mic_none_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '語音快速填寫',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: AppFontSize.medium,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '說出基本資料，系統會協助填入表單',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: AppFontSize.small,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (showSessionDetails) ...[
            const SizedBox(height: 8),
            AnimatedContainer(
              key: const Key('voice_status_panel'),
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: listening
                    ? colorScheme.primary.withValues(alpha: 0.10)
                    : colorScheme.surface.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  if (busy)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(
                      listening
                          ? Icons.hearing_rounded
                          : Icons.info_outline_rounded,
                      size: 15,
                      color: colorScheme.primary,
                    ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _voiceStatus,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: AppFontSize.small,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_pendingVoiceChanges.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              key: const Key('voice_pending_suggestion'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: colorScheme.tertiaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '你剛剛手動修改過欄位，是否套用新的語音建議？',
                    style: TextStyle(
                      fontSize: AppFontSize.small,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      TextButton(
                        key: const Key('voice_apply_suggestion_button'),
                        onPressed: _applyPendingVoiceChanges,
                        child: const Text('套用建議'),
                      ),
                      TextButton(
                        onPressed: () => setState(_pendingVoiceChanges.clear),
                        child: const Text('忽略'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Center(
            child: GlowButton(
              key: const Key('registration_voice_button'),
              height: 32,
              radius: 10,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              outlined: listening,
              icon: listening ? Icons.stop_rounded : Icons.mic_rounded,
              onPressed: busy
                  ? null
                  : listening
                  ? () => unawaited(_voiceClient.stop())
                  : _startVoice,
              child: Text(
                listening
                    ? '停止並整理資料'
                    : _voiceWasUsed
                    ? '再次使用語音'
                    : '查看說明並開始',
                style: const TextStyle(
                  fontSize: AppFontSize.small,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVoiceUsageSummary(BuildContext context) {
    if (!_voiceWasUsed) return const SizedBox.shrink();
    final count = _voiceFilledFields.length;
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('voice_usage_summary'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        count == 0
            ? '已使用語音協助填寫，送出前請確認所有資料。'
            : '語音已協助填入 $count 個欄位，送出前請確認；仍可手動修改。',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop:
          _allowPop || (!_isLoading && !_isRestoring && !_hasUnsavedChanges),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_requestLeave());
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: _isRestoring
            ? const Center(child: CircularProgressIndicator())
            : AbsorbPointer(
                absorbing: _isLoading,
                child: DreamyBackground(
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
                                    onPressed: _requestLeave,
                                    icon: Icon(
                                      Icons.arrow_back_ios_new_rounded,
                                      color: DreamyColors.textPrimaryColor(
                                        context,
                                      ),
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
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        fontSize: AppFontSize.large,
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
                            const SizedBox(height: 12),
                            const Text(
                              '① 建立帳號與基本資料　→　② 阿月初次對話　→　開始探索',
                              textAlign: TextAlign.center,
                            ),
                            if (_registrationFlow.checkpoint != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _profileSaved
                                    ? '帳號與基本資料已建立，接著只需準備初次對話。資料若需修改，可以稍後到個人資料編輯。'
                                    : '帳號已建立。請確認資料並輸入密碼，接續完成設定；密碼不會儲存在此裝置。',
                                key: const Key('registration_resume_notice'),
                                textAlign: TextAlign.center,
                              ),
                            ],
                            const SizedBox(height: 14),
                            if (!_profileSaved)
                              Center(
                                child: Stack(
                                  children: [
                                    PressableScale(
                                      onTap: _pickImage,
                                      child: GlowAvatar(
                                        size: 78,
                                        image: kIsWeb
                                            ? (_profileImageBytes != null
                                                  ? MemoryImage(
                                                      _profileImageBytes!,
                                                    )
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
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        child: const Icon(
                                          Icons.camera_alt,
                                          size: 14,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (_registrationFlow.checkpoint == null &&
                                registrationVoiceQuickFillSupported()) ...[
                              const SizedBox(height: 10),
                              _buildVoiceAssistantCard(context),
                              const SizedBox(height: 10),
                            ],
                            AnimatedBuilder(
                              animation: _voicePulseAnimation,
                              builder: (context, child) {
                                final colorScheme = Theme.of(
                                  context,
                                ).colorScheme;
                                final t = _voicePulseAnimation.value;

                                final Border? animatedBorder = _voiceActive
                                    ? Border.all(
                                        color: Color.lerp(
                                          colorScheme.primary.withValues(
                                            alpha: 0.45,
                                          ),
                                          colorScheme.primary.withValues(
                                            alpha: 0.95,
                                          ),
                                          t,
                                        )!,
                                        width: 1.8 + 0.8 * t,
                                      )
                                    : null;

                                final Color? animatedCardColor = _voiceActive
                                    ? Color.lerp(
                                        DreamyColors.surface(context),
                                        colorScheme.primary.withValues(
                                          alpha: 0.08,
                                        ),
                                        0.5 + 0.5 * t,
                                      )
                                    : null;

                                final List<BoxShadow>? animatedShadow =
                                    _voiceActive
                                    ? [
                                        BoxShadow(
                                          color: colorScheme.primary.withValues(
                                            alpha: 0.12 + 0.16 * t,
                                          ),
                                          blurRadius: 16 + 10 * t,
                                          spreadRadius: 1 + 1.5 * t,
                                        ),
                                        ...DreamyColors.cardShadow(context),
                                      ]
                                    : null;

                                return GlassCard(
                                  key: const Key('registration_form_card'),
                                  radius: 20,
                                  padding: const EdgeInsets.all(14),
                                  border: animatedBorder,
                                  color: animatedCardColor,
                                  boxShadow: animatedShadow,
                                  child: child!,
                                );
                              },
                              child: Column(
                                children: [
                                  if (_voiceActive) ...[
                                    _buildVoiceActivePill(context),
                                    const SizedBox(height: 10),
                                  ],
                                  if (!_profileSaved)
                                    AnimatedInputField(
                                      key: const Key('name_field'),
                                      controller: _nameController,
                                      label: '暱稱',
                                      prefixIcon: Icons.person_outline,
                                      borderColor: _fieldBorderColor(
                                        context,
                                        'nickname',
                                      ),
                                      borderWidth: _fieldBorderWidth(
                                        'nickname',
                                      ),
                                      fillColor: _fieldFillColor(
                                        context,
                                        'nickname',
                                      ),
                                      boxShadow: _fieldBoxShadow(
                                        context,
                                        'nickname',
                                      ),
                                      validator: ProfileFormValidation.name,
                                    ),
                                  const SizedBox(height: 10),
                                  if (_registrationFlow.checkpoint != null)
                                    InputDecorator(
                                      decoration: const InputDecoration(
                                        labelText: 'Email（帳號已建立）',
                                      ),
                                      child: Text(
                                        _registrationFlow
                                            .checkpoint!
                                            .details
                                            .email,
                                      ),
                                    )
                                  else
                                    AnimatedInputField(
                                      key: const Key('email_field'),
                                      controller: _emailController,
                                      label: 'Email',
                                      prefixIcon: Icons.alternate_email,
                                      keyboardType: TextInputType.emailAddress,
                                      borderColor: _fieldBorderColor(
                                        context,
                                        'email',
                                      ),
                                      borderWidth: _fieldBorderWidth('email'),
                                      fillColor: _fieldFillColor(
                                        context,
                                        'email',
                                      ),
                                      boxShadow: _fieldBoxShadow(
                                        context,
                                        'email',
                                      ),
                                      validator: (v) {
                                        if (v?.isEmpty ?? true) {
                                          return '請輸入 Email';
                                        }
                                        if (!v!.contains('@')) {
                                          return 'Email 格式不太對';
                                        }
                                        return null;
                                      },
                                    ),
                                  const SizedBox(height: 10),
                                  AnimatedInputField(
                                    key: const Key('password_field'),
                                    controller: _passwordController,
                                    focusNode: _passwordFocusNode,
                                    label: '密碼',
                                    prefixIcon: Icons.lock_outline,
                                    suffixIcon: _obscurePassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    onSuffixTap: () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    ),
                                    obscureText: _obscurePassword,
                                    validator: (v) {
                                      if (v?.isEmpty ?? true) return '請輸入密碼';
                                      if (v!.length < 8) return '密碼至少 8 個字';
                                      return null;
                                    },
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: 4,
                                      left: 4,
                                    ),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        '密碼只能手動輸入，至少 8 個字，不會儲存於設定草稿',
                                        style: TextStyle(
                                          fontSize: AppFontSize.small,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.error,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  if (!_profileSaved) ...[
                                    _buildGenderDropdown(),
                                    const SizedBox(height: 10),
                                    AnimatedInputField(
                                      key: const Key('phone_field'),
                                      controller: _phoneController,
                                      label: '電話',
                                      prefixIcon: Icons.phone_outlined,
                                      keyboardType: TextInputType.phone,
                                      borderColor: _fieldBorderColor(
                                        context,
                                        'phone',
                                      ),
                                      borderWidth: _fieldBorderWidth('phone'),
                                      fillColor: _fieldFillColor(
                                        context,
                                        'phone',
                                      ),
                                      boxShadow: _fieldBoxShadow(
                                        context,
                                        'phone',
                                      ),
                                      validator: ProfileFormValidation.phone,
                                    ),
                                    const SizedBox(height: 10),
                                    AnimatedInputField(
                                      key: const Key('age_field'),
                                      controller: _ageController,
                                      label: '年齡',
                                      prefixIcon: Icons.cake_outlined,
                                      keyboardType: TextInputType.number,
                                      borderColor: _fieldBorderColor(
                                        context,
                                        'age',
                                      ),
                                      borderWidth: _fieldBorderWidth('age'),
                                      fillColor: _fieldFillColor(
                                        context,
                                        'age',
                                      ),
                                      boxShadow: _fieldBoxShadow(
                                        context,
                                        'age',
                                      ),
                                      validator: ProfileFormValidation.age,
                                    ),
                                    const SizedBox(height: 10),
                                    _buildRegionDropdown(),
                                    const SizedBox(height: 10),
                                    AnimatedInputField(
                                      key: const Key('interest_field'),
                                      controller: _interestController,
                                      label: '平常的興趣與休閒活動',
                                      hint: '例如：平常喜歡看電影、爬山或做甜點',
                                      prefixIcon: Icons.interests_outlined,
                                      borderColor: _fieldBorderColor(
                                        context,
                                        'interest',
                                      ),
                                      borderWidth: _fieldBorderWidth(
                                        'interest',
                                      ),
                                      fillColor: _fieldFillColor(
                                        context,
                                        'interest',
                                      ),
                                      boxShadow: _fieldBoxShadow(
                                        context,
                                        'interest',
                                      ),
                                      validator: (v) =>
                                          v?.trim().isEmpty ?? true
                                          ? '請分享一項平常喜歡做的事'
                                          : null,
                                    ),
                                  ],
                                  _buildVoiceUsageSummary(context),
                                  if (_registrationError != null) ...[
                                    const SizedBox(height: 12),
                                    Text(
                                      _registrationError!,
                                      key: const Key('registration_error'),
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                    if (_needsLogin)
                                      TextButton(
                                        onPressed: _requestLeave,
                                        child: const Text('回到登入繼續'),
                                      ),
                                  ],
                                  if (_isLoading) ...[
                                    const SizedBox(height: 12),
                                    Text(switch (_stage) {
                                      RegistrationStage.account => '正在建立帳號…',
                                      RegistrationStage.signIn =>
                                        '帳號已建立，正在確認登入…',
                                      RegistrationStage.profile => '正在儲存基本資料…',
                                      RegistrationStage.analysis =>
                                        '基本資料已完成，正在準備阿月初次對話…',
                                      RegistrationStage.complete =>
                                        '基本資料已完成，即將開始初次對話…',
                                    }, key: const Key('registration_stage')),
                                  ],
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
                                              color:
                                                  DreamyColors.brandForeground(
                                                    context,
                                                  ),
                                            ),
                                          )
                                        : Text(
                                            _registrationFlow.checkpoint == null
                                                ? '建立帳號'
                                                : '繼續完成設定',
                                          ),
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
      ),
    );
  }

  Widget _buildVoiceActivePill(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('voice_active_indicator_pill'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.28),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.graphic_eq_rounded, size: 16, color: colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            '語音填寫中（直接說出內容即可協助填入）',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w700,
              fontSize: AppFontSize.small,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGenderDropdown() {
    return OtterDropdownField<String>(
      key: const Key('gender_dropdown'),
      value: _selectedGender,
      labelText: '性別',
      prefixIcon: Icons.people_outline,
      hintText: '請選擇性別',
      borderColor: _fieldBorderColor(context, 'gender'),
      borderWidth: _fieldBorderWidth('gender'),
      fillColor: _fieldFillColor(context, 'gender'),
      boxShadow: _fieldBoxShadow(context, 'gender'),
      items: const [
        DropdownMenuItem(value: 'male', child: Text('男')),
        DropdownMenuItem(value: 'female', child: Text('女')),
      ],
      onChanged: (v) {
        setState(() => _selectedGender = v);
        _noteManualEdit('gender');
      },
      validator: (value) => value == null ? '請選擇性別' : null,
    );
  }

  Widget _buildRegionDropdown() {
    return OtterDropdownField<String>(
      key: const Key('region_dropdown'),
      value: _selectedRegion,
      labelText: '地區',
      prefixIcon: Icons.location_on_outlined,
      hintText: '請選擇地區',
      borderColor: _fieldBorderColor(context, 'region'),
      borderWidth: _fieldBorderWidth('region'),
      fillColor: _fieldFillColor(context, 'region'),
      boxShadow: _fieldBoxShadow(context, 'region'),
      items: _taiwanCities
          .map((v) => DropdownMenuItem(value: v, child: Text(v)))
          .toList(),
      onChanged: (v) {
        setState(() => _selectedRegion = v);
        _noteManualEdit('region');
      },
      validator: (value) => value == null ? '請選擇地區' : null,
    );
  }

  @override
  void dispose() {
    _voiceFormSyncDebounce?.cancel();
    unawaited(_voiceSubscription?.cancel());
    unawaited(_voiceClient.dispose());
    _voicePulseController.dispose();
    _passwordFocusNode.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    _interestController.dispose();
    super.dispose();
  }
}

class _VoiceDialogInfoRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _VoiceDialogInfoRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: colorScheme.primary),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.4),
          ),
        ),
      ],
    );
  }
}
