import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'pages/login_page.dart';
import 'pages/main_page.dart';
import 'pages/profile_setup_page.dart';
import 'services/auth_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Appwrite
  await AuthService.initializeAppwrite();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) {
          return MaterialApp(
            title: '交友 App',
            debugShowCheckedModeBanner: false,
            theme: themeProvider.themeData,
            home: const AuthCheck(),
          );
        },
      ),
    );
  }
}

// Check if user is already logged in using Appwrite Auth
class AuthCheck extends StatefulWidget {
  const AuthCheck({super.key});

  @override
  State<AuthCheck> createState() => _AuthCheckState();
}

class _AuthCheckState extends State<AuthCheck> {
  final AuthService _authService = AuthService();
  bool _isLoading = true;
  bool _isLoggedIn = false;
  bool _hasProfile = false;
  String? _userId;
  String? _userEmail;
  String? _userName;

  @override
  void initState() {
    super.initState();
    print('🏠 [狀態檢查] 畫面初始化，開始檢查身分...');
    _checkAuthStatus();
  }

  Future<void> _checkAuthStatus() async {
    print('⏳ [狀態檢查] 正在向 Appwrite 查詢 Session...');
    final isLoggedIn = await _authService.isLoggedIn;
    print('📊 [狀態檢查] 查詢完成！isLoggedIn = $isLoggedIn');

    if (isLoggedIn) {
      // 檢查是否有使用者資料
      print('🔍 [狀態檢查] 登入成功，檢查 Database 是否有資料...');
      try {
        final user = await _authService.getCurrentUser();
        if (user != null) {
          _userId = user.$id;
          _userEmail = user.email;
          _userName = user.name;
          
          try {
            // 嘗試取得使用者資料
            await _authService.getUserProfile(user.$id);
            _hasProfile = true;
            print('✅ [狀態檢查] Database 已有資料，前往主頁面');
          } catch (e) {
            // 資料不存在
            _hasProfile = false;
            print('⚠️ [狀態檢查] Database 沒有資料，需要補充');
          }
        }
      } catch (e) {
        print('❌ [狀態檢查] 檢查資料時發生錯誤: $e');
      }
    }

    setState(() {
      _isLoading = false;
      _isLoggedIn = isLoggedIn;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Theme.of(context).colorScheme.surface,
                Colors.white,
              ],
            ),
          ),
          child: const Center(
            child: CircularProgressIndicator(),
          ),
        ),
      );
    }

    // 未登入 → 登入頁面
    if (!_isLoggedIn) {
      return const LoginPage();
    }

    // 已登入但沒有資料 → 資料補充頁面
    if (!_hasProfile) {
      print('🔄 [導航] 前往資料補充頁面');
      return ProfileSetupPage(
        userId: _userId ?? 'test-user-id',
        email: _userEmail ?? 'test@example.com',
        name: _userName,
      );
    }

    // 已登入且有資料 → 主頁面
    return const MainPage();
  }
}
