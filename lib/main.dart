import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'pages/login_page.dart';
import 'pages/main_page.dart';
import 'pages/profile_setup_page.dart';
import 'services/auth_service.dart';
import 'theme/app_theme.dart';
import 'widgets/custom_widgets.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AuthService.initializeAppwrite();
  await LiquidGlassWidgets.initialize();
  runApp(LiquidGlassWidgets.wrap(child: const MyApp()));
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
    _checkAuthStatus();
  }

  Future<void> _checkAuthStatus() async {
    final isLoggedIn = await _authService.isLoggedIn;

    if (isLoggedIn) {
      try {
        final user = await _authService.getCurrentUser();
        if (user != null) {
          _userId = user.$id;
          _userEmail = user.email;
          _userName = user.name;

          try {
            await _authService.getUserProfile(user.$id);
            _hasProfile = true;
          } catch (_) {
            _hasProfile = false;
          }
        }
      } catch (_) {
        _hasProfile = false;
      }
    }

    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _isLoggedIn = isLoggedIn;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: DreamyBackground(
          child: Center(child: TypingIndicator(label: '正在進入深夜配對空間')),
        ),
      );
    }

    if (!_isLoggedIn) {
      return const LoginPage();
    }

    if (!_hasProfile) {
      return ProfileSetupPage(
        userId: _userId ?? 'test-user-id',
        email: _userEmail ?? 'test@example.com',
        name: _userName,
      );
    }

    return const MainPage();
  }
}
