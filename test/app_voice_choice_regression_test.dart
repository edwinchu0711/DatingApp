import 'package:dating_app/services/app_voice/app_voice_action_executor.dart';
import 'package:dating_app/services/app_voice/app_voice_interaction.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/services/app_voice/app_voice_visible_choice_registry.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/widgets/chat_choice_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RecordingInteraction extends AppVoiceInteractionController {
  RecordingInteraction({required super.preferences});
  int genericAnimations = 0;
  @override
  Future<void> animateAction(
    AppVoiceAction action, {
    AppVoiceTarget? target,
  }) async {
    genericAnimations++;
  }
}

class UnusedAuth implements AuthService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected authentication call');
}

class ChoiceScope implements AppVoicePageScope {
  int calls = 0;
  @override
  AppVoicePageContext get voiceContext =>
      const AppVoicePageContext(scope: 'ayue_public');
  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    calls++;
    return const AppVoiceActionResult.success('page handled the interaction');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'natural button phrases agree with server and reject mixed requests',
    () {
      for (final phrase in [
        '開始',
        '好，可以開始了',
        '嗯，那就開始吧',
        '麻煩你幫我開始',
        '可以套用',
        '幫我套用結果吧',
        '好，那我們繼續探索吧',
        '請直接開始性格探索',
      ]) {
        expect(appVoiceVisibleChoiceAction(phrase), 'confirm', reason: phrase);
      }
      for (final phrase in ['那先取消吧', '麻煩你幫我取消', '不要開始', '先不要套用了']) {
        expect(appVoiceVisibleChoiceAction(phrase), 'cancel', reason: phrase);
      }
      for (final phrase in [
        '開始前我想問一下',
        '可以取消嗎',
        '不要取消我想繼續聊',
        '我還沒確定',
        '幫我確認明天的行程',
      ]) {
        expect(appVoiceVisibleChoiceAction(phrase), isNull, reason: phrase);
      }
    },
  );

  test(
    'delegated exploration does not pre-tap the composer before the page',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = AppVoicePreferences();
      await prefs.load();
      await prefs.setPermission('public_ayue', true);
      await prefs.setPermission('memory_read', true);
      final interaction = RecordingInteraction(preferences: prefs);
      final scope = ChoiceScope();
      final owner = Object();
      AppVoiceScopeRegistry.instance.register(scope);
      AppVoiceVisibleChoiceRegistry.instance.register(
        owner,
        choiceId: 'choice',
        isCurrentRoute: () => true,
        isVisible: () => true,
        isAvailable: () => true,
        onSelected: (_, _) async {},
      );
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: UnusedAuth(),
        preferences: prefs,
        interaction: interaction,
      );
      addTearDown(() {
        AppVoiceScopeRegistry.instance.unregister(scope);
        AppVoiceVisibleChoiceRegistry.instance.unregister(owner);
        interaction.dispose();
      });
      for (final intent in ['personality.explore', 'ayue.public_query']) {
        final result = await executor.execute(
          AppVoiceAction(
            actionId: intent,
            intent: intent,
            confirmed: true,
            scope: 'ayue_public',
            baseRevision: 0,
            arguments: intent == 'personality.explore'
                ? {'message': '開始'}
                : {'question': '開始', 'domain': 'profile'},
          ),
        );
        expect(result.success, isTrue);
      }
      expect(scope.calls, 2);
      expect(interaction.genericAnimations, 0);
    },
  );

  testWidgets('assessment commit buttons render and accept spoken start once', (
    tester,
  ) async {
    final selected = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatChoiceControls(
            rawChoice: {
              'id': 'assessment-result',
              'state': 'pending',
              'expires_at':
                  DateTime.now()
                      .add(const Duration(minutes: 5))
                      .millisecondsSinceEpoch /
                  1000,
              'display': {'title': '套用探索結果', 'subtitle': '確認後才會更新個人資料'},
            },
            processing: false,
            onSelected: (id, action) async => selected.add('$id:$action'),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('確認'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    final registry = AppVoiceVisibleChoiceRegistry.instance;
    expect(
      (await registry.activate(
        appVoiceVisibleChoiceAction('好，可以開始了')!,
      )).activated,
      isTrue,
    );
    expect((await registry.activate('confirm')).activated, isFalse);
    expect(selected, ['assessment-result:confirm']);
    await tester.pumpWidget(const SizedBox());
  });
}
