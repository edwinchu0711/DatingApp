import 'dart:async';

import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart' as models;
import 'package:flutter/material.dart';

import '../pages/login_page.dart';
import '../pages/main_page.dart';
import '../pages/personality_chat_page.dart';
import '../pages/profile_setup_page.dart';
import '../services/app_data_coordinator.dart';
import '../services/app_session.dart';
import '../services/auth_service.dart';
import '../services/matchmaking_api_service.dart';
import '../services/onboarding_access_controller.dart';
import '../services/push_notification_service.dart';
import '../services/registration_flow.dart';
import 'custom_widgets.dart';
import 'preference_lifecycle_prompt.dart';

/// The only cold-start entry into authenticated app content.
///
/// A cached Appwrite session can identify the account, but it never bypasses
/// the live `/api/init` Big Five completion check performed here.
class AuthenticatedEntryGate extends StatefulWidget {
  final AuthService? authService;
  final MatchmakingApiService? matchmakingService;
  final RegistrationProgressStore? registrationProgressStore;
  @visibleForTesting
  final Widget Function(
    BuildContext context,
    OnboardingAccessState state,
    models.User user,
  )?
  authenticatedBuilder;
  @visibleForTesting
  final bool enableNotificationSideEffects;

  const AuthenticatedEntryGate({
    super.key,
    this.authService,
    this.matchmakingService,
    this.registrationProgressStore,
    this.authenticatedBuilder,
    this.enableNotificationSideEffects = true,
  });

  @override
  State<AuthenticatedEntryGate> createState() => _AuthenticatedEntryGateState();
}

class _AuthenticatedEntryGateState extends State<AuthenticatedEntryGate> {
  late final AuthService _authService;
  late final MatchmakingApiService _matchmakingService;
  late final bool _ownsMatchmakingService;
  late final RegistrationFlow _registrationFlow;

  Future<void>? _checkInFlight;
  bool _recheckRequested = false;
  models.User? _user;
  bool? _hasProfile;
  String? _errorMessage;
  String? _observedSessionUserId;
  bool _showRegistrationPhotoNotice = false;

  OnboardingAccessController get _access => OnboardingAccessController.instance;

  @override
  void initState() {
    super.initState();
    _authService = widget.authService ?? AuthService();
    _ownsMatchmakingService = widget.matchmakingService == null;
    _matchmakingService = widget.matchmakingService ?? MatchmakingApiService();
    _registrationFlow = RegistrationFlow(
      auth: _authService,
      store: widget.registrationProgressStore,
      initializeAnalysis: (userId, interest) => _matchmakingService
          .initializeBigFiveProfile(userId: userId, initialInterest: interest),
    );
    _observedSessionUserId = AppSession.instance.userId;
    _access.startVerification();
    AppSession.instance.addListener(_handleSessionChange);
    unawaited(_checkAccess());
  }

  void _handleSessionChange() {
    final userId = AppSession.instance.userId;
    if (userId == _observedSessionUserId) return;
    _observedSessionUserId = userId;
    if (userId == null) {
      _access.reset();
    } else {
      _access.startVerification();
    }
    unawaited(_checkAccess());
  }

  Future<void> _checkAccess() async {
    final active = _checkInFlight;
    if (active != null) {
      _recheckRequested = true;
      await active;
      return;
    }

    final check = _performAccessCheck();
    _checkInFlight = check;
    try {
      await check;
    } finally {
      if (identical(_checkInFlight, check)) _checkInFlight = null;
      if (_recheckRequested && mounted) {
        _recheckRequested = false;
        await _checkAccess();
      }
    }
  }

  Future<void> _performAccessCheck() async {
    if (mounted) {
      setState(() {
        _errorMessage = null;
        _hasProfile = null;
      });
    }

    final user = await _authService.refreshCurrentUser();
    if (!mounted) return;
    _observedSessionUserId = AppSession.instance.userId;
    if (user == null) {
      _access.reset();
      setState(() {
        _user = null;
        _hasProfile = false;
      });
      return;
    }

    _user = user;
    if (AppSession.instance.readOnly) {
      _access.failFor(user.$id, StateError('live verification unavailable'));
      setState(() {
        _hasProfile = true;
        _errorMessage = '目前無法連線確認你的探索進度，請恢復網路後重新確認。';
      });
      return;
    }

    try {
      await _authService.getUserProfile(user.$id, forceRefresh: true);
    } on AppwriteException catch (error) {
      if (!mounted) return;
      if (_isMissingProfile(error)) {
        _access.requireFor(user.$id);
        setState(() => _hasProfile = false);
        return;
      }
      _access.failFor(user.$id, error);
      setState(() {
        _hasProfile = true;
        _errorMessage = '目前無法確認你的基本資料，請檢查網路後重試。';
      });
      return;
    } catch (error) {
      if (!mounted) return;
      _access.failFor(user.$id, error);
      setState(() {
        _hasProfile = true;
        _errorMessage = '目前無法確認你的基本資料，請檢查網路後重試。';
      });
      return;
    }

    _hasProfile = true;
    if (!await _resumePendingRegistration(user.$id) ||
        !mounted ||
        AppSession.instance.userId != user.$id) {
      return;
    }
    final state = await _access.verify(
      userId: user.$id,
      api: _matchmakingService,
    );
    final verifiedAnalysis = _access.analysisFor(user.$id);
    if (verifiedAnalysis != null) {
      AppDataCoordinator.instance.rememberAnalysis(user.$id, verifiedAnalysis);
    }
    if (!mounted) return;
    if (state == OnboardingAccessState.error) {
      setState(() {
        _errorMessage = '目前無法確認你是否已完成自我介紹，請檢查網路後重試。';
      });
      return;
    }

    setState(() {});
    if (_showRegistrationPhotoNotice) {
      _showRegistrationPhotoNotice = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('帳號與基本資料已完成，照片尚未上傳成功。完成初次對話後，可到個人資料重新選擇照片。'),
            duration: Duration(seconds: 6),
          ),
        );
      });
    }
    if (widget.enableNotificationSideEffects) {
      unawaited(PushNotificationService.instance.registerCurrentUser());
    }
    if (state == OnboardingAccessState.complete &&
        widget.enableNotificationSideEffects) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(() async {
          await PushNotificationService.instance
              .replayPendingOnboardingNotification();
          await _maybeOfferNotificationPrompt();
        }());
      });
    }
  }

  Future<bool> _resumePendingRegistration(String userId) async {
    RegistrationCheckpoint? checkpoint;
    try {
      checkpoint = await _registrationFlow.restore();
    } catch (_) {
      // Local optional recovery data must not block an established account.
      return true;
    }
    if (checkpoint == null || checkpoint.userId != userId) return true;
    if (!mounted || AppSession.instance.userId != userId) return false;
    try {
      final outcome = await _registrationFlow.completeProfile(
        userId: userId,
        details: checkpoint.details,
        isCurrentUser: () => mounted && AppSession.instance.userId == userId,
      );
      if (!mounted || AppSession.instance.userId != userId) return false;
      _showRegistrationPhotoNotice = outcome.photoUploadFailed;
      return true;
    } catch (error) {
      if (!mounted || AppSession.instance.userId != userId) return false;
      _access.failFor(userId, error);
      if (mounted) {
        setState(() {
          _errorMessage = '你的帳號與基本資料已建立。阿月的初次對話還沒準備完成，請檢查網路後重新確認；不用重新註冊。';
        });
      }
      return false;
    }
  }

  bool _isMissingProfile(AppwriteException error) {
    final type = error.type?.toLowerCase() ?? '';
    return error.code == 404 || type.contains('document_not_found');
  }

  Future<void> _maybeOfferNotificationPrompt() async {
    final userId = _user?.$id;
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
            child: const Text('開啟'),
          ),
        ],
      ),
    );
    await push.markEnablePromptShown(userId);
    if (enable == true) await push.requestPermissionAndRegister();
  }

  Future<void> _signOut() async {
    final pushCleanup = PushNotificationService.instance
        .unregisterCurrentUser()
        .timeout(const Duration(seconds: 3))
        .catchError((Object _) {});
    await _authService.logout(beforeRemote: pushCleanup);
    _access.reset();
    if (!mounted) return;
    setState(() {
      _user = null;
      _hasProfile = false;
      _errorMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    if (user == null && _hasProfile == false) {
      return LoginPage(
        authService: _authService,
        onAuthenticated: _checkAccess,
      );
    }
    if (user == null || _hasProfile == null) return _buildLoading(context);
    if (_errorMessage != null || _access.state == OnboardingAccessState.error) {
      return _buildBlockedError(context);
    }
    if (_hasProfile == false) {
      return ProfileSetupPage(
        userId: user.$id,
        email: user.email,
        name: user.name,
      );
    }
    if (_access.state == OnboardingAccessState.required) {
      final builder = widget.authenticatedBuilder;
      if (builder != null) return builder(context, _access.state, user);
      return const PersonalityChatPage(forceOnboarding: true);
    }
    if (_access.state == OnboardingAccessState.complete) {
      final builder = widget.authenticatedBuilder;
      if (builder != null) return builder(context, _access.state, user);
      return PreferenceLifecyclePrompt(
        key: ValueKey((user.$id, AppSession.instance.epoch)),
        userId: user.$id,
        child: const MainPage(),
      );
    }
    return _buildLoading(context);
  }

  Widget _buildLoading(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: const DreamyBackground(
        child: Center(child: AppLoadingIndicator(size: 148, showQuotes: false)),
      ),
    );
  }

  Widget _buildBlockedError(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: DreamyBackground(
          child: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: GlassCard(
                  radius: 22,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_rounded, size: 40),
                      const SizedBox(height: 16),
                      Text(
                        _errorMessage ?? '目前無法確認探索進度。',
                        key: const Key('onboarding_gate_error'),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        key: const Key('onboarding_gate_retry'),
                        onPressed: _checkAccess,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('重新確認'),
                      ),
                      TextButton(
                        key: const Key('onboarding_gate_sign_out'),
                        onPressed: _signOut,
                        child: const Text('登出'),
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

  @override
  void dispose() {
    AppSession.instance.removeListener(_handleSessionChange);
    if (_ownsMatchmakingService) _matchmakingService.dispose();
    super.dispose();
  }
}
