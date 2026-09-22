import 'dart:async';

import 'package:dating_app/pages/register_page.dart';
import 'package:dating_app/services/registration_voice_service.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeRegistrationVoiceClient implements RegistrationVoiceClient {
  final StreamController<RegistrationVoiceEvent> _events =
      StreamController<RegistrationVoiceEvent>.broadcast();
  final List<(Map<String, dynamic>, int)> starts = [];
  final List<(Map<String, dynamic>, int)> formUpdates = [];
  int stopCalls = 0;
  bool disposed = false;
  RegistrationVoicePhase _phase = RegistrationVoicePhase.idle;

  @override
  Stream<RegistrationVoiceEvent> get events => _events.stream;

  @override
  bool get isActive => switch (_phase) {
    RegistrationVoicePhase.connecting ||
    RegistrationVoicePhase.listening ||
    RegistrationVoicePhase.processing => true,
    _ => false,
  };

  @override
  RegistrationVoicePhase get phase => _phase;

  void emit(RegistrationVoiceEvent event) => _events.add(event);

  void emitState(RegistrationVoicePhase value) {
    _phase = value;
    emit(RegistrationVoiceEvent('state', {'phase': value.name}));
  }

  @override
  Future<void> start({
    required Map<String, dynamic> form,
    required int revision,
  }) async {
    starts.add((Map<String, dynamic>.from(form), revision));
    emitState(RegistrationVoicePhase.listening);
  }

  @override
  void updateForm(Map<String, dynamic> form, int revision) {
    formUpdates.add((Map<String, dynamic>.from(form), revision));
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    emitState(RegistrationVoicePhase.idle);
    emit(const RegistrationVoiceEvent('closed'));
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await _events.close();
  }
}

Future<void> startVoice(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('registration_voice_button')));
  await tester.pumpAndSettle();
  expect(find.byType(AlertDialog), findsOneWidget);
  expect(find.textContaining('每次最多錄音 1 分鐘'), findsOneWidget);
  await tester.tap(find.byKey(const Key('voice_consent_accept_button')));
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('voice quick fill supports mobile and macOS only', () {
    expect(
      registrationVoiceQuickFillSupported(
        isWeb: true,
        platform: TargetPlatform.android,
      ),
      isFalse,
    );
    expect(
      registrationVoiceQuickFillSupported(
        isWeb: false,
        platform: TargetPlatform.windows,
      ),
      isFalse,
    );
    expect(
      registrationVoiceQuickFillSupported(
        isWeb: false,
        platform: TargetPlatform.linux,
      ),
      isFalse,
    );
    expect(
      registrationVoiceQuickFillSupported(
        isWeb: false,
        platform: TargetPlatform.android,
      ),
      isTrue,
    );
    expect(
      registrationVoiceQuickFillSupported(
        isWeb: false,
        platform: TargetPlatform.iOS,
      ),
      isTrue,
    );
    expect(
      registrationVoiceQuickFillSupported(
        isWeb: false,
        platform: TargetPlatform.macOS,
      ),
      isTrue,
    );
  });

  testWidgets('hides voice quick fill on desktop registration screens', (
    tester,
  ) async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    try {
      for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
        debugDefaultTargetPlatformOverride = platform;
        final voice = FakeRegistrationVoiceClient();
        await tester.pumpWidget(
          MaterialApp(home: RegisterPage(voiceClient: voice)),
        );
        await tester.pumpAndSettle();

        expect(find.text('語音快速填寫'), findsNothing);
        expect(
          find.byKey(const Key('registration_voice_button')),
          findsNothing,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('voice guidance fits a narrow registration screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    final voice = FakeRegistrationVoiceClient();
    await tester.pumpWidget(
      MaterialApp(home: RegisterPage(voiceClient: voice)),
    );
    await tester.pumpAndSettle();

    expect(find.text('語音快速填寫'), findsOneWidget);
    expect(find.textContaining('可以不照欄位順序說'), findsNothing);
    expect(find.byKey(const Key('voice_status_panel')), findsNothing);
    expect(find.byKey(const Key('voice_usage_summary')), findsNothing);
    await tester.tap(find.byKey(const Key('registration_voice_button')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('每次最多錄音 1 分鐘'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'shows voice details only after tapping and keeps form fields editable',
    (tester) async {
      final voice = FakeRegistrationVoiceClient();
      await tester.pumpWidget(
        MaterialApp(home: RegisterPage(voiceClient: voice)),
      );
      await tester.pumpAndSettle();

      expect(find.text('語音快速填寫'), findsOneWidget);
      expect(find.textContaining('可以不照欄位順序說'), findsNothing);
      expect(find.textContaining('請不要說出密碼'), findsNothing);
      expect(find.byKey(const Key('name_field')), findsOneWidget);
      expect(find.byKey(const Key('email_field')), findsOneWidget);
      expect(find.byKey(const Key('password_field')), findsOneWidget);
      expect(find.byKey(const Key('phone_field')), findsOneWidget);

      await tester.tap(find.byKey(const Key('registration_voice_button')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('可以不照欄位順序說'), findsOneWidget);
      expect(find.textContaining('請不要說出密碼'), findsOneWidget);
      expect(find.textContaining('台灣華語與英文'), findsNothing);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('voice_usage_summary')), findsNothing);

      await tester.enterText(find.byKey(const Key('name_field')), '手動暱稱');
      expect(find.text('手動暱稱'), findsOneWidget);
    },
  );

  testWidgets(
    'applies a voice patch and shows one summary without per-field labels',
    (tester) async {
      final voice = FakeRegistrationVoiceClient();
      await tester.pumpWidget(
        MaterialApp(home: RegisterPage(voiceClient: voice)),
      );
      await tester.pumpAndSettle();
      await startVoice(tester);

      expect(voice.starts, hasLength(1));
      expect(voice.starts.single.$1.containsKey('password'), isFalse);
      voice.emit(
        const RegistrationVoiceEvent('form_patch', {
          'base_revision': 0,
          'revision': 1,
          'changes': {
            'nickname': '小歌',
            'email': '123@gmail.com',
            'gender': 'male',
            'phone': '0912555441',
            'age': 25,
            'region': '台東縣',
            'interest': '看電影、和朋友打球',
          },
          'rejected': [],
          'warnings': [],
        }),
      );
      await tester.pump();

      expect(find.text('小歌'), findsOneWidget);
      expect(find.text('123@gmail.com'), findsOneWidget);
      expect(find.text('0912555441'), findsOneWidget);
      expect(find.text('25'), findsOneWidget);
      expect(find.text('台東縣'), findsOneWidget);
      expect(find.byKey(const Key('voice_note_nickname')), findsNothing);
      expect(find.byKey(const Key('voice_note_email')), findsNothing);
      expect(find.byKey(const Key('voice_note_phone')), findsNothing);
      expect(find.byKey(const Key('voice_usage_summary')), findsOneWidget);
      expect(find.textContaining('語音已協助填入 7 個欄位'), findsOneWidget);
    },
  );

  testWidgets(
    'a stale voice patch becomes an explicit suggestion after manual edit',
    (tester) async {
      final voice = FakeRegistrationVoiceClient();
      await tester.pumpWidget(
        MaterialApp(home: RegisterPage(voiceClient: voice)),
      );
      await tester.pumpAndSettle();
      await startVoice(tester);

      await tester.enterText(find.byKey(const Key('name_field')), '我手動改的');
      voice.emit(
        const RegistrationVoiceEvent('form_patch', {
          'base_revision': 0,
          'revision': 1,
          'changes': {'nickname': '語音建議'},
          'rejected': [],
          'warnings': [],
        }),
      );
      await tester.pump();

      expect(find.text('我手動改的'), findsOneWidget);
      expect(find.byKey(const Key('voice_pending_suggestion')), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('voice_apply_suggestion_button')),
      );
      await tester.tap(find.byKey(const Key('voice_apply_suggestion_button')));
      await tester.pump();
      expect(find.text('語音建議'), findsOneWidget);
    },
  );

  testWidgets('a rejected field does not advance the client form revision', (
    tester,
  ) async {
    final voice = FakeRegistrationVoiceClient();
    await tester.pumpWidget(
      MaterialApp(home: RegisterPage(voiceClient: voice)),
    );
    await tester.pumpAndSettle();
    await startVoice(tester);

    voice.emit(
      const RegistrationVoiceEvent('form_patch', {
        'base_revision': 0,
        'revision': 0,
        'changes': {},
        'rejected': [
          {'field': 'age', 'value': 16, 'code': 'age_out_of_range'},
        ],
        'warnings': [],
      }),
    );
    await tester.pump();
    voice.emit(
      const RegistrationVoiceEvent('form_patch', {
        'base_revision': 0,
        'revision': 1,
        'changes': {'nickname': '仍然可以套用'},
        'rejected': [],
        'warnings': [],
      }),
    );
    await tester.pump();

    expect(find.text('仍然可以套用'), findsOneWidget);
    expect(find.byKey(const Key('voice_pending_suggestion')), findsNothing);
  });

  testWidgets('explains that unsupported spoken languages are ignored', (
    tester,
  ) async {
    final voice = FakeRegistrationVoiceClient();
    await tester.pumpWidget(
      MaterialApp(home: RegisterPage(voiceClient: voice)),
    );
    await tester.pumpAndSettle();
    await startVoice(tester);

    voice.emit(
      const RegistrationVoiceEvent('form_patch', {
        'base_revision': 0,
        'revision': 0,
        'changes': {},
        'rejected': [],
        'warnings': ['unsupported_language'],
      }),
    );
    await tester.pump();

    expect(find.text('這段語音無法辨識，請重新說一次或手動填寫'), findsOneWidget);
  });

  testWidgets('does not show provider transcripts in the registration UI', (
    tester,
  ) async {
    final voice = FakeRegistrationVoiceClient();
    await tester.pumpWidget(
      MaterialApp(home: RegisterPage(voiceClient: voice)),
    );
    await tester.pumpAndSettle();
    await startVoice(tester);

    voice.emit(
      const RegistrationVoiceEvent('transcript', {
        'text': '这是一段简体转录',
        'final': true,
      }),
    );
    await tester.pump();

    expect(find.byKey(const Key('voice_transcript')), findsNothing);
    expect(find.textContaining('这是一段简体转录'), findsNothing);
  });

  testWidgets('provider failures are not mislabeled as exhausted free quota', (
    tester,
  ) async {
    final voice = FakeRegistrationVoiceClient();
    await tester.pumpWidget(
      MaterialApp(home: RegisterPage(voiceClient: voice)),
    );
    await tester.pumpAndSettle();
    await startVoice(tester);

    voice.emit(
      const RegistrationVoiceEvent('error', {'code': 'provider_unavailable'}),
    );
    await tester.pump();

    expect(find.textContaining('Google 免費語音額度'), findsNothing);
    expect(find.textContaining('語音服務連線暫時中斷'), findsWidgets);
  });

  testWidgets('focusing password stops an active voice session', (
    tester,
  ) async {
    final voice = FakeRegistrationVoiceClient();
    await tester.pumpWidget(
      MaterialApp(home: RegisterPage(voiceClient: voice)),
    );
    await tester.pumpAndSettle();
    await startVoice(tester);

    await tester.ensureVisible(find.byKey(const Key('password_field')));
    await tester.tap(find.byKey(const Key('password_field')));
    await tester.pump();

    expect(voice.stopCalls, 1);
    expect(find.textContaining('密碼只能手動輸入'), findsWidgets);
  });

  testWidgets(
    'voice active highlights big container and modified fields, and restores when voice ends',
    (tester) async {
      final voice = FakeRegistrationVoiceClient();
      await tester.pumpWidget(
        MaterialApp(home: RegisterPage(voiceClient: voice)),
      );
      await tester.pumpAndSettle();

      // Initially, voice is idle: no indicator pill, fields have default styling
      expect(
        find.byKey(const Key('voice_active_indicator_pill')),
        findsNothing,
      );
      final initialNameField = tester.widget<AnimatedInputField>(
        find.byKey(const Key('name_field')),
      );
      expect(initialNameField.borderColor, isNull);

      // Start voice -> active state entered
      await startVoice(tester);
      await tester.pump();
      expect(
        find.byKey(const Key('voice_active_indicator_pill')),
        findsOneWidget,
      );

      // Form card has animated GlassCard
      final formCard = tester.widget<GlassCard>(
        find.byKey(const Key('registration_form_card')),
      );
      expect(formCard.border, isNotNull);

      // Send patch modifying nickname and age
      voice.emit(
        const RegistrationVoiceEvent('form_patch', {
          'base_revision': 0,
          'revision': 1,
          'changes': {'nickname': '小明', 'age': 28},
          'rejected': [],
          'warnings': [],
        }),
      );
      await tester.pump();

      // nickname and age fields now show custom highlighted border and shadow
      final modifiedNameField = tester.widget<AnimatedInputField>(
        find.byKey(const Key('name_field')),
      );
      expect(modifiedNameField.borderColor, isNotNull);
      expect(modifiedNameField.boxShadow, isNotNull);

      final modifiedAgeField = tester.widget<AnimatedInputField>(
        find.byKey(const Key('age_field')),
      );
      expect(modifiedAgeField.borderColor, isNotNull);

      // Unmodified field (email) remains unhighlighted
      final unmodifiedEmailField = tester.widget<AnimatedInputField>(
        find.byKey(const Key('email_field')),
      );
      expect(unmodifiedEmailField.borderColor, isNull);

      // Manual edit on nickname clears its voice highlight
      await tester.enterText(find.byKey(const Key('name_field')), '小明手動');
      await tester.pump();
      final manuallyEditedNameField = tester.widget<AnimatedInputField>(
        find.byKey(const Key('name_field')),
      );
      expect(manuallyEditedNameField.borderColor, isNull);

      // Stop voice -> all indicators and highlights revert to default normal state
      await voice.stop();
      await tester.pump();

      expect(
        find.byKey(const Key('voice_active_indicator_pill')),
        findsNothing,
      );
      final revertedFormCard = tester.widget<GlassCard>(
        find.byKey(const Key('registration_form_card')),
      );
      expect(revertedFormCard.border, isNull);

      final revertedAgeField = tester.widget<AnimatedInputField>(
        find.byKey(const Key('age_field')),
      );
      expect(revertedAgeField.borderColor, isNull);
    },
  );
}
