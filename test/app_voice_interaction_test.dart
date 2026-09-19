import 'dart:async';

import 'package:dating_app/services/app_voice/app_voice_interaction.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/widgets/app_voice_assistant_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'animated interaction is the default and direct mode skips delays',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final preferences = AppVoicePreferences();
      await preferences.load();
      expect(preferences.interactionMode, AppVoiceInteractionMode.animated);
      expect(
        AppVoiceInteractionController.movementDuration,
        const Duration(milliseconds: 507),
      );
      expect(
        AppVoiceInteractionController.characterDelay,
        const Duration(milliseconds: 36),
      );
      expect(
        AppVoiceInteractionController.minimumTypingDuration,
        const Duration(milliseconds: 800),
      );

      var delayCalls = 0;
      final controller = AppVoiceInteractionController(
        preferences: preferences,
        delay: (_) async {
          delayCalls++;
        },
      )..updateEnvironment(const Size(400, 800), reduceMotion: false);
      addTearDown(controller.dispose);

      await preferences.setInteractionMode(AppVoiceInteractionMode.direct);
      await controller.animateTap(fallback: const Offset(100, 200));

      expect(delayCalls, 0);
      expect(controller.visible, isFalse);
    },
  );

  testWidgets('registered anchor supplies the real cursor destination', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    final controller = AppVoiceInteractionController(
      preferences: preferences,
      delay: (_) async {},
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: AppVoiceInteractionAnchor(
            controller: controller,
            anchorIds: const <String>['real-target'],
            child: const SizedBox(
              key: Key('real-target-widget'),
              width: 120,
              height: 60,
            ),
          ),
        ),
      ),
    );
    controller.updateEnvironment(
      tester.view.physicalSize / tester.view.devicePixelRatio,
      reduceMotion: false,
    );
    await tester.pump();

    await controller.animateTap(
      anchorIds: const <String>['real-target'],
      fallback: const Offset(10, 10),
    );

    expect(
      controller.position,
      tester.getCenter(find.byKey(const Key('real-target-widget'))),
    );
    expect(controller.pulse, 1);
    expect(controller.pressed, isFalse);
    controller.cancelVisuals();
    await tester.pump();
  });

  testWidgets('offscreen registered anchor scrolls into view before tapping', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    final controller = AppVoiceInteractionController(
      preferences: preferences,
      delay: (_) async {},
    );
    final scrollController = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scrollController.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            controller: scrollController,
            child: Column(
              children: [
                const SizedBox(height: 1200),
                AppVoiceInteractionAnchor(
                  controller: controller,
                  anchorIds: const <String>['offscreen-target'],
                  child: const SizedBox(
                    key: Key('offscreen-target-widget'),
                    width: 120,
                    height: 60,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    controller.updateEnvironment(
      tester.view.physicalSize / tester.view.devicePixelRatio,
      reduceMotion: false,
    );
    await tester.pump();
    expect(
      controller.hasVisibleAnchor(const <String>['offscreen-target']),
      isFalse,
    );

    final ready = controller.waitForAnchor('offscreen-target');
    await tester.pump();
    await tester.pumpAndSettle();

    expect(await ready, isTrue);
    expect(scrollController.offset, greaterThan(0));
    expect(
      controller.hasVisibleAnchor(const <String>['offscreen-target']),
      isTrue,
    );
  });

  testWidgets('root overlay paints the cursor without blocking real taps', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    final navigatorKey = GlobalKey<NavigatorState>();
    var taps = 0;

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: AppVoiceAssistantOverlay(
          navigatorKey: navigatorKey,
          preferences: preferences,
          debugForceVisible: true,
          child: Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const Key('under-cursor-button'),
                onPressed: () => taps++,
                child: const Text('可點擊'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final interaction = AppVoiceInteractionController.instance;
    final destination = tester.getCenter(
      find.byKey(const Key('under-cursor-button')),
    );

    final animation = interaction.animateTap(fallback: destination);
    await tester.pump();
    expect(
      find.byKey(const Key('app_voice_interaction_cursor')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('app_voice_interaction_cursor_arrow')),
      findsOneWidget,
    );
    expect(
      tester.getSize(
        find.byKey(const Key('app_voice_interaction_cursor_arrow')),
      ),
      const Size(36 * (.66 * .9), 40 * (.66 * .9)),
    );
    expect(find.byIcon(Icons.touch_app_rounded), findsNothing);
    expect(find.byKey(const Key('app_voice_interaction_ripple')), findsNothing);
    expect(interaction.visible, isTrue);
    // Flush the queued controller update before advancing the position tween.
    await tester.pump();
    await tester.pump(AppVoiceInteractionController.movementDuration);
    final arrow = tester.renderObject<RenderBox>(
      find.byKey(const Key('app_voice_interaction_cursor_arrow')),
    );
    expect(
      (arrow.localToGlobal(const Offset(4 * .66 * .9, 2 * .66 * .9)) -
              destination)
          .distance,
      lessThan(.01),
    );
    await tester.pump(AppVoiceInteractionController.pressDuration);
    expect(
      (arrow.localToGlobal(const Offset(4 * .66 * .9, 2 * .66 * .9)) -
              destination)
          .distance,
      lessThan(.01),
    );
    await tester.pump(AppVoiceInteractionController.releaseDuration);
    await animation;

    await tester.tap(find.byKey(const Key('under-cursor-button')));
    await tester.pump();
    expect(taps, 1);

    interaction.cancelVisuals();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('registered composer receives visible voice typing then clears', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    final controller = AppVoiceInteractionController(
      preferences: preferences,
      delay: (_) async {},
    );
    addTearDown(controller.dispose);
    final textController = TextEditingController();
    addTearDown(textController.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppVoiceInteractionAnchor(
            controller: controller,
            anchorIds: const <String>['voice.chat.composer'],
            textController: textController,
            child: TextField(controller: textController),
          ),
        ),
      ),
    );
    controller.updateEnvironment(
      tester.view.physicalSize / tester.view.devicePixelRatio,
      reduceMotion: false,
    );
    await tester.pump();

    final found = await controller.typeRegisteredText(
      const <String>['voice.chat.composer'],
      '要傳送的訊息',
      tapFirst: false,
    );
    expect(found, isTrue);
    expect(textController.text, '要傳送的訊息');

    controller.clearRegisteredText(const <String>['voice.chat.composer']);
    expect(textController.text, isEmpty);
    controller.cancelVisuals();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('leaving a page completes active typing before detaching', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    final waits = <Completer<void>>[];
    final controller = AppVoiceInteractionController(
      preferences: preferences,
      delay: (_) {
        final wait = Completer<void>();
        waits.add(wait);
        return wait.future;
      },
    );
    addTearDown(controller.dispose);
    final textController = TextEditingController();
    addTearDown(textController.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppVoiceInteractionAnchor(
            controller: controller,
            anchorIds: const <String>['leaving-field'],
            textController: textController,
            child: TextField(controller: textController),
          ),
        ),
      ),
    );
    controller.updateEnvironment(
      tester.view.physicalSize / tester.view.devicePixelRatio,
      reduceMotion: false,
    );
    await tester.pump();

    final typing = controller.typeRegisteredText(
      const <String>['leaving-field'],
      '離開前必須完整保留',
      tapFirst: false,
    );
    await tester.pump();
    expect(waits, isNotEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    var completed = false;
    unawaited(typing.whenComplete(() => completed = true));
    for (var attempt = 0; attempt < 100 && !completed; attempt++) {
      for (final wait in waits.toList()) {
        if (!wait.isCompleted) wait.complete();
      }
      await tester.pump();
    }
    expect(completed, isTrue);
    await typing;

    expect(textController.text, '離開前必須完整保留');
    expect(waits.length, 1);
  });

  test('typing is progressive but always commits the complete value', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    final controller = AppVoiceInteractionController(
      preferences: preferences,
      delay: (_) async {},
    )..updateEnvironment(const Size(400, 800), reduceMotion: false);
    addTearDown(controller.dispose);
    final textController = TextEditingController();
    addTearDown(textController.dispose);
    final observed = <String>[];
    textController.addListener(() => observed.add(textController.text));

    const target = '阿月正在快速逐字輸入這一段內容。';
    await controller.typeText(textController, target, tapFirst: false);

    expect(textController.text, target);
    expect(observed.length, greaterThan(3));
    expect(observed.last, target);
  });

  test(
    'a new action resumes progressive typing after an earlier barge-in',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final preferences = AppVoicePreferences();
      await preferences.load();
      final controller = AppVoiceInteractionController(
        preferences: preferences,
        delay: (_) async {},
      )..updateEnvironment(const Size(400, 800), reduceMotion: false);
      addTearDown(controller.dispose);
      final textController = TextEditingController();
      addTearDown(textController.dispose);
      final observed = <String>[];
      textController.addListener(() => observed.add(textController.text));

      controller.cancelVisuals();
      controller.resumeForAction();
      await controller.typeText(
        textController,
        '新的語音動作要看得到逐字輸入',
        tapFirst: false,
      );

      expect(observed.length, greaterThan(3));
      expect(observed.last, '新的語音動作要看得到逐字輸入');
    },
  );

  test('queued animations keep action order and never overlap', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    final controller = AppVoiceInteractionController(
      preferences: preferences,
      delay: (_) async {},
    )..updateEnvironment(const Size(400, 800), reduceMotion: false);
    addTearDown(controller.dispose);

    final first = controller.animateTap(fallback: const Offset(70, 120));
    final second = controller.animateTap(fallback: const Offset(260, 510));
    await Future.wait(<Future<void>>[first, second]);

    expect(controller.pulse, 2);
    expect(controller.position, const Offset(260, 510));
  });

  test('long text uses bounded progressive updates', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    final controller = AppVoiceInteractionController(
      preferences: preferences,
      delay: (_) async {},
    )..updateEnvironment(const Size(400, 800), reduceMotion: false);
    addTearDown(controller.dispose);
    final textController = TextEditingController();
    addTearDown(textController.dispose);
    var updates = 0;
    textController.addListener(() => updates++);
    final target = List<String>.filled(1000, '字').join();

    await controller.typeText(textController, target, tapFirst: false);

    expect(textController.text, target);
    expect(updates, inInclusiveRange(10, 90));
  });

  test(
    'barge-in completes an active field instead of leaving half text',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final preferences = AppVoicePreferences();
      await preferences.load();
      final waits = <Completer<void>>[];
      final controller = AppVoiceInteractionController(
        preferences: preferences,
        delay: (_) {
          final completer = Completer<void>();
          waits.add(completer);
          return completer.future;
        },
      )..updateEnvironment(const Size(400, 800), reduceMotion: false);
      addTearDown(controller.dispose);
      final textController = TextEditingController();
      addTearDown(textController.dispose);

      final typing = controller.typeText(textController, '完整內容');
      await Future<void>.delayed(Duration.zero);
      expect(waits, isNotEmpty);

      controller.cancelVisuals();
      for (final wait in waits) {
        if (!wait.isCompleted) wait.complete();
      }
      await typing;

      expect(textController.text, '完整內容');
      expect(controller.visible, isFalse);
    },
  );

  test('reduced motion always uses direct presentation', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppVoicePreferences();
    await preferences.load();
    var delayCalls = 0;
    final controller = AppVoiceInteractionController(
      preferences: preferences,
      delay: (_) async {
        delayCalls++;
      },
    )..updateEnvironment(const Size(400, 800), reduceMotion: true);
    addTearDown(controller.dispose);

    await controller.animateTap(fallback: const Offset(100, 100));

    expect(delayCalls, 0);
    expect(controller.visible, isFalse);
  });
}
