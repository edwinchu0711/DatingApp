import 'package:dating_app/theme/app_typography.dart';
import 'dart:async';

import 'package:appwrite/appwrite.dart';
import 'package:flutter/material.dart';

import '../services/appwrite_config.dart';
import '../services/auth_service.dart';
import '../services/matchmaking_api_service.dart';
import '../services/onboarding_access_controller.dart';
import '../services/push_notification_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import 'main_page.dart';
import 'personality_chat_page.dart';
import 'profile_setup_page.dart';
import 'register_page.dart';

class LoginPage extends StatefulWidget {
  final AuthService? authService;
  final Future<void> Function()? onAuthenticated;
  final MatchmakingApiService? matchmakingService;

  const LoginPage({
    super.key,
    this.authService,
    this.onAuthenticated,
    this.matchmakingService,
  });

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  late final AuthService _authService;

  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _credentialError;
  String? _formError;
  String? _pingResult;
  bool _pingSuccess = false;

  late final AnimationController _logoController;
  late final Animation<double> _logoPulse;

  @override
  void initState() {
    super.initState();
    _authService = widget.authService ?? AuthService();
    _logoController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
    _logoPulse = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(parent: _logoController, curve: Curves.easeInOut),
    );
    _emailController.addListener(_clearLoginErrors);
    _passwordController.addListener(_clearLoginErrors);
  }

  Future<void> _login() async {
    if (_credentialError != null || _formError != null) {
      setState(() {
        _credentialError = null;
        _formError = null;
      });
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      await _authService.login(
        _emailController.text.trim(),
        _passwordController.text,
      );
      OnboardingAccessController.instance.startVerification();
      if (mounted) {
        final onAuthenticated = widget.onAuthenticated;
        if (onAuthenticated != null) {
          await onAuthenticated();
        } else {
          await _maybeOfferNotificationPrompt();
          unawaited(PushNotificationService.instance.registerCurrentUser());
          await _navigateAfterLogin();
        }
      }
    } on AppwriteException catch (error) {
      if (!mounted) return;
      if (_isInvalidCredential(error)) {
        setState(() => _credentialError = 'Email 或密碼錯誤，請重新輸入');
        _formKey.currentState?.validate();
      } else {
        setState(() => _formError = _localizedLoginError(error));
      }
    } catch (error) {
      if (mounted) setState(() => _formError = _localizedLoginError(error));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool _isInvalidCredential(AppwriteException error) {
    final type = error.type?.toLowerCase() ?? '';
    return error.code == 401 || type.contains('invalid_credentials');
  }

  String _localizedLoginError(Object error) {
    if (error is AppwriteException) {
      final type = error.type?.toLowerCase() ?? '';
      if (error.code == 429 || type.contains('rate_limit')) {
        return '嘗試次數過多，請稍後再試。';
      }
    }
    final text = error.toString().toLowerCase();
    if (text.contains('network') ||
        text.contains('socket') ||
        text.contains('connection') ||
        text.contains('timeout')) {
      return '目前無法連線，請檢查網路後再試。';
    }
    return '目前無法登入，請稍後再試。';
  }

  void _clearLoginErrors() {
    if (!mounted || (_credentialError == null && _formError == null)) return;
    setState(() {
      _credentialError = null;
      _formError = null;
    });
    _formKey.currentState?.validate();
  }

  Future<void> _maybeOfferNotificationPrompt() async {
    final user = await _authService.getCurrentUser();
    if (user == null || !mounted) return;
    final push = PushNotificationService.instance;
    if (!await push.shouldOfferEnablePrompt(user.$id) || !mounted) return;
    final enable = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('開啟訊息通知？'),
        content: const Text('有人傳訊息、阿月悄悄話或找阿月有新回覆時，我們可以在你離開聊天室後提醒你。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('稍後再說'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('開啟通知'),
          ),
        ],
      ),
    );
    await push.markEnablePromptShown(user.$id);
    if (enable == true) await push.requestPermissionAndRegister();
  }

  Future<void> _navigateAfterLogin() async {
    final user = await _authService.getCurrentUser();
    if (user == null || !mounted) return;
    try {
      await _authService.getUserProfile(user.$id);
    } on AppwriteException catch (error) {
      final type = error.type?.toLowerCase() ?? '';
      if (error.code != 404 && !type.contains('document_not_found')) rethrow;
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (context) => ProfileSetupPage(
            userId: user.$id,
            email: user.email,
            name: user.name,
          ),
        ),
        (route) => false,
      );
      return;
    }

    final ownsService = widget.matchmakingService == null;
    final service = widget.matchmakingService ?? MatchmakingApiService();
    final state = await OnboardingAccessController.instance.verify(
      userId: user.$id,
      api: service,
    );
    if (ownsService) service.dispose();
    if (!mounted) return;
    if (state == OnboardingAccessState.error) {
      setState(() => _formError = '目前無法確認你是否已完成自我介紹，請檢查網路後再試。');
      return;
    }
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (context) => state == OnboardingAccessState.complete
            ? const MainPage()
            : const PersonalityChatPage(forceOnboarding: true),
      ),
      (route) => false,
    );
  }

  Future<void> _sendPing() async {
    setState(() {
      _isLoading = true;
      _pingResult = '正在確認連線頻率...';
    });

    try {
      final client = AppwriteConfig.getClient();
      await Account(client).get();
      setState(() {
        _pingSuccess = true;
        _pingResult = '連線正常，可以開始登入';
      });
    } on AppwriteException catch (e) {
      final isUnauthenticated =
          e.code == 401 || (e.type?.contains('unauthorized') ?? false);
      setState(() {
        _pingSuccess = isUnauthenticated;
        _pingResult = isUnauthenticated
            ? 'Appwrite 已回應，尚未登入是正常狀態'
            : '連線失敗：${e.message ?? e.toString()}';
      });
    } catch (e) {
      setState(() {
        _pingSuccess = false;
        _pingResult = '連線失敗：$e';
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: DreamyBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ScaleTransition(
                      scale: _logoPulse,
                      child: DreamyColors.isEtherealDrift(context)
                          ? Image.asset(
                              kOtterMascot1Asset,
                              width: 96,
                              height: 96,
                              fit: BoxFit.contain,
                            )
                          : Container(
                              width: 88,
                              height: 88,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: DreamyColors.brand(context),
                                boxShadow: DreamyColors.brandShadowFor(context),
                              ),
                              child: Icon(
                                Icons.favorite,
                                color: DreamyColors.brandForeground(context),
                                size: 44,
                              ),
                            ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Folks',
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold, fontSize: AppFontSize.large),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '找尋此刻最懂你的人',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 22),
                    GlassCard(
                      radius: 24,
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          AnimatedInputField(
                            key: const Key('email_field'),
                            controller: _emailController,
                            label: 'Email',
                            hint: '輸入你的登入信箱',
                            prefixIcon: Icons.alternate_email,
                            keyboardType: TextInputType.emailAddress,
                            validator: (value) {
                              if (value?.isEmpty ?? true) return '請輸入 Email';
                              if (!value!.contains('@')) return 'Email 格式不太對';
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          AnimatedInputField(
                            controller: _passwordController,
                            label: '密碼',
                            hint: '輸入你的密碼',
                            prefixIcon: Icons.lock_outline,
                            suffixIcon: _obscurePassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            onSuffixTap: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            obscureText: _obscurePassword,
                            validator: (value) {
                              if (value?.isEmpty ?? true) return '請輸入密碼';
                              if (value!.length < 8) return '密碼至少 8 個字';
                              if (_credentialError != null) {
                                return _credentialError;
                              }
                              return null;
                            },
                          ),
                          if (_formError != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(
                                  context,
                                ).colorScheme.errorContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.error_outline_rounded,
                                    size: 17,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onErrorContainer,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      _formError!,
                                      style: TextStyle(
                                        fontSize: AppFontSize.small,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onErrorContainer,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          GlowButton(
                            key: const Key('login_button'),
                            height: 46,
                            radius: 16,
                            onPressed: _isLoading ? null : _login,
                            child: _isLoading
                                ? SizedBox(
                                    height: 18,
                                    width: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: DreamyColors.brandForeground(
                                        context,
                                      ),
                                    ),
                                  )
                                : const Text('登入'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '還沒有帳號？',
                          style: TextStyle(
                            color: DreamyColors.textSubColor(context),
                            fontSize: AppFontSize.medium,
                          ),
                        ),
                        GestureDetector(
                          key: const Key('register_button'),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const RegisterPage(),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Text(
                              '立即註冊',
                              style: TextStyle(
                                color: DreamyColors.brand(context),
                                fontWeight: FontWeight.bold,
                                fontSize: AppFontSize.medium,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _isLoading ? null : _sendPing,
                      icon: const Icon(Icons.network_check, size: 14),
                      label: const Text(
                        '檢查連線狀態',
                        style: TextStyle(fontSize: AppFontSize.small),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: DreamyColors.textSubColor(context),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    if (_pingResult != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _pingResult!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _pingSuccess
                              ? DreamyColors.brand(context)
                              : DreamyColors.textPrimaryColor(
                                  context,
                                ).withValues(alpha: 0.7),
                          fontSize: AppFontSize.small,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _emailController.removeListener(_clearLoginErrors);
    _passwordController.removeListener(_clearLoginErrors);
    _logoController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }
}
