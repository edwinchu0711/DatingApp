import 'package:appwrite/appwrite.dart';
import 'package:flutter/material.dart';

import '../services/appwrite_config.dart';
import '../services/auth_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import 'main_page.dart';
import 'profile_setup_page.dart';
import 'register_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final AuthService _authService = AuthService();

  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _pingResult;
  bool _pingSuccess = false;

  late final AnimationController _logoController;
  late final Animation<double> _logoPulse;

  @override
  void initState() {
    super.initState();
    _logoController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
    _logoPulse = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(parent: _logoController, curve: Curves.easeInOut),
    );
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      await _authService.login(
        _emailController.text.trim(),
        _passwordController.text,
      );
      if (mounted) await _navigateAfterLogin();
    } catch (e) {
      if (mounted) _showSnack('登入失敗：$e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      await _authService.signInWithGoogle();
      final isLoggedIn = await _authService.isLoggedIn;
      if (!isLoggedIn || !mounted) return;
      final user = await _authService.getCurrentUser();
      if (user == null || !mounted) return;
      try {
        await _authService.getUserProfile(user.$id);
        await _navigateAfterLogin();
      } catch (_) {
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
      }
    } catch (e) {
      if (mounted) _showSnack('Google 登入失敗：$e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _navigateAfterLogin() async {
    final user = await _authService.getCurrentUser();
    if (user == null || !mounted) return;
    try {
      await _authService.getUserProfile(user.$id);
    } catch (_) {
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

    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (context) => const MainPage()),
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

  void _showSnack(String message) {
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
                              width: 132,
                              height: 132,
                              fit: BoxFit.contain,
                            )
                          : Container(
                              width: 116,
                              height: 116,
                              decoration: BoxDecoration(
                                shape: DreamyColors.isPixelSnes(context)
                                    ? BoxShape.rectangle
                                    : BoxShape.circle,
                                borderRadius: DreamyColors.isPixelSnes(context)
                                    ? BorderRadius.circular(0)
                                    : null,
                                border: DreamyColors.isPixelSnes(context)
                                    ? Border.all(
                                        color: DreamyColors.border(context),
                                        width: 2,
                                      )
                                    : null,
                                color: DreamyColors.brand(context),
                                boxShadow: DreamyColors.brandShadowFor(context),
                              ),
                              child: Icon(
                                Icons.favorite,
                                color: DreamyColors.brandForeground(context),
                                size: 58,
                              ),
                            ),
                    ),
                    const SizedBox(height: 28),
                    Text(
                      'Folks',
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '找尋此刻最懂你的人',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 34),
                    GlassCard(
                      radius: 28,
                      padding: const EdgeInsets.all(22),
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
                          const SizedBox(height: 16),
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
                              return null;
                            },
                          ),
                          const SizedBox(height: 22),
                          GlowButton(
                            key: const Key('login_button'),
                            onPressed: _isLoading ? null : _login,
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
                                : const Text('登入'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: Divider(color: DreamyColors.border(context)),
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 14),
                          child: Text(
                            '或',
                            style: TextStyle(
                              color: DreamyColors.textSubColor(context),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Divider(color: DreamyColors.border(context)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    GlowButton(
                      onPressed: _isLoading ? null : _signInWithGoogle,
                      outlined: true,

                      child: const Text('用 Google 進入深夜配對'),
                    ),
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: _isLoading ? null : _sendPing,
                      icon: const Icon(Icons.network_check, size: 18),
                      label: const Text('檢查 Appwrite 連線'),
                    ),
                    if (_pingResult != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _pingResult!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _pingSuccess
                              ? DreamyColors.brand(context)
                              : DreamyColors.textPrimaryColor(
                                  context,
                                ).withValues(alpha: 0.7),
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '還沒有帳號？',
                          style: TextStyle(
                            color: DreamyColors.textSubColor(context),
                          ),
                        ),
                        TextButton(
                          key: const Key('register_button'),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const RegisterPage(),
                            ),
                          ),
                          child: const Text('建立你的個性分析'),
                        ),
                      ],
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

  @override
  void dispose() {
    _logoController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }
}
