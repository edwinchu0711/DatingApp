import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/auth_service.dart';
import '../services/appwrite_config.dart';
import '../theme/app_theme.dart';
import 'register_page.dart';
import 'main_page.dart';
import 'profile_setup_page.dart';
import 'package:appwrite/appwrite.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final AuthService _authService = AuthService();
  bool _isLoading = false;
  bool _obscurePassword = true;

  // Ping test variables
  String? _pingResult;
  bool _pingSuccess = false;

  Future<void> _login() async {
    print('🔐 Login attempt started');
    if (!_formKey.currentState!.validate()) {
      print('❌ Form validation failed');
      return;
    }
    print('✅ Form validation passed');

    setState(() => _isLoading = true);
    try {
      print('📝 Attempting login with email: ${_emailController.text.trim()}');
      final session = await _authService.login(
        _emailController.text.trim(),
        _passwordController.text,
      );
      print('✅ Login successful! Session ID: ${session.$id}');
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const MainPage()),
        );
      }
    } catch (e) {
      print('❌ Login error: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('登入失敗: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// 修復後的 Google 登入流程 - 首次登入立即檢查資料並導航
  Future<void> _signInWithGoogle(BuildContext context) async {
    print("🔐 Google Sign-In attempt started");
    if (_isLoading) {
      print('⚠️ 偵測到重複點擊，已攔截');
      return;
    }
    
    print('🚀 [Google登入] 1. 按下按鈕，準備呼叫 AuthService...');
    setState(() => _isLoading = true);
    
    try {
      // 呼叫底層登入
      await _authService.signInWithGoogle();
      print('✅ [Google登入] 2. 瀏覽器已順利關閉，成功返回 App 內部！');

      // 檢查狀態
      print('🔍 [Google登入] 3. 正在向 Appwrite 確認登入狀態...');
      final isLoggedIn = await _authService.isLoggedIn;
      print('📊 [Google登入] 4. 確認結果: isLoggedIn = $isLoggedIn');

      if (isLoggedIn && mounted) {
        print('🎉 [Google登入] 5. 狀態為 true，檢查使用者資料...');
        
        // 取得使用者資訊
        final user = await _authService.getCurrentUser();
        if (user != null) {
          final userId = user.$id;
          final userEmail = user.email;
          final userName = user.name;
          
          try {
            // 嘗試取得使用者資料 - 檢查是否已有 profile
            await _authService.getUserProfile(userId);
            print('✅ [Google登入] 已有資料，前往主頁面');
            
            // 已有資料 → 主頁面
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (context) => const MainPage()),
              (Route<dynamic> route) => false,
            );
          } catch (e) {
            // 資料不存在 → 資料補充頁面（首次登入）
            print('⚠️ [Google登入] 首次登入，資料不存在，前往資料補充頁面');
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(
                builder: (context) => ProfileSetupPage(
                  userId: userId,
                  email: userEmail,
                  name: userName,
                ),
              ),
              (Route<dynamic> route) => false,
            );
          }
        }
      }
    } catch (e) {
      print('❌ [Google登入] 發生錯誤: $e');
      if (mounted) {
        String errorMessage = 'Google 登入失敗';
        String? actionLabel;
        VoidCallback? actionCallback;

        // 檢查是否為 OAuth 配置錯誤
        if (e.toString().contains('Key and Secret not available') ||
            e.toString().contains('Invalid OAuth2 Response')) {
          errorMessage = 'Google 登入未配置\n請聯絡管理員或改用 Email 登入';
          actionLabel = '了解';
        }

        final snackBar = SnackBar(
          content: Text(errorMessage),
          duration: const Duration(seconds: 5),
          action: actionLabel != null
              ? SnackBarAction(
                  label: actionLabel,
                  onPressed: actionCallback ?? () {},
                )
              : null,
        );

        ScaffoldMessenger.of(context).showSnackBar(snackBar);
      }
    } finally {
      print('🏁 [Google登入] 流程徹底結束。');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // Appwrite Ping Test Method
  Future<void> _sendPing() async {
    setState(() {
      _isLoading = true;
      _pingResult = '發送 ping 中...';
      _pingSuccess = false;
    });

    try {
      final client = AppwriteConfig.getClient();
      final response = await client.ping();

      if (mounted) {
        setState(() {
          _pingResult = '✅ Appwrite 連線成功！\n回應: ${response.toString()}';
          _pingSuccess = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _pingResult = '❌ 連線失敗: $e';
          _pingSuccess = false;
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              colorScheme.surface,
              Colors.white,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Logo/Icon with shadow
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withOpacity(0.3),
                            blurRadius: 20,
                            spreadRadius: 5,
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.favorite,
                        size: 80,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    
                    // App Title
                    Text(
                      '交友 App',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '找到你的完美配對',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 48),

                    // Email Field
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: '電子郵件',
                        prefixIcon: Icon(Icons.email),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return '請輸入電子郵件';
                        }
                        if (!value.contains('@')) {
                          return '請輸入有效的電子郵件';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),

                    // Password Field
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      decoration: InputDecoration(
                        labelText: '密碼',
                        prefixIcon: const Icon(Icons.lock),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                          onPressed: () {
                            setState(() => _obscurePassword = !_obscurePassword);
                          },
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return '請輸入密碼';
                        }
                        if (value.length < 8) {
                          return '密碼至少需要 8 個字元';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 32),

                    // Login Button
                    ElevatedButton(
                      onPressed: _isLoading ? null : _login,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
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
                              '登入',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                    const SizedBox(height: 20),

                    // Divider
                    Row(
                      children: [
                        Expanded(child: Divider(color: Colors.grey.shade300)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(
                            '或',
                            style: TextStyle(
                              color: Colors.grey.shade500,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        Expanded(child: Divider(color: Colors.grey.shade300)),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Google Sign In Button
                    OutlinedButton.icon(
                      onPressed: _isLoading
                          ? null
                          : () => _signInWithGoogle(context),
                      icon: Image.network(
                        'https://www.google.com/favicon.ico',
                        height: 20,
                        errorBuilder: (context, error, stackTrace) =>
                            const Icon(Icons.g_mobiledata, size: 20),
                      ),
                      label: const Text(
                        '使用 Google 登入',
                        style: TextStyle(fontSize: 14),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Appwrite Ping Test Button
                    OutlinedButton.icon(
                      onPressed: _isLoading ? null : _sendPing,
                      icon: const Icon(Icons.network_check, size: 20),
                      label: const Text(
                        '測試 Appwrite 連線',
                        style: TextStyle(fontSize: 13),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.orange.shade700,
                      ),
                    ),
                    if (_pingResult != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _pingResult!,
                        style: TextStyle(
                          color: _pingSuccess ? Colors.green.shade700 : Colors.red.shade700,
                          fontSize: 13,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 24),

                    // Register link
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '還沒有帳號？',
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 14,
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const RegisterPage(),
                              ),
                            );
                          },
                          child: const Text(
                            '立即註冊',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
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
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }
}
