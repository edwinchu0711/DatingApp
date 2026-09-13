import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../services/onboarding_access_controller.dart';
import '../services/app_voice/app_voice_coordinator.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_preferences.dart';
import '../services/app_voice/app_voice_platform.dart';
import '../theme/app_typography.dart';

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
          _preferences,
          AppSession.instance,
          OnboardingAccessController.instance,
        ]),
        builder: (context, _) {
          if (!_visible) return widget.child;
          final media = MediaQuery.of(context);
          final isFullScreen = _coordinator.expanded && _fullScreen;
          // Keep the tappable mascot above the keyboard and clear of the
          // full-screen header/footer; use the same bounds when saving a drag.
          final padding = EdgeInsets.only(
            top: media.padding.top + (isFullScreen ? 64 : 0),
            bottom:
                (media.viewInsets.bottom > media.padding.bottom
                    ? media.viewInsets.bottom
                    : media.padding.bottom) +
                (isFullScreen ? 76 : 0),
          );
          return LayoutBuilder(
            builder: (context, constraints) {
              final position = _positionFor(constraints, padding);
              final bubbleWidth = (constraints.maxWidth - 24).clamp(0.0, 286.0);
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
                  widget.child,
                  if (_coordinator.expanded && _fullScreen)
                    Positioned.fill(
                      child: _VoiceConversationSheet(
                        coordinator: _coordinator,
                        onMinimize: () => setState(() => _fullScreen = false),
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
                          maxHeight: (constraints.maxHeight * .42).clamp(
                            100,
                            360,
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
    return Material(
      elevation: 5,
      color: colors.surface.withValues(alpha: .94),
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 10),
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
                  tooltip: '全螢幕模式',
                  onPressed: onExpand,
                  icon: const Icon(Icons.open_in_full_rounded, size: 18),
                ),
                IconButton(
                  tooltip: '結束語音',
                  onPressed: coordinator.stopAndCollapse,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    coordinator.assistantReply.isNotEmpty
                        ? coordinator.assistantReply
                        : coordinator.message,
                    key: const Key('app_voice_message'),
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(height: 1.5),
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
  });
  final AppVoiceCoordinator coordinator;
  final VoidCallback onMinimize;
  @override
  State<_VoiceConversationSheet> createState() =>
      _VoiceConversationSheetState();
}

class _VoiceConversationSheetState extends State<_VoiceConversationSheet> {
  static const double _fullScreenStatusFontSize = 13;

  final ScrollController _scroll = ScrollController();
  String _lastContent = '';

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
    return Material(
      type: MaterialType.transparency,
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
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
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
                            icon: const Icon(Icons.close_fullscreen_rounded),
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
                  const SizedBox(height: 16),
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
                                  key: const Key('app_voice_fullscreen_status'),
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
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            itemBuilder: (context, index) {
                              final entry = entries[index];
                              return Align(
                                alignment: entry.isUser
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: .85,
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 14),
                                    child: Material(
                                      color:
                                          (entry.isUser
                                                  ? colors.primaryContainer
                                                  : colors.surface)
                                              .withValues(alpha: 1),
                                      borderRadius: BorderRadius.circular(20),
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
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                            const SizedBox(height: 5),
                                            Text(
                                              entry.text,
                                              key: ValueKey(
                                                'voice-message-${entry.id}',
                                              ),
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
                                                    fontWeight: FontWeight.w500,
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
                              coordinator.microphoneActive
                                  ? (coordinator.serverHearing
                                        ? '正在聽你說…'
                                        : '可直接說話，也可以打斷阿月')
                                  : coordinator.phase == AppVoicePhase.speaking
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
  }
}
