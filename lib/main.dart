import 'services/app_session.dart';
import 'widgets/session_boundary.dart';
import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:window_manager/window_manager.dart';

import 'firebase_options.dart';
import 'pages/login_page.dart';
import 'pages/main_page.dart';
import 'pages/profile_setup_page.dart';
import 'services/auth_service.dart';
import 'services/app_voice/app_voice_navigation_observer.dart';
import 'services/push_notification_service.dart';
import 'theme/app_theme.dart';
import 'widgets/custom_widgets.dart';
import 'widgets/custom_title_bar.dart';
import 'widgets/app_voice_assistant_overlay.dart';

bool get _isWindowsDesktop =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

Future<void> _configureWindowsWindow() async {
  if (!_isWindowsDesktop) return;

  await windowManager.ensureInitialized();
  const windowOptions = WindowOptions(
    size: Size(1200, 800),
    minimumSize: Size(360, 500),
    center: true,
    titleBarStyle: TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );

  windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.maximize();
    await windowManager.show();
    await windowManager.focus();
  });
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AuthService.initializeAppwrite();
  await _configureWindowsWindow();
  if (!kIsWeb) {
    await LiquidGlassWidgets.initialize();
  }
  unawaited(() async {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      if (PushNotificationService.instance.isSupported) {
        unawaited(PushNotificationService.instance.initialize());
      }
    } catch (e) {
      debugPrint('Firebase initialize failed (push disabled): $e');
    }
  }());
  const app = MyApp();
  runApp(kIsWeb ? app : LiquidGlassWidgets.wrap(child: app));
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
            title: 'Folks',
            debugShowCheckedModeBanner: false,
            navigatorKey: PushNotificationService.instance.navigatorKey,
            navigatorObservers: <NavigatorObserver>[
              AppVoiceNavigationObserver.instance,
            ],
            scaffoldMessengerKey:
                PushNotificationService.instance.scaffoldMessengerKey,
            theme: themeProvider.themeData,
            scrollBehavior: const MaterialScrollBehavior().copyWith(
              dragDevices: {
                PointerDeviceKind.mouse,
                PointerDeviceKind.touch,
                PointerDeviceKind.stylus,
                PointerDeviceKind.trackpad,
              },
              physics: const BouncingScrollPhysics(),
            ),
            builder: (context, child) {
              final brightness = Theme.of(context).brightness;
              final appChild = SessionBoundary(
                child: child ?? const SizedBox.shrink(),
              );
              final voicedChild = AppVoiceAssistantOverlay(
                navigatorKey: PushNotificationService.instance.navigatorKey,
                child: appChild,
              );
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness: brightness == Brightness.dark
                      ? Brightness.light
                      : Brightness.dark,
                  statusBarBrightness: brightness == Brightness.dark
                      ? Brightness.dark
                      : Brightness.light,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarIconBrightness:
                      brightness == Brightness.dark
                      ? Brightness.light
                      : Brightness.dark,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const RepaintBoundary(
                      child: DreamyBackground(child: SizedBox.expand()),
                    ),
                    if (_isWindowsDesktop)
                      Positioned.fill(top: 32, child: voicedChild)
                    else
                      voicedChild,
                    if (_isWindowsDesktop)
                      const Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 32,
                        child: CustomTitleBar(title: 'Folks'),
                      ),
                  ],
                ),
              );
            },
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
    final session = AppSession.instance;
    await session.restore();
    if (!mounted) return;
    if (session.user != null && session.profileReady) {
      setState(() {
        _userId = session.userId;
        _userEmail = session.user?['email']?.toString();
        _userName = session.user?['name']?.toString();
        _isLoggedIn = true;
        _hasProfile = true;
        _isLoading = false;
      });
    }
    final user = await _authService.refreshCurrentUser();
    if (!mounted) return;
    var hasProfile = session.profileReady;
    if (user != null && !session.readOnly) {
      try {
        await _authService.getUserProfile(user.$id);
        hasProfile = true;
      } catch (_) {
        hasProfile = session.profileReady;
      }
    }
    if (!mounted) return;
    setState(() {
      _userId = user?.$id;
      _userEmail = user?.email;
      _userName = user?.name;
      _isLoggedIn = user != null;
      _hasProfile = hasProfile;
      _isLoading = false;
    });
    if (user != null && !session.readOnly) {
      unawaited(PushNotificationService.instance.registerCurrentUser());
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_maybeOfferNotificationPrompt()),
      );
    }
  }

  Future<void> _maybeOfferNotificationPrompt() async {
    final userId = _userId;
    if (userId == null || !mounted) return;
    final push = PushNotificationService.instance;
    if (!await push.shouldOfferEnablePrompt(userId) || !mounted) return;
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
    await push.markEnablePromptShown(userId);
    if (enable == true) await push.requestPermissionAndRegister();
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
