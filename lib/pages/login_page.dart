import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../services/appwrite_config.dart';
import 'register_page.dart';
import 'main_page.dart';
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
        print('🎉 [Google登入] 5. 狀態為 true，啟動核彈級跳轉！');

        // 使用 pushAndRemoveUntil 徹底清空導航堆疊
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const MainPage()),
          (Route<dynamic> route) => false, // false 代表殺掉前面所有的畫面
        );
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
    print('🏗️ LoginPage build() called');
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.teal.shade50, Colors.white],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Logo/Icon
                  Icon(Icons.favorite, size: 80, color: Colors.teal.shade400),
                  const SizedBox(height: 16),
                  Text(
                    '交友 App',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: Colors.teal.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '找到你的完美配對',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 40),

                  // Email Field
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: '電子郵件',
                      prefixIcon: const Icon(Icons.email),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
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
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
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
                  const SizedBox(height: 24),

                  // Login Button - 詳細除錯版本
                  ElevatedButton(
                    onPressed: () {
                      print('🎯🎯🎯 LOGIN BUTTON PRESSED! 🎯🎯🎯');
                      print('📊 _isLoading = $_isLoading');
                      print('📧 Email = ${_emailController.text}');
                      print(
                        '🔑 Password length = ${_passwordController.text.length}',
                      );
                      if (_isLoading) {
                        print('⚠️ Button disabled because _isLoading is true');
                      } else {
                        print('✅ Calling _login() method...');
                        _login();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal.shade400,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 8,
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
                            '登入 (點我!)',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                  const SizedBox(height: 16),

                  // Divider
                  Row(
                    children: [
                      Expanded(child: Divider(color: Colors.grey.shade400)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          '或',
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                      ),
                      Expanded(child: Divider(color: Colors.grey.shade400)),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Google Sign In Button
                  OutlinedButton.icon(
                    onPressed: _isLoading
                        ? null
                        : () => _signInWithGoogle(context),
                    icon: Image.network(
                      'https://www.google.com/favicon.ico',
                      height: 24,
                      errorBuilder: (context, error, stackTrace) =>
                          const Icon(Icons.g_mobiledata, size: 24),
                    ),
                    label: const Text('使用 Google 登入'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Appwrite Ping Test Button
                  OutlinedButton.icon(
                    onPressed: _isLoading ? null : _sendPing,
                    icon: const Icon(Icons.network_check, size: 24),
                    label: const Text('測試 Appwrite 連線 (Send Ping)'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      foregroundColor: Colors.orange.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_pingResult != null)
                    Text(
                      _pingResult!,
                      style: TextStyle(
                        color: _pingSuccess ? Colors.green : Colors.red,
                        fontSize: 14,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '還沒有帳號？',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                      InkWell(
                        onTap: () {
                          print('🔄 Navigating to RegisterPage...');
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const RegisterPage(),
                            ),
                          );
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 12,
                          ),
                          child: Text(
                            '立即註冊',
                            style: TextStyle(
                              color: Colors.teal.shade700,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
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
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }
}
