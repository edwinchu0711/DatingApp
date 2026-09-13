import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/onboarding_access_controller.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:dating_app/widgets/app_voice_assistant_overlay.dart';
import 'package:dating_app/widgets/session_boundary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _user(String id) => <String, dynamic>{
  r'$id': id,
  'name': '測試使用者',
  'email': 'owner@example.com',
  'status': true,
  'emailVerification': false,
  'phoneVerification': false,
  'mfa': false,
  'prefs': <String, dynamic>{},
  'targets': <dynamic>[],
};

void main() {
  late Map<String, dynamic>? previousUser;
  late SessionMode previousMode;
  late bool previousProfileReady;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    previousUser = AppSession.instance.user;
    previousMode = AppSession.instance.mode;
    previousProfileReady = AppSession.instance.profileReady;
    AppSession.instance.user = _user('guard-owner');
    AppSession.instance.mode = SessionMode.online;
    AppSession.instance.profileReady = true;
    OnboardingAccessController.instance.requireFor('guard-owner');
  });

  tearDown(() async {
    OnboardingAccessController.instance.completeFor('guard-owner');
    await PushNotificationService.instance
        .replayPendingOnboardingNotification();
    OnboardingAccessController.instance.reset();
    AppSession.instance.user = previousUser;
    AppSession.instance.mode = previousMode;
    AppSession.instance.profileReady = previousProfileReady;
  });

  testWidgets('voice assistant stays hidden until onboarding is complete', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppVoiceAssistantOverlay(
          navigatorKey: GlobalKey<NavigatorState>(),
          debugForceVisible: true,
          child: const Scaffold(body: Text('gate-child')),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('gate-child'), findsOneWidget);
    expect(find.byKey(const Key('app_voice_mascot')), findsNothing);

    OnboardingAccessController.instance.completeFor('guard-owner');
    await tester.pump();

    expect(find.byKey(const Key('app_voice_mascot')), findsOneWidget);
  });

  test(
    'notification taps are retained instead of opening while gated',
    () async {
      final push = PushNotificationService.instance;
      await push.handleNotificationTapForTesting(<String, dynamic>{
        'chat_surface': 'pair',
        'chat_contact_id': 'other-user',
        'chat_contact_name': '對方',
        'chat_conversation_id': 'pair-room',
      });

      expect(push.hasPendingOnboardingNotification, isTrue);
    },
  );

  testWidgets('sign out clears the previous account gate decision', (
    tester,
  ) async {
    OnboardingAccessController.instance.completeFor('guard-owner');
    await tester.pumpWidget(
      const MaterialApp(home: SessionBoundary(child: Text('signed-in'))),
    );

    AppSession.instance.user = null;
    AppSession.instance.notifyListeners();
    await tester.pump();

    expect(OnboardingAccessController.instance.enforcementActive, isFalse);
    expect(OnboardingAccessController.instance.userId, isNull);
  });
}
