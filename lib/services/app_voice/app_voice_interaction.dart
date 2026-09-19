import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'app_voice_models.dart';
import 'app_voice_preferences.dart';

typedef AppVoiceInteractionDelay = Future<void> Function(Duration duration);

/// Client-only presentation state for showing how App Voice performs an action.
///
/// This controller never invokes a business callback. The existing action
/// executor remains the only authority that can navigate, write or send data.
class AppVoiceInteractionController extends ChangeNotifier {
  AppVoiceInteractionController({
    AppVoicePreferences? preferences,
    AppVoiceInteractionDelay? delay,
  }) : preferences = preferences ?? AppVoicePreferences.instance,
       _delay = delay ?? Future<void>.delayed;

  static final AppVoiceInteractionController instance =
      AppVoiceInteractionController();

  final AppVoicePreferences preferences;
  final AppVoiceInteractionDelay _delay;
  final Map<String, Map<Object, Rect? Function()>> _anchors =
      <String, Map<Object, Rect? Function()>>{};
  final Map<String, Map<Object, Future<void> Function()>> _anchorRevealers =
      <String, Map<Object, Future<void> Function()>>{};
  final Map<String, Map<Object, TextEditingController>> _textInputs =
      <String, Map<Object, TextEditingController>>{};
  final Set<TextEditingController> _voiceTypedControllers =
      <TextEditingController>{};
  final Set<TextEditingController> _detachedTextInputs =
      <TextEditingController>{};

  Future<void> _queue = Future<void>.value();
  Timer? _hideTimer;
  VoidCallback? _activeTextCommit;
  TextEditingController? _activeTextController;
  Size _viewport = Size.zero;
  Offset _position = Offset.zero;
  bool _visible = false;
  bool _pressed = false;
  bool _reduceMotion = false;
  int _pulse = 0;
  int _generation = 0;
  String _typingPreview = '';
  DateTime? _suppressUntil;

  // 0.75x the previous cursor speed (380ms / 0.75 ≈ 507ms).
  static const Duration movementDuration = Duration(milliseconds: 507);
  static const Duration pressDuration = Duration(milliseconds: 90);
  static const Duration releaseDuration = Duration(milliseconds: 55);
  static const Duration characterDelay = Duration(milliseconds: 36);
  static const Duration minimumTypingDuration = Duration(milliseconds: 800);

  bool get visible => _visible;
  bool get pressed => _pressed;
  int get pulse => _pulse;
  Offset get position => _position;
  String get typingPreview => _typingPreview;
  Map<String, bool> get screenInputState {
    final inputs = <TextEditingController>{
      for (final entry in _textInputs.entries)
        if (hasVisibleAnchor([entry.key])) ...entry.value.values,
    };
    return {
      'present': inputs.isNotEmpty,
      'has_draft': inputs.any((input) => input.text.trim().isNotEmpty),
      'typing': _activeTextController != null,
    };
  }

  bool get animationsEnabled =>
      preferences.interactionMode == AppVoiceInteractionMode.animated &&
      !_reduceMotion &&
      !_viewport.isEmpty &&
      (_suppressUntil == null || DateTime.now().isAfter(_suppressUntil!));

  /// A newly authorized action may animate even if the previous speech turn
  /// cancelled an older cursor/typing sequence during barge-in.
  void resumeForAction() {
    _suppressUntil = null;
  }

  /// Called by the root overlay. It intentionally does not notify while a
  /// widget is being built.
  void updateEnvironment(Size viewport, {required bool reduceMotion}) {
    final attaching = _viewport.isEmpty && !viewport.isEmpty;
    _viewport = viewport;
    _reduceMotion = reduceMotion;
    if (attaching) _suppressUntil = null;
    if (_position == Offset.zero && !viewport.isEmpty) {
      _position = Offset(viewport.width * .78, viewport.height * .68);
    }
    if (reduceMotion && _visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => cancelVisuals());
    }
  }

  void clearEnvironment() {
    _viewport = Size.zero;
    _reduceMotion = false;
    cancelVisuals();
  }

  void registerAnchors(
    Object token,
    Iterable<String> ids,
    Rect? Function() resolveRect, {
    Future<void> Function()? reveal,
  }) {
    unregisterAnchors(token);
    for (final rawId in ids) {
      final id = rawId.trim();
      if (id.isEmpty) continue;
      (_anchors[id] ??= <Object, Rect? Function()>{})[token] = resolveRect;
      if (reveal != null) {
        (_anchorRevealers[id] ??= <Object, Future<void> Function()>{})[token] =
            reveal;
      }
    }
  }

  void unregisterAnchors(Object token) {
    final empty = <String>[];
    for (final entry in _anchors.entries) {
      entry.value.remove(token);
      if (entry.value.isEmpty) empty.add(entry.key);
    }
    for (final id in empty) {
      _anchors.remove(id);
    }
    final emptyRevealers = <String>[];
    for (final entry in _anchorRevealers.entries) {
      entry.value.remove(token);
      if (entry.value.isEmpty) emptyRevealers.add(entry.key);
    }
    for (final id in emptyRevealers) {
      _anchorRevealers.remove(id);
    }
    final emptyInputs = <String>[];
    var cancelledActiveText = false;
    for (final entry in _textInputs.entries) {
      final removed = entry.value.remove(token);
      if (removed != null &&
          !_textInputs.values.any((inputs) => inputs.containsValue(removed))) {
        if (identical(_activeTextController, removed)) {
          _activeTextCommit?.call();
          _activeTextCommit = null;
          _activeTextController = null;
          _generation++;
          _hideTimer?.cancel();
          _visible = false;
          _pressed = false;
          _typingPreview = '';
          cancelledActiveText = true;
        }
        _detachedTextInputs.add(removed);
        _voiceTypedControllers.remove(removed);
      }
      if (entry.value.isEmpty) emptyInputs.add(entry.key);
    }
    for (final id in emptyInputs) {
      _textInputs.remove(id);
    }
    if (cancelledActiveText) notifyListeners();
  }

  void registerTextInput(
    Object token,
    Iterable<String> ids,
    TextEditingController controller,
  ) {
    _detachedTextInputs.remove(controller);
    for (final rawId in ids) {
      final id = rawId.trim();
      if (id.isEmpty) continue;
      (_textInputs[id] ??= <Object, TextEditingController>{})[token] =
          controller;
    }
  }

  Rect? _resolveAnchor(Iterable<String> ids) {
    for (final id in ids) {
      final resolvers = _anchors[id];
      if (resolvers == null) continue;
      for (final resolver in resolvers.values.toList().reversed) {
        final rect = resolver();
        if (rect != null &&
            rect.isFinite &&
            rect.width > 0 &&
            rect.height > 0 &&
            (_viewport.isEmpty || rect.overlaps(Offset.zero & _viewport))) {
          return rect;
        }
      }
    }
    return null;
  }

  bool hasVisibleAnchor(Iterable<String> ids) => _resolveAnchor(ids) != null;

  Future<bool> waitForAnchor(
    String id, {
    Duration timeout = const Duration(milliseconds: 900),
  }) async {
    if (!animationsEnabled) return false;
    final deadline = DateTime.now().add(timeout);
    var revealAttempted = false;
    while (DateTime.now().isBefore(deadline)) {
      if (hasVisibleAnchor(<String>[id])) return true;
      if (!revealAttempted) {
        final revealers = _anchorRevealers[id];
        if (revealers != null && revealers.isNotEmpty) {
          revealAttempted = true;
          await revealers.values.last();
          continue;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    return hasVisibleAnchor(<String>[id]);
  }

  Future<T> _serialized<T>(Future<T> Function() operation) {
    final completer = Completer<T>();
    _queue = _queue.catchError((Object _) {}).then((_) async {
      try {
        completer.complete(await operation());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  List<String> _anchorIdsForAction(
    AppVoiceAction action, {
    AppVoiceTarget? target,
  }) {
    final ids = <String>[
      if (target?.ref.trim().isNotEmpty == true) target!.ref,
      if ('${action.arguments['target_ref'] ?? ''}'.trim().isNotEmpty)
        '${action.arguments['target_ref']}'.trim(),
      'voice.intent.${action.intent}',
    ];
    if (action.intent == 'app.navigate') {
      final destination = '${action.arguments['destination'] ?? ''}'.trim();
      if (destination.isNotEmpty) {
        ids.insert(0, 'voice.nav.$destination');
        ids.add('voice.destination.$destination');
        final parentTab = switch (destination) {
          'profile_edit' || 'memory' || 'create_post' => 'profile',
          'voice_settings' => 'settings',
          'matching_ayue' || 'match_hub' => 'matching',
          _ => '',
        };
        if (parentTab.isNotEmpty) ids.insert(0, 'voice.nav.$parentTab');
      }
    }
    if (action.intent == 'settings.open') ids.insert(0, 'voice.nav.settings');
    if (action.intent == 'match.query' &&
        '${action.arguments['view'] ?? ''}' == 'hub') {
      ids.insert(0, 'voice.nav.matching');
    }
    if (action.intent == 'settings.set') {
      final settingKey = '${action.arguments['key'] ?? ''}'.trim();
      if (settingKey.isNotEmpty) ids.insert(0, 'voice.setting.$settingKey');
    }
    if (action.intent.startsWith('profile.')) {
      ids.insert(0, 'voice.nav.profile');
    }
    if (action.intent == 'ui.choice.activate') {
      final choice = '${action.arguments['action'] ?? ''}'.trim();
      if (choice.isNotEmpty) ids.insert(0, 'voice.choice.$choice');
    }
    return ids;
  }

  bool _hasVisibleEffect(AppVoiceAction action) {
    final intent = action.intent;
    return intent == 'app.navigate' ||
        intent == 'settings.open' ||
        intent == 'settings.set' ||
        intent == 'ui.target.select' ||
        intent == 'ui.choice.activate' ||
        intent == 'chat.open' ||
        intent == 'chat.request_send' ||
        intent == 'memory.add' ||
        intent == 'personality.explore' ||
        intent == 'routine.run' ||
        intent == 'match.query' && action.arguments['view'] == 'hub' ||
        intent.startsWith('profile.') ||
        intent.startsWith('post.') ||
        intent.startsWith('calendar.') && intent != 'calendar.query' ||
        intent.startsWith('date.') && intent != 'date.query' ||
        intent.startsWith('match.') && intent != 'match.query' ||
        intent.startsWith('ayue.');
  }

  Future<void> animateAction(AppVoiceAction action, {AppVoiceTarget? target}) {
    if (!animationsEnabled || !_hasVisibleEffect(action)) {
      return Future<void>.value();
    }
    final anchorIds = _anchorIdsForAction(action, target: target);
    if (!hasVisibleAnchor(anchorIds)) return Future<void>.value();
    return animateTap(anchorIds: anchorIds);
  }

  Future<void> animateTap({
    Iterable<String> anchorIds = const <String>[],
    Offset? fallback,
  }) {
    if (!animationsEnabled) return Future<void>.value();
    final scheduledGeneration = _generation;
    return _serialized<void>(
      () => scheduledGeneration != _generation
          ? Future<void>.value()
          : _animateTapNow(anchorIds: anchorIds, fallback: fallback),
    );
  }

  Future<void> _animateTapNow({
    required Iterable<String> anchorIds,
    Offset? fallback,
  }) async {
    if (!animationsEnabled) return;
    _hideTimer?.cancel();
    final generation = _generation;
    final rect = _resolveAnchor(anchorIds);
    final requested = rect?.center ?? fallback ?? _fallbackPosition;
    _position = _clampPosition(requested);
    _typingPreview = '';
    _visible = true;
    _pressed = false;
    notifyListeners();
    await _delay(movementDuration);
    if (generation != _generation || !animationsEnabled) return;
    _pressed = true;
    _pulse++;
    notifyListeners();
    await _delay(pressDuration);
    if (generation != _generation || !animationsEnabled) return;
    _pressed = false;
    notifyListeners();
    await _delay(releaseDuration);
    _scheduleHide();
  }

  Offset get _fallbackPosition => _viewport.isEmpty
      ? const Offset(180, 420)
      : Offset(_viewport.width * .72, _viewport.height * .62);

  Offset _clampPosition(Offset value) {
    if (_viewport.isEmpty) return value;
    return Offset(
      value.dx.clamp(22.0, math.max(22.0, _viewport.width - 22.0)),
      value.dy.clamp(32.0, math.max(32.0, _viewport.height - 32.0)),
    );
  }

  Future<void> typeText(
    TextEditingController controller,
    String targetText, {
    Iterable<String> anchorIds = const <String>[],
    bool tapFirst = true,
  }) {
    final finalText = targetText;
    if (!animationsEnabled) {
      _setControllerText(controller, finalText);
      return Future<void>.value();
    }
    final scheduledGeneration = _generation;
    return _serialized<void>(() async {
      if (scheduledGeneration != _generation) {
        _setControllerText(controller, finalText);
        return;
      }
      final operationGeneration = _generation;
      _activeTextController = controller;
      _activeTextCommit = () => _setControllerText(controller, finalText);
      try {
        if (tapFirst) {
          await _animateTapNow(
            anchorIds: anchorIds,
            fallback: _fallbackPosition,
          );
        } else {
          final rect = _resolveAnchor(anchorIds);
          if (rect != null) _position = _clampPosition(rect.center);
          _hideTimer?.cancel();
          _visible = true;
          notifyListeners();
        }
        if (!animationsEnabled || operationGeneration != _generation) return;
        final generation = operationGeneration;
        final current = controller.text;
        var prefix = 0;
        final commonLength = math.min(current.length, finalText.length);
        while (prefix < commonLength && current[prefix] == finalText[prefix]) {
          prefix++;
        }
        if (prefix < current.length) {
          _setControllerText(controller, finalText.substring(0, prefix));
        }
        final remaining = finalText.length - prefix;
        final chunk = math.max(1, (remaining / 84).ceil());
        final steps = math.max(1, (remaining / chunk).ceil());
        final stepDelay = Duration(
          milliseconds: math.max(
            characterDelay.inMilliseconds,
            (minimumTypingDuration.inMilliseconds / steps).ceil(),
          ),
        );
        for (var end = prefix + chunk; end <= finalText.length; end += chunk) {
          if (generation != _generation || !animationsEnabled) break;
          _setControllerText(
            controller,
            finalText.substring(0, math.min(end, finalText.length)),
          );
          await _delay(stepDelay);
        }
      } finally {
        _setControllerText(controller, finalText);
        if (identical(_activeTextController, controller)) {
          _activeTextCommit = null;
          _activeTextController = null;
        }
        if (!_detachedTextInputs.contains(controller)) _scheduleHide();
      }
    });
  }

  Future<bool> typeRegisteredText(
    Iterable<String> anchorIds,
    String text, {
    bool tapFirst = true,
  }) async {
    if (!animationsEnabled) return false;
    TextEditingController? textController;
    for (final id in anchorIds) {
      final candidates = _textInputs[id];
      if (candidates != null && candidates.isNotEmpty) {
        textController = candidates.values.last;
        break;
      }
    }
    if (textController == null) return false;
    await typeText(
      textController,
      text,
      anchorIds: anchorIds,
      tapFirst: tapFirst,
    );
    if (_detachedTextInputs.contains(textController)) return false;
    _voiceTypedControllers.add(textController);
    return true;
  }

  void clearRegisteredText(Iterable<String> anchorIds) {
    for (final id in anchorIds) {
      final candidates = _textInputs[id];
      if (candidates == null || candidates.isEmpty) continue;
      final controller = candidates.values.last;
      if (!_voiceTypedControllers.remove(controller)) return;
      _setControllerText(controller, '');
      return;
    }
  }

  Future<void> previewText(
    String text, {
    Iterable<String> anchorIds = const <String>[],
    bool tapFirst = true,
  }) {
    final normalized = text.trim();
    if (!animationsEnabled || normalized.isEmpty) return Future<void>.value();
    final bounded = normalized.length > 180
        ? '${normalized.substring(0, 177)}…'
        : normalized;
    final scheduledGeneration = _generation;
    return _serialized<void>(() async {
      if (scheduledGeneration != _generation) return;
      final operationGeneration = _generation;
      if (tapFirst) {
        await _animateTapNow(anchorIds: anchorIds, fallback: _fallbackPosition);
      } else {
        final rect = _resolveAnchor(anchorIds);
        if (rect != null) _position = _clampPosition(rect.center);
        _hideTimer?.cancel();
        _visible = true;
        notifyListeners();
      }
      if (!animationsEnabled || operationGeneration != _generation) return;
      final generation = operationGeneration;
      final chunk = math.max(1, (bounded.length / 60).ceil());
      for (var end = chunk; end <= bounded.length; end += chunk) {
        if (generation != _generation || !animationsEnabled) break;
        _typingPreview = bounded.substring(0, math.min(end, bounded.length));
        _visible = true;
        notifyListeners();
        await _delay(characterDelay);
      }
      if (generation == _generation && animationsEnabled) {
        _typingPreview = bounded;
        notifyListeners();
        await _delay(const Duration(milliseconds: 90));
      }
      _typingPreview = '';
      notifyListeners();
      _scheduleHide();
    });
  }

  void _setControllerText(TextEditingController controller, String text) {
    if (_detachedTextInputs.contains(controller)) return;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 520), () {
      if (!_visible) return;
      _visible = false;
      _pressed = false;
      _typingPreview = '';
      notifyListeners();
    });
  }

  /// Stops only the presentation. Any active text field is completed
  /// atomically so barge-in never leaves a half-written draft.
  void cancelVisuals() {
    _generation++;
    _suppressUntil = DateTime.now().add(const Duration(milliseconds: 500));
    _hideTimer?.cancel();
    _activeTextCommit?.call();
    _activeTextCommit = null;
    _activeTextController = null;
    _visible = false;
    _pressed = false;
    _typingPreview = '';
    notifyListeners();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _anchors.clear();
    _anchorRevealers.clear();
    _textInputs.clear();
    _voiceTypedControllers.clear();
    _detachedTextInputs.clear();
    super.dispose();
  }
}

/// Registers a visible Flutter widget as a local-only voice animation target.
class AppVoiceInteractionAnchor extends StatefulWidget {
  const AppVoiceInteractionAnchor({
    super.key,
    required this.anchorIds,
    required this.child,
    this.controller,
    this.textController,
  });

  final List<String> anchorIds;
  final Widget child;
  final AppVoiceInteractionController? controller;
  final TextEditingController? textController;

  @override
  State<AppVoiceInteractionAnchor> createState() =>
      _AppVoiceInteractionAnchorState();
}

class _AppVoiceInteractionAnchorState extends State<AppVoiceInteractionAnchor> {
  final Object _token = Object();
  final GlobalKey _renderKey = GlobalKey();

  AppVoiceInteractionController get _controller =>
      widget.controller ?? AppVoiceInteractionController.instance;

  @override
  void initState() {
    super.initState();
    _scheduleRegistration();
  }

  @override
  void didUpdateWidget(covariant AppVoiceInteractionAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    (oldWidget.controller ?? AppVoiceInteractionController.instance)
        .unregisterAnchors(_token);
    _scheduleRegistration();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleRegistration();
  }

  void _scheduleRegistration() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.registerAnchors(
        _token,
        widget.anchorIds,
        _rect,
        reveal: _reveal,
      );
      final textController = widget.textController;
      if (textController != null) {
        _controller.registerTextInput(_token, widget.anchorIds, textController);
      }
    });
  }

  Rect? _rect() {
    final context = _renderKey.currentContext;
    final renderObject = context?.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      return null;
    }
    final origin = renderObject.localToGlobal(Offset.zero);
    var visible = (origin & renderObject.size).intersect(
      Offset.zero & MediaQuery.sizeOf(context!),
    );
    RenderObject? ancestor = renderObject.parent;
    while (ancestor != null) {
      if (ancestor is RenderAbstractViewport && ancestor is RenderBox) {
        final viewportBox = ancestor as RenderBox;
        visible = visible.intersect(
          viewportBox.localToGlobal(Offset.zero) & viewportBox.size,
        );
      }
      ancestor = ancestor.parent;
    }
    if (visible.isEmpty) return null;
    final hits = BoxHitTestResult();
    WidgetsBinding.instance.hitTestInView(
      hits,
      visible.center,
      View.of(context).viewId,
    );
    // A floating nav bar, app bar or another route can cover a laid-out tile.
    if (!hits.path.any((entry) => identical(entry.target, renderObject))) {
      // Non-interactive anchors can hit their containing surface instead.
      final firstHit = hits.path.firstOrNull?.target;
      RenderObject? parent = renderObject.parent;
      while (parent != null && !identical(parent, firstHit)) {
        parent = parent.parent;
      }
      if (parent == null) return null;
    }
    return visible;
  }

  Future<void> _reveal() async {
    final targetContext = _renderKey.currentContext;
    if (targetContext == null || !targetContext.mounted) return;
    await Scrollable.ensureVisible(
      targetContext,
      alignment: 0.5,
      duration: AppVoiceInteractionController.movementDuration,
      curve: Curves.easeOutCubic,
    );
    await WidgetsBinding.instance.endOfFrame;
  }

  @override
  void dispose() {
    _controller.unregisterAnchors(_token);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: _renderKey, child: widget.child);
}
