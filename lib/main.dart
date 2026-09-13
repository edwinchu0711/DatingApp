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
import 'services/auth_service.dart';
import 'services/onboarding_access_controller.dart';
import 'services/app_voice/app_voice_navigation_observer.dart';
import 'services/push_notification_service.dart';
import 'theme/app_theme.dart';
import 'widgets/custom_widgets.dart';
import 'widgets/custom_title_bar.dart';
import 'widgets/app_voice_assistant_overlay.dart';
import 'widgets/authenticated_entry_gate.dart';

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
  OnboardingAccessController.instance.startVerification();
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
            home: const AuthenticatedEntryGate(),
          );
        },
      ),
    );
  }
}

/// Kept as a compatibility alias for integration tests and older callers.
@Deprecated('Use AuthenticatedEntryGate instead.')
class AuthCheck extends StatelessWidget {
  const AuthCheck({super.key});

  @override
  Widget build(BuildContext context) => const AuthenticatedEntryGate();
}
