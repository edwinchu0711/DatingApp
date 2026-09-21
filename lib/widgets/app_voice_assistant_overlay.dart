import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../services/onboarding_access_controller.dart';
import '../services/app_voice/app_voice_coordinator.dart';
import '../services/app_voice/app_voice_interaction.dart';
import '../services/app_voice/app_voice_draft.dart';
import 'voice_date_plan_cards.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_preferences.dart';
import '../services/app_voice/app_voice_platform.dart';
import '../theme/app_typography.dart';

const double _appContentMaxWidth = 1200;
const double _voiceSplitBreakpoint = 840;
const double _voicePanelMinWidth = 360;
const double _voicePanelMaxWidth = 520;
const double _voiceCursorScale = .66 * .9;
const Size _voiceCursorSize = Size(
  36 * _voiceCursorScale,
  40 * _voiceCursorScale,
);
const Offset _voiceCursorTip = Offset(
  4 * _voiceCursorScale,
  2 * _voiceCursorScale,
);

class AppVoiceAssistantOverlay extends StatefulWidget {
  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;
  final bool debugForceVisible;
  final AppVoiceCoordinator? coordinator;
  final AppVoicePreferences? preferences;

  const AppVoiceAssistantOverlay({
    super.key,
    required this.child,
    required this.navigatorKey,
    this.debugForceVisible = false,
    this.coordinator,
    this.preferences,
  });

  @override
  State<AppVoiceAssistantOverlay> createState() =>
      _AppVoiceAssistantOverlayState();
}

class _AppVoiceAssistantOverlayState extends State<AppVoiceAssistantOverlay> {
  late final AppVoiceCoordinator _coordinator;
  late final AppVoicePreferences _preferences;
  late final bool _ownsCoordinator;
  Offset? _dragPosition;
  bool _fullScreen = false;

  @override
  void initState() {
    super.initState();
    _ownsCoordinator = widget.coordinator == null;
    _preferences = widget.preferences ?? AppVoicePreferences.instance;
    _coordinator =
        widget.coordinator ??
        AppVoiceCoordinator(
          navigatorKey: widget.navigatorKey,
          preferences: _preferences,
        );
    _preferences.addListener(_preferencesChanged);
    unawaited(_preferences.load());
  }

  void _preferencesChanged() {
    if (!_preferences.mascotVisible) unawaited(_coordinator.stopAndCollapse());
    if (_preferences.interactionMode == AppVoiceInteractionMode.direct) {
      _coordinator.interaction.cancelVisuals();
    }
    if (mounted) setState(() {});
  }

  void _toggleFromMascot() {
    if (_coordinator.expanded) {
      unawaited(_coordinator.stopAndCollapse());
    } else {
      unawaited(_coordinator.toggle());
    }
  }

  @override
  void dispose() {
    _preferences.removeListener(_preferencesChanged);
    _coordinator.interaction.clearEnvironment();
    if (_ownsCoordinator) _coordinator.dispose();
    super.dispose();
  }

  bool get _visible {
    final access = OnboardingAccessController.instance;
    if (access.enforcementActive &&
        (!access.normalNavigationAllowed ||
            access.userId != AppSession.instance.userId)) {
      return false;
    }
    if (!_preferences.mascotVisible) return false;
    if (widget.debugForceVisible) return true;
    return appVoicePlatformSupported() &&
        AppSession.instance.userId != null &&
        AppSession.instance.profileReady;
  }

  Offset _positionFor(BoxConstraints constraints, EdgeInsets padding) {
    const side = 8.0;
    const mascotWidth = 64.0;
    const mascotHeight = 70.0;
    final minX = side;
    final maxX = (constraints.maxWidth - mascotWidth - side).clamp(
      minX,
      double.infinity,
    );
    final minY = padding.top + 6;
    final maxY = (constraints.maxHeight - padding.bottom - mascotHeight - side)
        .clamp(minY, double.infinity);
    final stored = Offset(
      minX + (maxX - minX) * _preferences.positionX,
      minY + (maxY - minY) * _preferences.positionY,
    );
    final requested = _dragPosition ?? stored;
    return Offset(
      requested.dx.isFinite ? requested.dx.clamp(minX, maxX) : maxX,
      requested.dy.isFinite ? requested.dy.clamp(minY, maxY) : minY,
    );
  }

  void _savePosition(
    Offset position,
    BoxConstraints constraints,
    EdgeInsets padding,
  ) {
    const side = 8.0;
    const mascotWidth = 64.0;
    const mascotHeight = 70.0;
    final minX = side;
    final maxX = (constraints.maxWidth - mascotWidth - side).clamp(
      minX,
      double.infinity,
    );
    final minY = padding.top + 6;
    final maxY = (constraints.maxHeight - padding.bottom - mascotHeight - side)
        .clamp(minY, double.infinity);
    final x = maxX == minX ? 0.0 : (position.dx - minX) / (maxX - minX);
    final y = maxY == minY ? 0.0 : (position.dy - minY) / (maxY - minY);
    unawaited(_preferences.setMascotPosition(x, y));
    setState(() => _dragPosition = null);
  }

  @override
  Widget build(BuildContext context) {
    return Overlay.wrap(
      child: AnimatedBuilder(
        animation: Listenable.merge([
          _coordinator,
          _coordinator.interaction,
          _preferences,
          AppSession.instance,
          OnboardingAccessController.instance,
        ]),
        builder: (context, _) {
          final media = MediaQuery.of(context);
          final isFullScreen = _coordinator.expanded && _fullScreen;
          return LayoutBuilder(
            builder: (context, constraints) {
              final splitLayout =
                  isFullScreen &&
                  media.orientation == Orientation.landscape &&
                  constraints.maxWidth >= _voiceSplitBreakpoint;
              final panelWidth = splitLayout
                  ? _voicePanelWidth(constraints.maxWidth)
                  : 0.0;
              final page = _buildPageFrame(
                media: media,
                constraints: constraints,
                splitLayout: splitLayout,
                panelWidth: panelWidth,
              );
              if (!_visible) return page;

              // Keep the tappable mascot above the keyboard and clear of the
              // full-screen header/footer; use the same bounds when saving a
              // drag.
              final padding = EdgeInsets.only(
                top: media.padding.top + (isFullScreen ? 64 : 0),
                bottom:
                    (media.viewInsets.bottom > media.padding.bottom
                        ? media.viewInsets.bottom
                        : media.padding.bottom) +
                    (isFullScreen ? 76 : 0),
              );
              _coordinator.interaction.updateEnvironment(
                constraints.biggest,
                reduceMotion: media.disableAnimations,
              );
              final interactionPreviewOnLeft =
                  _coordinator.interaction.typingPreview.isNotEmpty &&
                  _coordinator.interaction.position.dx >
                      constraints.maxWidth * .62;
              final position = _positionFor(constraints, padding);
              final bubbleWidth = (constraints.maxWidth - 24).clamp(0.0, 264.0);
              final maxBubbleX = (constraints.maxWidth - bubbleWidth - 12)
                  .clamp(12.0, double.infinity);
              final bubbleX = (position.dx + 64 - bubbleWidth).clamp(
                12.0,
                maxBubbleX,
              );
              final showBelow = position.dy < constraints.maxHeight * 0.55;
              return Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  page,
                  AnimatedPositioned(
                    key: const Key('app_voice_interaction_cursor_position'),
                    duration: AppVoiceInteractionController.movementDuration,
                    curve: Curves.easeOutCubic,
                    left:
                        _coordinator.interaction.position.dx -
                        (interactionPreviewOnLeft ? 146 : 0) -
                        _voiceCursorTip.dx,
                    top:
                        _coordinator.interaction.position.dy -
                        _voiceCursorTip.dy,
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 100),
                        opacity: _coordinator.interaction.visible ? 1 : 0,
                        child: RepaintBoundary(
                          child: _AppVoiceInteractionCursor(
                            controller: _coordinator.interaction,
                            previewOnLeft: interactionPreviewOnLeft,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_coordinator.expanded && _fullScreen)
                    Positioned.fill(
                      key: const Key('app_voice_fullscreen_layer'),
                      child: _VoiceConversationSheet(
                        coordinator: _coordinator,
                        onMinimize: () => setState(() => _fullScreen = false),
                        splitLayout: splitLayout,
                      ),
                    ),
                  if (_coordinator.expanded && !_fullScreen)
                    Positioned(
                      key: const Key('app_voice_bubble'),
                      left: bubbleX,
                      top: showBelow ? position.dy + 72 : null,
                      bottom: showBelow
                          ? null
                          : constraints.maxHeight - position.dy + 8,
                      width: bubbleWidth,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: (constraints.maxHeight * .32).clamp(
                            100,
                            248,
                          ),
                        ),
                        child: _CompactVoiceBubble(
                          coordinator: _coordinator,
                          onExpand: () => setState(() => _fullScreen = true),
                        ),
                      ),
                    ),
                  if (!isFullScreen)
                    Positioned(
                      left: position.dx,
                      top: position.dy,
                      width: 64,
                      height: 70,
                      child: Semantics(
                        button: true,
                        label: '開啟阿月語音助理，可拖曳移動位置',
                        child: GestureDetector(
                          key: const Key('app_voice_mascot'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _toggleFromMascot,
                          onPanStart: (_) =>
                              setState(() => _dragPosition = position),
                          onPanUpdate: (details) => setState(
                            () => _dragPosition =
                                _positionFor(constraints, padding) +
                                details.delta,
                          ),
                          onPanEnd: (_) => _savePosition(
                            _positionFor(constraints, padding),
                            constraints,
                            padding,
                          ),
                          onPanCancel: () =>
                              setState(() => _dragPosition = null),
                          child: AnimatedScale(
                            scale: _coordinator.serverHearing ? 1.1 : 1,
                            duration: const Duration(milliseconds: 180),
                            child: Image.asset(
                              'assets/images/NavBar 愛心.webp',
                              fit: BoxFit.contain,
                              errorBuilder: (context, error, stackTrace) =>
                                  Material(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primaryContainer,
                                    shape: const CircleBorder(),
                                    child: const Icon(
                                      Icons.mic_rounded,
                                      size: 30,
                                    ),
                                  ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  static double _voicePanelWidth(double availableWidth) => (availableWidth * .4)
      .clamp(_voicePanelMinWidth, _voicePanelMaxWidth)
      .toDouble();

  Widget _buildPageFrame({
    required MediaQueryData media,
    required BoxConstraints constraints,
    required bool splitLayout,
    required double panelWidth,
  }) {
    final availableWidth = constraints.maxWidth;
    final pageWidth = splitLayout
        ? (availableWidth - panelWidth).clamp(0.0, availableWidth).toDouble()
        : availableWidth;
    final contentWidth = pageWidth > _appContentMaxWidth
        ? _appContentMaxWidth
        : pageWidth;
    return Align(
      key: const Key('app_content_frame'),
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: pageWidth,
        height: constraints.maxHeight,
        child: Center(
          child: ConstrainedBox(
            key: const Key('app_content_frame_content'),
            constraints: const BoxConstraints(maxWidth: _appContentMaxWidth),
            child: MediaQuery(
              data: media.copyWith(size: Size(contentWidth, media.size.height)),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class _AppVoiceInteractionCursor extends StatelessWidget {
  const _AppVoiceInteractionCursor({
    required this.controller,
    required this.previewOnLeft,
  });

  final AppVoiceInteractionController controller;
  final bool previewOnLeft;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final preview = controller.typingPreview;
    return SizedBox(
      key: const Key('app_voice_interaction_cursor'),
      width: preview.isEmpty ? _voiceCursorSize.width : 190,
      height: preview.isEmpty ? _voiceCursorSize.height : 96,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: previewOnLeft ? 146 : 0,
            child: AnimatedScale(
              scale: controller.pressed ? .84 : 1,
              // Keep the upper tip on the target throughout the press.
              alignment: const Alignment(2 * 4 / 36 - 1, 2 * 2 / 40 - 1),
              duration: const Duration(milliseconds: 80),
              child: CustomPaint(
                key: const Key('app_voice_interaction_cursor_arrow'),
                size: _voiceCursorSize,
                painter: const _AppVoiceCursorArrowPainter(),
              ),
            ),
          ),
          if (preview.isNotEmpty)
            Positioned(
              key: const Key('app_voice_typing_preview'),
              left: previewOnLeft ? 0 : 48,
              top: 8,
              child: Material(
                elevation: 4,
                color: colors.surface.withValues(alpha: .97),
                borderRadius: BorderRadius.circular(14),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 138),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: Text(
                      preview,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        height: 1.3,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A small pointer-shaped cursor used for App Voice's guided actions.
///
/// The silhouette follows the supplied pointer reference: a straight tail on
/// the left, a single point on the right, and a lower return point. Keeping it
/// as a painter avoids the circular touch icon and keeps the white outline and
/// shadow crisp at every device pixel ratio.
class _AppVoiceCursorArrowPainter extends CustomPainter {
  const _AppVoiceCursorArrowPainter();

  Path _path(Size size) {
    final sx = size.width / 36;
    final sy = size.height / 40;
    return Path()
      ..moveTo(4 * sx, 2 * sy)
      ..cubicTo(6 * sx, 2 * sy, 7 * sx, 3 * sy, 10 * sx, 6 * sy)
      ..lineTo(28 * sx, 21 * sy)
      ..cubicTo(34 * sx, 26 * sy, 32 * sx, 28 * sy, 26 * sx, 28 * sy)
      ..lineTo(22 * sx, 28 * sy)
      ..quadraticBezierTo(19 * sx, 28 * sy, 16 * sx, 31 * sy)
      ..lineTo(10 * sx, 35 * sy)
      ..cubicTo(5 * sx, 39 * sy, 3 * sx, 36 * sy, 3 * sx, 30 * sy)
      ..lineTo(2.7 * sx, 9 * sy)
      ..cubicTo(2.7 * sx, 5 * sy, 2 * sx, 2 * sy, 4 * sx, 2 * sy)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _path(size);
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: .48)
      ..style = PaintingStyle.fill
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2);
    canvas.drawPath(path.shift(const Offset(.6, 1)), shadow);

    final fill = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fill);

    final outline = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, outline);
  }

  @override
  bool shouldRepaint(covariant _AppVoiceCursorArrowPainter oldDelegate) =>
      false;
}

class _CompactVoiceBubble extends StatelessWidget {
  const _CompactVoiceBubble({
    required this.coordinator,
    required this.onExpand,
  });
  final AppVoiceCoordinator coordinator;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final message = coordinator.assistantReply.isNotEmpty
        ? coordinator.assistantReply
        : coordinator.message;
    final fontSize = message.runes.length > 160
        ? 13.0
        : message.runes.length > 70
        ? 14.0
        : 15.0;
    final outline = colors.outline.withValues(
      alpha: Theme.of(context).brightness == Brightness.dark ? .45 : .28,
    );
    return Material(
      key: const Key('app_voice_compact_card'),
      elevation: 3,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: outline, width: .8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 8, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    coordinator.microphoneActive ? '阿月 · 聆聽中' : '阿月',
                    key: const Key('app_voice_microphone_status'),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
                IconButton(
                  key: const Key('app_voice_expand'),
                  visualDensity: VisualDensity.compact,
                  tooltip: '全螢幕模式',
                  onPressed: onExpand,
                  icon: const Icon(Icons.open_in_full_rounded, size: 18),
                ),
                IconButton(
                  tooltip: '結束語音',
                  visualDensity: VisualDensity.compact,
                  onPressed: coordinator.stopAndCollapse,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            Divider(
              height: 8,
              thickness: 0.6,
              color: outline.withValues(alpha: .7),
            ),
            if (coordinator.waitSeconds >= 3 &&
                coordinator.waitLabel.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  '${coordinator.waitLabel} · ${coordinator.waitSeconds} 秒${coordinator.waitSeconds >= 30 ? '\n等待較久，請先不要重複操作。' : ''}',
                  key: const Key('app_voice_wait_detail'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            if (coordinator.activeTaskCount > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  key: const Key('app_voice_task_summary'),
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        coordinator.attentionTaskCount > 0
                            ? '${coordinator.attentionTaskCount} 項需要處理'
                                  '${coordinator.runningTaskCount > 0 ? '，${coordinator.runningTaskCount} 項執行中' : ''}'
                            : '${coordinator.runningTaskCount} 項任務進行中',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ],
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    message,
                    key: const Key('app_voice_message'),
                    softWrap: true,
                    overflow: TextOverflow.visible,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: fontSize,
                      height: 1.35,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ),
            ),
            if (!coordinator.microphoneActive)
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  key: const Key('app_voice_listen_button'),
                  tooltip: '重新開啟麥克風',
                  onPressed: coordinator.toggle,
                  icon: const Icon(Icons.mic_off_rounded, size: 18),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _VoiceConversationSheet extends StatefulWidget {
  const _VoiceConversationSheet({
    required this.coordinator,
    required this.onMinimize,
    required this.splitLayout,
  });
  final AppVoiceCoordinator coordinator;
  final VoidCallback onMinimize;
  final bool splitLayout;
  @override
  State<_VoiceConversationSheet> createState() =>
      _VoiceConversationSheetState();
}

class _VoiceConversationSheetState extends State<_VoiceConversationSheet> {
  static const double _fullScreenStatusFontSize = 13;

  final ScrollController _scroll = ScrollController();
  String _lastContent = '';
  bool _tasksExpanded = true;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final coordinator = widget.coordinator;
    final entries = coordinator.conversation;
    final signature = entries.map((e) => '${e.id}:${e.text}').join();
    if (signature != _lastContent) {
      _lastContent = signature;
      final follow = !_scroll.hasClients || _scroll.position.extentAfter < 100;
      if (follow) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scroll.hasClients) {
            _scroll.animateTo(
              _scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
            );
          }
        });
      }
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final panel = Material(
          key: widget.splitLayout ? const Key('app_voice_split_panel') : null,
          type: widget.splitLayout
              ? MaterialType.card
              : MaterialType.transparency,
          color: widget.splitLayout
              ? colors.surface.withValues(alpha: .98)
              : null,
          elevation: widget.splitLayout ? 12 : 0,
          shadowColor: colors.shadow.withValues(alpha: .32),
          clipBehavior: widget.splitLayout ? Clip.antiAlias : Clip.none,
          shape: widget.splitLayout
              ? RoundedRectangleBorder(
                  side: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: .8),
                  ),
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(26),
                  ),
                )
              : null,
          child: Stack(
            key: const Key('app_voice_fullscreen'),
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          colors.primaryContainer.withValues(alpha: .82),
                          colors.surface.withValues(alpha: .48),
                          colors.secondaryContainer.withValues(alpha: .85),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    children: [
                      Material(
                        color: colors.surface.withValues(alpha: .88),
                        borderRadius: BorderRadius.circular(24),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              Image.asset(
                                'assets/images/NavBar 愛心.webp',
                                width: 38,
                                height: 46,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '和阿月說說話',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                              IconButton(
                                key: const Key('app_voice_minimize'),
                                tooltip: '簡易模式',
                                onPressed: widget.onMinimize,
                                icon: const Icon(
                                  Icons.close_fullscreen_rounded,
                                ),
                              ),
                              IconButton(
                                tooltip: '結束語音',
                                onPressed: coordinator.stopAndCollapse,
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if ((coordinator.datePlanOptions.isNotEmpty ||
                          coordinator.nextSteps.isNotEmpty ||
                          coordinator.permissionRepair != null ||
                          coordinator.guide != null ||
                          coordinator.tasks.isNotEmpty)) ...[
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 220),
                          child: Material(
                            key: const Key('app_voice_assistance_cards'),
                            color: colors.surface.withValues(alpha: .98),
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              side: BorderSide(
                                color: colors.outlineVariant.withValues(
                                  alpha: .9,
                                ),
                              ),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(6),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (coordinator.datePlanOptions.isNotEmpty)
                                    VoiceDatePlanCards(
                                      options: coordinator.datePlanOptions,
                                      onSelect: coordinator.selectDatePlan,
                                    ),
                                  if (coordinator.nextSteps.any(
                                    (step) => !const {
                                      'quota',
                                      'cooldown',
                                      'delivery',
                                    }.contains(step.action),
                                  ))
                                    Wrap(
                                      spacing: 8,
                                      children: [
                                        for (final step
                                            in coordinator.nextSteps.where(
                                              (step) => !const {
                                                'quota',
                                                'cooldown',
                                                'delivery',
                                              }.contains(step.action),
                                            ))
                                          ActionChip(
                                            key: ValueKey(
                                              'voice_next_${step.action}',
                                            ),
                                            label: Text(step.label),
                                            onPressed: () =>
                                                coordinator.takeNextStep(step),
                                          ),
                                      ],
                                    ),
                                  if (coordinator.permissionRepair != null)
                                    _PermissionRepairCard(
                                      repair: coordinator.permissionRepair!,
                                      onOpen:
                                          coordinator.openPermissionSettings,
                                      onDismiss:
                                          coordinator.dismissPermissionRepair,
                                    ),
                                  if (coordinator.permissionRepair != null &&
                                      (coordinator.guide != null ||
                                          coordinator.tasks.isNotEmpty))
                                    const SizedBox(height: 8),
                                  if (coordinator.guide != null)
                                    _GuideCoachCard(
                                      guide: coordinator.guide!,
                                      onPrevious: coordinator.previousGuideStep,
                                      onNext: coordinator.nextGuideStep,
                                      onDismiss: coordinator.dismissGuide,
                                      onOpenDestination:
                                          coordinator.openGuideDestination,
                                    ),
                                  if (coordinator.guide != null &&
                                      coordinator.tasks.isNotEmpty)
                                    const SizedBox(height: 8),
                                  if (coordinator.tasks.isNotEmpty)
                                    _VoiceTaskTray(
                                      tasks: coordinator.tasks,
                                      expanded: _tasksExpanded,
                                      onToggle: () => setState(
                                        () => _tasksExpanded = !_tasksExpanded,
                                      ),
                                      onCancel: coordinator.cancelTask,
                                      onRetry: coordinator.retryTask,
                                      onConfirm: coordinator.confirmDraft,
                                      onPause: coordinator.pauseDraft,
                                      onDismiss: coordinator.dismissTask,
                                      onUndo: coordinator.undoTask,
                                      onSubmitInput:
                                          coordinator.submitTaskInput,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                      SizedBox(height: 16),
                      Expanded(
                        child: entries.isEmpty
                            ? Center(
                                child: Material(
                                  key: const Key(
                                    'app_voice_fullscreen_status_surface',
                                  ),
                                  color: colors.surface.withValues(alpha: .94),
                                  elevation: 2,
                                  borderRadius: BorderRadius.circular(14),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 10,
                                    ),
                                    child: Text(
                                      coordinator.message,
                                      key: const Key(
                                        'app_voice_fullscreen_status',
                                      ),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: _fullScreenStatusFontSize,
                                        height: 1.5,
                                        fontWeight: FontWeight.w400,
                                        color: colors.onSurfaceVariant,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                key: const Key('app_voice_conversation'),
                                controller: _scroll,
                                itemCount: entries.length,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                itemBuilder: (context, index) {
                                  final entry = entries[index];
                                  return Align(
                                    alignment: entry.isUser
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: .85,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 14,
                                        ),
                                        child: Material(
                                          color:
                                              (entry.isUser
                                                      ? colors.primaryContainer
                                                      : colors.surface)
                                                  .withValues(alpha: 1),
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.all(14),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  entry.isUser ? '你' : '阿月',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color:
                                                            (entry.isUser
                                                                    ? colors
                                                                          .onPrimaryContainer
                                                                    : colors
                                                                          .onSurface)
                                                                .withValues(
                                                                  alpha: 1,
                                                                ),
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                                const SizedBox(height: 5),
                                                Text(
                                                  entry.text,
                                                  key: ValueKey(
                                                    'voice-message-${entry.id}',
                                                  ),
                                                  softWrap: true,
                                                  overflow:
                                                      TextOverflow.visible,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodyMedium
                                                      ?.copyWith(
                                                        height: 1.5,
                                                        decoration:
                                                            TextDecoration.none,
                                                        color:
                                                            (entry.isUser
                                                                    ? colors
                                                                          .onPrimaryContainer
                                                                    : colors
                                                                          .onSurface)
                                                                .withValues(
                                                                  alpha: 1,
                                                                ),
                                                        fontWeight:
                                                            FontWeight.w500,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: colors.surface.withValues(alpha: .92),
                        borderRadius: BorderRadius.circular(24),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                coordinator.microphoneActive
                                    ? Icons.mic_rounded
                                    : Icons.mic_off_rounded,
                                color: colors.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  coordinator.statusOnlyMode
                                      ? '點麥克風可詢問額度與傳送狀態'
                                      : coordinator.waitSeconds >= 3 &&
                                            coordinator.waitLabel.isNotEmpty
                                      ? '${coordinator.waitLabel} · ${coordinator.waitSeconds} 秒'
                                      : coordinator.microphoneActive
                                      ? (coordinator.serverHearing
                                            ? '正在聽你說…'
                                            : '可直接說話，也可以打斷阿月')
                                      : coordinator.phase ==
                                            AppVoicePhase.speaking
                                      ? '阿月正在說話'
                                      : '麥克風暫停，可重新開啟',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontSize: AppFontSize.small,
                                        decoration: TextDecoration.none,
                                      ),
                                ),
                              ),
                              if (!coordinator.microphoneActive)
                                IconButton(
                                  tooltip: '重新開啟麥克風',
                                  onPressed: coordinator.toggle,
                                  icon: const Icon(Icons.refresh_rounded),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
        if (!widget.splitLayout) return panel;
        final panelWidth = (constraints.maxWidth * .4)
            .clamp(_voicePanelMinWidth, _voicePanelMaxWidth)
            .toDouble();
        return Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: panelWidth,
            height: constraints.maxHeight,
            child: panel,
          ),
        );
      },
    );
  }
}

class _PermissionRepairCard extends StatelessWidget {
  const _PermissionRepairCard({
    required this.repair,
    required this.onOpen,
    required this.onDismiss,
  });

  final AppVoicePermissionRepair repair;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      key: const Key('app_voice_permission_repair'),
      color: colors.tertiaryContainer.withValues(alpha: .94),
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Icon(Icons.lock_open_rounded, color: colors.onTertiaryContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    repair.title,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    repair.message,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    key: const Key('app_voice_open_permission_settings'),
                    onPressed: onOpen,
                    icon: const Icon(Icons.settings_rounded, size: 17),
                    label: const Text('開啟語音權限設定'),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '關閉提示',
              onPressed: onDismiss,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuideCoachCard extends StatelessWidget {
  const _GuideCoachCard({
    required this.guide,
    required this.onPrevious,
    required this.onNext,
    required this.onDismiss,
    required this.onOpenDestination,
  });

  final AppVoiceGuide guide;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onDismiss;
  final ValueChanged<String> onOpenDestination;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final step = guide.steps[guide.currentStep];
    final isFirst = guide.currentStep == 0;
    final isLast = guide.currentStep == guide.steps.length - 1;
    return Material(
      key: const Key('app_voice_guide_card'),
      color: colors.secondaryContainer.withValues(alpha: .94),
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.assistant_navigation,
                  color: colors.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    guide.title,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                Text(
                  '${guide.currentStep + 1}/${guide.steps.length}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                IconButton(
                  tooltip: '關閉教學',
                  onPressed: onDismiss,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            Text(
              step.instruction,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (step.destination.isNotEmpty)
                  TextButton.icon(
                    key: const Key('app_voice_guide_open_destination'),
                    onPressed: () => onOpenDestination(step.destination),
                    icon: const Icon(Icons.open_in_new_rounded, size: 17),
                    label: const Text('帶我到這裡'),
                  ),
                const Spacer(),
                IconButton(
                  key: const Key('app_voice_guide_previous'),
                  tooltip: '上一步',
                  onPressed: isFirst ? null : onPrevious,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                IconButton(
                  key: const Key('app_voice_guide_next'),
                  tooltip: isLast ? '已完成' : '下一步',
                  onPressed: isLast ? onDismiss : onNext,
                  icon: Icon(
                    isLast ? Icons.done_rounded : Icons.chevron_right_rounded,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VoiceTaskTray extends StatelessWidget {
  const _VoiceTaskTray({
    required this.tasks,
    required this.expanded,
    required this.onToggle,
    required this.onCancel,
    required this.onRetry,
    required this.onConfirm,
    required this.onPause,
    required this.onDismiss,
    required this.onUndo,
    required this.onSubmitInput,
  });

  final List<AppVoiceTask> tasks;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<AppVoiceTask> onCancel;
  final ValueChanged<AppVoiceTask> onRetry;
  final ValueChanged<AppVoiceTask> onConfirm;
  final ValueChanged<AppVoiceTask> onPause;
  final ValueChanged<AppVoiceTask> onDismiss;
  final ValueChanged<AppVoiceTask> onUndo;
  final void Function(AppVoiceTask, Map<String, dynamic>) onSubmitInput;

  String _status(AppVoiceTask task) => switch (task.status) {
    'queued' => '等待中',
    'running' => '處理中',
    'waiting_device' => '等待 App',
    'waiting_confirmation' => '等待確認',
    'waiting_input' => '需要補充',
    'cancel_requested' => '正在取消',
    'completed' => '已完成',
    'cancelled' => '已取消',
    'expired' => '已過期',
    'failed' => '失敗',
    _ => task.status,
  };

  String _stage(AppVoiceTask task) => switch (task.stage) {
    'draft_collecting' => '等待補充草稿',
    'draft_ready' => '草稿已準備好',
    'draft_paused' || 'session_closed' => '草稿已保留',
    'queued' => '等待排程',
    'waiting_worker' => '等待伺服器',
    'weather_lookup' => '查詢氣象資料',
    'waiting_device' => '等待 App 回傳',
    'waiting_confirmation' => '等待口頭確認',
    'confirmation_expired' => '確認已逾時',
    'needs_input' || 'waiting_input' => '需要補充資料',
    'context_stale' => '畫面已更新',
    'dependency_failed' => '前置任務未完成',
    'completed' => '已完成',
    'failed' => '處理失敗',
    'cancelled' || 'cancel_requested' => '取消中',
    'expired' => '已過期',
    _ => task.stage.replaceAll('_', ' '),
  };

  Widget _taskRow(
    BuildContext context,
    AppVoiceTask task,
    Map<String, List<AppVoiceTask>> batchCounts,
  ) {
    final colors = Theme.of(context).colorScheme;
    final batch = batchCounts[task.batchRef] ?? const <AppVoiceTask>[];
    return Container(
      key: ValueKey('app_voice_task_${task.taskRef}'),
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .75)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        task.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    Text(
                      _status(task),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: task.failed
                            ? colors.error
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                if (task.draft != null) ...[
                  Text(
                    task.draft!.summary,
                    key: ValueKey('voice_draft_summary_${task.taskRef}'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (task.draft!.changedFields.isNotEmpty)
                    Text(
                      '剛修改：${task.draft!.changedFields.map((key) => AppVoiceDraft.labels[key]).join('、')}',
                      key: ValueKey('voice_draft_changed_${task.taskRef}'),
                      style: Theme.of(
                        context,
                      ).textTheme.labelSmall?.copyWith(color: colors.primary),
                    ),
                  const SizedBox(height: 5),
                ],
                Text(
                  [
                    if (_stage(task).isNotEmpty) '階段：${_stage(task)}',
                    if (batch.length > 1)
                      '批次進度 ${batch.where((item) => !item.active).length}/${batch.length}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 5),
                LinearProgressIndicator(
                  value:
                      task.status == 'waiting_input' || task.waitingConfirmation
                      ? 0
                      : task.active
                      ? task.progressPercent == null
                            ? null
                            : task.progressPercent! / 100
                      : 1,
                  minHeight: 4,
                  borderRadius: BorderRadius.circular(4),
                  color: task.failed ? colors.error : colors.primary,
                ),
                if (task.resultSummary.isNotEmpty && !task.active)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      task.resultSummary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                if (task.interaction?.available == true) ...[
                  const SizedBox(height: 6),
                  Text(
                    task.interaction!.prompt,
                    key: ValueKey('app_voice_task_prompt_${task.taskRef}'),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 2,
                    children: [
                      if (task.draft?.editable == true &&
                          task.waitingConfirmation)
                        FilledButton.tonal(
                          key: ValueKey('voice_draft_confirm_${task.taskRef}'),
                          onPressed: () => onConfirm(task),
                          child: const Text('確認最新內容'),
                        ),
                      if (task.draft?.editable == true &&
                          task.stage != 'draft_paused')
                        TextButton(
                          key: ValueKey('voice_draft_pause_${task.taskRef}'),
                          onPressed: () => onPause(task),
                          child: const Text('先保留'),
                        ),
                      if (task.retryable)
                        AppVoiceInteractionAnchor(
                          anchorIds: <String>[
                            'voice.task.retry',
                            'voice.task.${task.taskRef}.retry',
                          ],
                          child: TextButton(
                            key: ValueKey('app_voice_retry_${task.taskRef}'),
                            onPressed: () => onRetry(task),
                            child: Text(task.draft == null ? '重試' : '繼續草稿'),
                          ),
                        ),
                      if (task.interaction!.fields.isNotEmpty)
                        AppVoiceInteractionAnchor(
                          anchorIds: <String>[
                            'voice.task.edit',
                            'voice.task.${task.taskRef}.edit',
                          ],
                          child: TextButton(
                            key: ValueKey('app_voice_edit_${task.taskRef}'),
                            onPressed: () => _editTask(context, task),
                            child: const Text('修改後重試'),
                          ),
                        ),
                      AppVoiceInteractionAnchor(
                        anchorIds: <String>[
                          'voice.task.dismiss',
                          'voice.task.${task.taskRef}.dismiss',
                        ],
                        child: TextButton(
                          key: ValueKey('app_voice_dismiss_${task.taskRef}'),
                          onPressed: () => onDismiss(task),
                          child: const Text('結束'),
                        ),
                      ),
                    ],
                  ),
                ] else if (task.undoable)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AppVoiceInteractionAnchor(
                      anchorIds: <String>[
                        'voice.task.undo',
                        'voice.task.${task.taskRef}.undo',
                      ],
                      child: TextButton.icon(
                        key: ValueKey('app_voice_undo_${task.taskRef}'),
                        onPressed: () => onUndo(task),
                        icon: const Icon(Icons.undo_rounded, size: 17),
                        label: const Text('復原'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (task.cancellable)
            AppVoiceInteractionAnchor(
              anchorIds: <String>[
                'voice.task.cancel',
                'voice.task.${task.taskRef}.cancel',
              ],
              child: IconButton(
                key: ValueKey('app_voice_cancel_${task.taskRef}'),
                tooltip: '取消任務',
                onPressed: () => onCancel(task),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _editTask(BuildContext context, AppVoiceTask task) async {
    final fields = task.interaction?.fields ?? const <AppVoiceTaskField>[];
    if (fields.isEmpty) return;
    final controllers = <String, TextEditingController>{
      for (final field in fields)
        field.key: TextEditingController(
          text: field.value is List
              ? (field.value as List).join('、')
              : field.value?.toString() ?? '',
        ),
    };
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('app_voice_task_edit_dialog'),
        title: Text('修改：${task.title}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    key: ValueKey('app_voice_task_field_${field.key}'),
                    controller: controllers[field.key],
                    keyboardType: field.type == 'integer'
                        ? TextInputType.number
                        : TextInputType.text,
                    decoration: InputDecoration(
                      labelText: '${field.label}${field.required ? ' *' : ''}',
                      helperText: field.options.isEmpty
                          ? null
                          : '可用：${field.options.join('、')}',
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('app_voice_task_edit_submit'),
            onPressed: () {
              final values = <String, dynamic>{};
              for (final field in fields) {
                final text = controllers[field.key]!.text.trim();
                if (task.draft != null) {
                  if (text != (field.value?.toString() ?? '')) {
                    values[field.key] = text;
                  }
                  continue;
                }
                if (field.required && text.isEmpty) return;
                if (text.isEmpty) continue;
                if (field.type == 'boolean') {
                  final normalized = text.toLowerCase();
                  if (const <String>{
                    'true',
                    '1',
                    '是',
                    '開啟',
                  }.contains(normalized)) {
                    values[field.key] = true;
                  } else if (const <String>{
                    'false',
                    '0',
                    '否',
                    '關閉',
                  }.contains(normalized)) {
                    values[field.key] = false;
                  } else {
                    return;
                  }
                } else {
                  values[field.key] = switch (field.type) {
                    'integer' => int.tryParse(text) ?? text,
                    'array' =>
                      text
                          .split(RegExp(r'[,，、]'))
                          .map((item) => item.trim())
                          .where((item) => item.isNotEmpty)
                          .toList(),
                    _ => text,
                  };
                }
              }
              Navigator.of(dialogContext).pop(values);
            },
            child: Text(task.draft == null ? '儲存並重試' : '更新草稿並重新確認'),
          ),
        ],
      ),
    );
    final submitted = await Navigator.of(
      context,
      rootNavigator: true,
    ).push(route);
    // The pop result arrives before the closing animation unmounts TextFields.
    await route.completed;
    for (final controller in controllers.values) {
      controller.dispose();
    }
    if (submitted != null && submitted.isNotEmpty) {
      onSubmitInput(task, submitted);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final attentionTasks = tasks
        .where(
          (task) =>
              task.status == 'waiting_confirmation' ||
              task.status == 'waiting_input',
        )
        .take(5)
        .toList();
    final runningTasks = tasks
        .where(
          (task) =>
              task.active &&
              task.status != 'waiting_confirmation' &&
              task.status != 'waiting_input',
        )
        .take(5 - attentionTasks.length)
        .toList();
    final activeTasks = <AppVoiceTask>[...attentionTasks, ...runningTasks];
    final recentTasks = tasks
        .where((task) => !task.active)
        .take(activeTasks.isEmpty ? 3 : 1)
        .toList();
    final visibleCount = activeTasks.length + recentTasks.length;
    final active = tasks.where((task) => task.active).length;
    final attention = tasks
        .where(
          (task) =>
              task.status == 'waiting_confirmation' ||
              task.status == 'waiting_input',
        )
        .length;
    final running = active - attention;
    final finished = tasks.where((task) => !task.active).length;
    final batchCounts = <String, List<AppVoiceTask>>{};
    for (final task in tasks) {
      (batchCounts[task.batchRef] ??= <AppVoiceTask>[]).add(task);
    }
    return Material(
      key: const Key('app_voice_task_tray'),
      color: colors.surface,
      elevation: 8,
      shadowColor: colors.shadow.withValues(alpha: .28),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.primary.withValues(alpha: .22)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ColoredBox(
            color: colors.primaryContainer.withValues(alpha: .96),
            child: InkWell(
              key: const Key('app_voice_task_header'),
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      active > 0
                          ? Icons.pending_actions_rounded
                          : Icons.task_alt_rounded,
                      size: 19,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        active > 0
                            ? '背景任務 · '
                                  '${attention > 0 ? '$attention 項需要處理' : ''}'
                                  '${attention > 0 && running > 0 ? '，' : ''}'
                                  '${running > 0 ? '$running 項執行中' : ''}'
                            : '背景任務 · $finished 項已結束',
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(expanded ? Icons.expand_less : Icons.expand_more),
                  ],
                ),
              ),
            ),
          ),
          if (expanded) ...[
            Divider(
              key: const Key('app_voice_task_chat_boundary'),
              height: 1,
              thickness: 1,
              color: colors.outlineVariant,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
              child: Row(
                children: [
                  Icon(
                    Icons.layers_outlined,
                    size: 15,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '以下是背景任務，與聊天訊息分開顯示',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (attentionTasks.isNotEmpty)
                      _taskSectionLabel(context, '需要你處理'),
                    for (final task in attentionTasks)
                      _taskRow(context, task, batchCounts),
                    if (runningTasks.isNotEmpty)
                      _taskSectionLabel(context, '執行中'),
                    for (final task in runningTasks)
                      _taskRow(context, task, batchCounts),
                    if (recentTasks.isNotEmpty)
                      _taskSectionLabel(context, '最近完成'),
                    for (final task in recentTasks)
                      _taskRow(context, task, batchCounts),
                    if (tasks.length > visibleCount)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          '另有 ${tasks.length - visibleCount} 項，下次更新會保留最近 20 項',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _taskSectionLabel(BuildContext context, String label) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 7),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: colors.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
