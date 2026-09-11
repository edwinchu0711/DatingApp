import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../services/app_voice/app_voice_coordinator.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_preferences.dart';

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
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _preferences.removeListener(_preferencesChanged);
    if (_ownsCoordinator) _coordinator.dispose();
    super.dispose();
  }

  bool get _visible {
    if (!_preferences.mascotVisible) return false;
    if (widget.debugForceVisible) return true;
    return (kIsWeb || defaultTargetPlatform == TargetPlatform.android) &&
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
      requested.dx.clamp(minX, maxX),
      requested.dy.clamp(minY, maxY),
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
    return AnimatedBuilder(
      animation: Listenable.merge([_coordinator, _preferences]),
      builder: (context, _) {
        if (!_visible) return widget.child;
        final padding = MediaQuery.paddingOf(context);
        return LayoutBuilder(
          builder: (context, constraints) {
            final position = _positionFor(constraints, padding);
            final bubbleWidth = (constraints.maxWidth - 24).clamp(0.0, 286.0);
            final maxBubbleX = (constraints.maxWidth - bubbleWidth - 12).clamp(
              12.0,
              double.infinity,
            );
            final bubbleX = (position.dx + 64 - bubbleWidth).clamp(
              12.0,
              maxBubbleX,
            );
            final showBelow = position.dy < constraints.maxHeight * 0.55;
            return Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                widget.child,
                if (_coordinator.expanded)
                  Positioned(
                    key: const Key('app_voice_bubble'),
                    left: bubbleX,
                    top: showBelow ? position.dy + 72 : null,
                    bottom: showBelow
                        ? null
                        : constraints.maxHeight - position.dy + 8,
                    width: bubbleWidth,
                    child: _AssistantBubble(coordinator: _coordinator),
                  ),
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
                      onTap: _coordinator.toggle,
                      onPanStart: (_) =>
                          setState(() => _dragPosition = position),
                      onPanUpdate: (details) => setState(
                        () => _dragPosition =
                            _positionFor(constraints, padding) + details.delta,
                      ),
                      onPanEnd: (_) => _savePosition(
                        _positionFor(constraints, padding),
                        constraints,
                        padding,
                      ),
                      onPanCancel: () => setState(() => _dragPosition = null),
                      child: AnimatedScale(
                        scale: _coordinator.serverHearing ? 1.1 : 1,
                        duration: const Duration(milliseconds: 180),
                        child: Image.asset(
                          'assets/images/NavBar 愛心.webp',
                          fit: BoxFit.contain,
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
    );
  }
}

class _AssistantBubble extends StatelessWidget {
  final AppVoiceCoordinator coordinator;

  const _AssistantBubble({required this.coordinator});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      elevation: 12,
      color: colors.surface.withValues(alpha: 0.96),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.primary.withValues(alpha: 0.24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  _iconFor(coordinator.phase),
                  color: colors.primary,
                  size: 18,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    coordinator.message,
                    key: const Key('app_voice_message'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                IconButton(
                  tooltip: '關閉語音助理',
                  onPressed: coordinator.stopAndCollapse,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            if (coordinator.transcript.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '「${coordinator.transcript}」',
                key: const Key('app_voice_transcript'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 7),
            Container(
              key: const Key('app_voice_microphone_status'),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: coordinator.microphoneActive
                    ? colors.primaryContainer.withValues(alpha: 0.72)
                    : colors.errorContainer.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    coordinator.microphoneActive
                        ? Icons.mic_rounded
                        : Icons.mic_off_rounded,
                    size: 15,
                    color: coordinator.microphoneActive
                        ? colors.onPrimaryContainer
                        : colors.onErrorContainer,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      coordinator.serverHearing
                          ? '已聽到你'
                          : coordinator.microphoneActive &&
                                coordinator.phase == AppVoicePhase.speaking
                          ? '麥克風開啟，可直接打斷'
                          : coordinator.microphoneActive
                          ? '麥克風正在收音'
                          : '麥克風沒有收音',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: coordinator.microphoneActive
                            ? colors.onPrimaryContainer
                            : colors.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              coordinator.duplexMode
                  ? '不用按停止；直接開口可打斷，說「關閉語音模式」即可結束'
                  : '說完停一下會自動送出；說「關閉語音模式」即可結束',
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton.filledTonal(
                  key: const Key('app_voice_listen_button'),
                  tooltip: coordinator.microphoneActive
                      ? '麥克風持續收音中'
                      : '重新開啟麥克風',
                  onPressed:
                      coordinator.duplexMode && coordinator.microphoneActive
                      ? null
                      : coordinator.toggle,
                  icon: Icon(
                    coordinator.microphoneActive
                        ? Icons.mic_rounded
                        : Icons.mic_off_rounded,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(AppVoicePhase phase) => switch (phase) {
    AppVoicePhase.listening => Icons.graphic_eq_rounded,
    AppVoicePhase.connecting || AppVoicePhase.processing => Icons.more_horiz,
    AppVoicePhase.speaking => Icons.volume_up_rounded,
    AppVoicePhase.failed => Icons.error_outline_rounded,
    AppVoicePhase.idle => Icons.favorite_rounded,
  };
}
