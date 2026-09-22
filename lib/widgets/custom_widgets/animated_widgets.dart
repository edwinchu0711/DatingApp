import 'package:dating_app/theme/app_typography.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/matchmaking_api_service.dart';
import 'avatar_widgets.dart';
import 'dreamy_colors.dart';
import 'glass_widgets.dart';

class DreamyEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const DreamyEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GlassCard(
        radius: 28,
        padding: const EdgeInsets.all(26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlowAvatar(
              size: 64,
              fallbackIcon: icon,
              glowColor: DreamyColors.accent,
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 20),
              GlowButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

class TypingIndicator extends StatefulWidget {
  final String? label;
  final bool showImage;

  const TypingIndicator({super.key, this.label, this.showImage = false});

  @override
  State<TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<TypingIndicator>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _controller.stop();
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.showImage) {
      return AppLoadingIndicator(customText: widget.label, showImage: true);
    }

    final brandColor = DreamyColors.brand(context);
    final textSubColor = DreamyColors.textSubColor(context);
    final displayText = widget.label;

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (displayText != null && displayText.isNotEmpty) ...[
          Text(
            displayText,
            style: TextStyle(
              color: textSubColor.withValues(
                alpha: DreamyColors.isLight(context) ? 0.7 : 0.85,
              ),
              fontSize: AppFontSize.medium,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(width: 8),
        ],
        AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (index) {
                final delay = index * 0.2;
                final double value =
                    (math.sin(
                          (_controller.value * 2 * math.pi) -
                              (delay * 2 * math.pi),
                        ) +
                        1) /
                    2;
                final opacity = 0.3 + (value * 0.7);
                final scale = 0.8 + (value * 0.4);

                return Transform.scale(
                  scale: scale,
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: brandColor.withValues(alpha: opacity),
                    ),
                  ),
                );
              }),
            );
          },
        ),
      ],
    );
  }
}

const List<String> loadingLabels = [
  '我們都不是最好的人，卻是彼此之間剛剛好的人',
  '和一個人相遇，就是一種運氣',
  '一生戎馬走了半生，只為遇見一個難能可貴的你',
];

class SpeedAnimatedImage extends StatefulWidget {
  final String assetPath;
  final double speed;
  final double? width;
  final double? height;
  final BoxFit fit;

  const SpeedAnimatedImage({
    super.key,
    required this.assetPath,
    this.speed = 1.3,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
  });

  @override
  State<SpeedAnimatedImage> createState() => _SpeedAnimatedImageState();
}

class _SpeedAnimatedFrame {
  final ui.Image imageFrame;
  final Duration duration;
  _SpeedAnimatedFrame(this.imageFrame, this.duration);
}

class _SpeedAnimatedImageState extends State<SpeedAnimatedImage> {
  List<_SpeedAnimatedFrame>? _frames;
  int _currentFrameIndex = 0;
  Timer? _timer;
  bool _disposed = false;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _loadFrames();
  }

  @override
  void didUpdateWidget(SpeedAnimatedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assetPath != widget.assetPath ||
        oldWidget.speed != widget.speed) {
      _timer?.cancel();
      _loadFrames();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _timer?.cancel();
    } else {
      _scheduleNextFrame();
    }
  }

  Future<void> _loadFrames() async {
    try {
      final data = await rootBundle.load(widget.assetPath);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frameCount = codec.frameCount;
      final loadedFrames = <_SpeedAnimatedFrame>[];

      for (int i = 0; i < frameCount; i++) {
        final frameInfo = await codec.getNextFrame();
        final rawDuration = frameInfo.duration;
        final speedMultiplier = widget.speed <= 0 ? 1.0 : widget.speed;
        final adjustedMicroseconds =
            (rawDuration.inMicroseconds / speedMultiplier).round();
        final adjustedDuration = Duration(
          microseconds: adjustedMicroseconds > 1000
              ? adjustedMicroseconds
              : 10000,
        );
        loadedFrames.add(
          _SpeedAnimatedFrame(frameInfo.image, adjustedDuration),
        );
      }

      if (_disposed) {
        for (var f in loadedFrames) {
          f.imageFrame.dispose();
        }
        return;
      }

      if (mounted) {
        setState(() {
          _frames = loadedFrames;
          _currentFrameIndex = 0;
        });
        _scheduleNextFrame();
      }
    } catch (_) {
      // Fallback to static/default if decoding fails
    }
  }

  void _scheduleNextFrame() {
    if (_frames == null ||
        _frames!.isEmpty ||
        _disposed ||
        !mounted ||
        _reduceMotion == true) {
      return;
    }
    _timer?.cancel();
    final currentFrame = _frames![_currentFrameIndex];

    _timer = Timer(currentFrame.duration, () {
      if (_disposed || !mounted || _frames == null || _frames!.isEmpty) return;
      setState(() {
        _currentFrameIndex = (_currentFrameIndex + 1) % _frames!.length;
      });
      _scheduleNextFrame();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (_frames != null) {
      for (var f in _frames!) {
        f.imageFrame.dispose();
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_frames == null || _frames!.isEmpty) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: Image.asset(
          widget.assetPath,
          fit: widget.fit,
          width: widget.width,
          height: widget.height,
        ),
      );
    }

    final currentFrame = _frames![_currentFrameIndex];
    return RawImage(
      image: currentFrame.imageFrame,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
    );
  }
}

class AppLoadingIndicator extends StatefulWidget {
  final double size;
  final bool showQuotes;
  final String? customText;
  final double speed;
  final bool showImage;

  const AppLoadingIndicator({
    super.key,
    this.size = 120.0,
    this.showQuotes = true,
    this.customText,
    this.speed = 1.3,
    this.showImage = true,
  });

  @override
  State<AppLoadingIndicator> createState() => _AppLoadingIndicatorState();
}

class _AppLoadingIndicatorState extends State<AppLoadingIndicator> {
  Timer? _labelTimer;
  int _labelIndex = 0;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    _syncLabelTimer();
  }

  @override
  void didUpdateWidget(covariant AppLoadingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showQuotes != widget.showQuotes ||
        oldWidget.customText != widget.customText) {
      _syncLabelTimer();
    }
  }

  void _syncLabelTimer() {
    _labelTimer?.cancel();
    _labelTimer = null;
    if (_reduceMotion == true ||
        !widget.showQuotes ||
        widget.customText != null) {
      return;
    }
    _labelTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      setState(() => _labelIndex = (_labelIndex + 1) % loadingLabels.length);
    });
  }

  @override
  void dispose() {
    _labelTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayText =
        widget.customText ??
        (widget.showQuotes ? loadingLabels[_labelIndex] : null);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.showImage)
          SpeedAnimatedImage(
            assetPath: 'assets/animation/Loading.webp',
            speed: widget.speed,
            width: widget.size,
            height: widget.size,
            fit: BoxFit.contain,
          ),
        if (displayText != null) ...[
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: _reduceMotion == true
                ? Duration.zero
                : const Duration(milliseconds: 420),
            child: Text(
              displayText,
              key: ValueKey(displayText),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: DreamyColors.textPrimaryColor(context).withValues(
                  alpha: DreamyColors.isLight(context) ? 0.45 : 0.55,
                ),
                fontSize: AppFontSize.small,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class FlowerBloomLoading extends StatefulWidget {
  const FlowerBloomLoading({super.key});

  @override
  State<FlowerBloomLoading> createState() => _FlowerBloomLoadingState();
}

class _FlowerBloomLoadingState extends State<FlowerBloomLoading>
    with TickerProviderStateMixin {
  late final AnimationController _bloomController;
  late final AnimationController _idleController;
  Timer? _labelTimer;
  int _labelIndex = 0;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _bloomController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    _idleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 9666),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    _labelTimer?.cancel();
    _labelTimer = null;
    if (reduceMotion) {
      _bloomController.stop();
      _idleController.stop();
      _bloomController.value = 1;
      _idleController.value = 0;
      return;
    }
    _bloomController.forward(from: 0);
    _idleController.repeat();
    _labelTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      setState(() => _labelIndex = (_labelIndex + 1) % loadingLabels.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 148,
          height: 168,
          child: AnimatedBuilder(
            animation: Listenable.merge([_bloomController, _idleController]),
            builder: (context, child) {
              return CustomPaint(
                painter: FlowerBloomPainter(
                  bloom: _bloomController.value,
                  idle: _bloomController.isCompleted
                      ? _idleController.value * math.pi * 2
                      : 0,
                  isLight: DreamyColors.isLight(context),
                  isNightBlue: DreamyColors.isNightBlue(context),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),
        AnimatedSwitcher(
          duration: _reduceMotion == true
              ? Duration.zero
              : const Duration(milliseconds: 420),
          child: Text(
            loadingLabels[_labelIndex],
            key: ValueKey(_labelIndex),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: DreamyColors.textPrimaryColor(
                context,
              ).withValues(alpha: DreamyColors.isLight(context) ? 0.38 : 0.42),
              fontSize: AppFontSize.small,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w300,
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _labelTimer?.cancel();
    _bloomController.dispose();
    _idleController.dispose();
    super.dispose();
  }
}

class FlowerBloomPainter extends CustomPainter {
  final double bloom;
  final double idle;
  final bool isLight;
  final bool isNightBlue;

  FlowerBloomPainter({
    required this.bloom,
    required this.idle,
    required this.isLight,
    required this.isNightBlue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.58);
    final stemBase = Offset(size.width / 2, size.height - 8);
    final stemTop = center + const Offset(0, 10);
    final breathe = 1 + math.sin(idle) * 0.012;

    final stemProgress = (bloom / 0.25).clamp(0.0, 1.0);
    final stemPath = Path()
      ..moveTo(stemBase.dx, stemBase.dy)
      ..cubicTo(
        stemBase.dx - 16,
        stemBase.dy - 42,
        stemTop.dx + 18,
        stemTop.dy + 38,
        stemTop.dx,
        stemTop.dy,
      );
    final stemMetric = stemPath.computeMetrics().first;
    final stemPaint = Paint()
      ..color =
          (isLight
                  ? DreamyColors.kLightTextPrimary
                  : isNightBlue
                  ? DreamyColors.kNightBlueTextPrimary
                  : DreamyColors.kBrand)
              .withValues(alpha: isLight ? 0.25 : 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      stemMetric.extractPath(0, stemMetric.length * stemProgress),
      stemPaint,
    );

    _drawLeaf(canvas, center + const Offset(-6, 38), -1, _phase(0.18, 0.32));
    _drawLeaf(canvas, center + const Offset(8, 28), 1, _phase(0.27, 0.41));

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(breathe);
    for (var i = 0; i < 6; i++) {
      final open = Curves.easeInOutCubic.transform(
        ((bloom - 0.18 - i * 0.028) / (0.87 - 0.18)).clamp(0.0, 1.0),
      );
      _drawPetal(canvas, i * (math.pi * 2 / 6), open);
    }

    final centerProgress = Curves.easeOutCubic.transform(_phase(0.80, 0.96));
    final ringPaint = Paint()
      ..color = (isLight ? DreamyColors.kLightTextPrimary : Colors.white)
          .withValues(alpha: (isLight ? 0.7 : 0.88) * centerProgress)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawCircle(Offset.zero, 9, ringPaint);
    final dotPaint = Paint()
      ..color =
          (isLight
                  ? DreamyColors.kLightBrand
                  : isNightBlue
                  ? DreamyColors.kNightBluePrimary
                  : DreamyColors.kBrand)
              .withValues(alpha: centerProgress);
    canvas.drawCircle(Offset.zero, 4.5, dotPaint);
    canvas.restore();
  }

  double _phase(double start, double end) {
    return ((bloom - start) / (end - start)).clamp(0.0, 1.0);
  }

  void _drawLeaf(Canvas canvas, Offset origin, int direction, double progress) {
    if (progress <= 0) return;
    final scale = Curves.easeOutCubic.transform(progress);
    final paint = Paint()
      ..color =
          (isLight
                  ? DreamyColors.kLightTextPrimary
                  : isNightBlue
                  ? DreamyColors.kNightBlueTextPrimary
                  : DreamyColors.kBrand)
              .withValues(alpha: isLight ? 0.15 : 0.38)
      ..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(scale * direction, scale);
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(12, -10, 28, -10, 36, 2)
      ..cubicTo(24, 10, 10, 10, 0, 0)
      ..close();
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  void _drawPetal(Canvas canvas, double angle, double openProgress) {
    if (openProgress <= 0) return;
    final w = 20 * (0.05 + 0.95 * openProgress);
    final l = 46 * (0.52 + 0.48 * openProgress);
    final paint = Paint()
      ..color =
          (isLight
                  ? DreamyColors.kLightBrand
                  : isNightBlue
                  ? DreamyColors.kNightBluePrimary
                  : DreamyColors.kBrand)
              .withValues(
                alpha: isLight
                    ? 0.55 + 0.45 * openProgress
                    : 0.28 + 0.72 * openProgress,
              )
      ..style = PaintingStyle.fill;

    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(-w * .55, -l * .18, -w, -l * .46, -w * .55, -l * .73)
      ..cubicTo(-w * .22, -l * .91, -w * .08, -l * .97, 0, -l)
      ..cubicTo(w * .08, -l * .97, w * .22, -l * .91, w * .55, -l * .73)
      ..cubicTo(w, -l * .46, w * .55, -l * .18, 0, 0)
      ..close();
    canvas.save();
    canvas.rotate(angle);
    if (isLight) {
      canvas.drawShadow(path, Colors.black.withValues(alpha: 0.10), 3, false);
    }
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant FlowerBloomPainter oldDelegate) {
    return oldDelegate.bloom != bloom ||
        oldDelegate.idle != idle ||
        oldDelegate.isLight != isLight ||
        oldDelegate.isNightBlue != isNightBlue;
  }
}

class SparkleEffect extends StatefulWidget {
  final bool active;
  final Widget child;

  const SparkleEffect({super.key, required this.active, required this.child});

  @override
  State<SparkleEffect> createState() => _SparkleEffectState();
}

class _SparkleEffectState extends State<SparkleEffect>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.active) _controller.forward();
  }

  @override
  void didUpdateWidget(covariant SparkleEffect oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _controller.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        widget.child,
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final v = Curves.easeOutCubic.transform(_controller.value);
              return Opacity(
                opacity: (1 - v).clamp(0, 1).toDouble(),
                child: Transform.scale(
                  scale: 0.7 + v * 1.4,
                  child: Icon(
                    Icons.auto_awesome,
                    color: DreamyColors.textPrimaryColor(context),
                    size: 42,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

class MatchRevealCard extends StatelessWidget {
  final MatchCandidate candidate;
  final int index;
  final String? decision;
  final bool isPending;
  final String acceptLabel;
  final VoidCallback onDecline;
  final VoidCallback onAccept;

  const MatchRevealCard({
    super.key,
    required this.candidate,
    required this.index,
    this.decision,
    required this.isPending,
    this.acceptLabel = '發送邀請',
    required this.onDecline,
    required this.onAccept,
  });

  @override
  Widget build(BuildContext context) {
    final tags = candidate.distinctiveTags.isNotEmpty
        ? candidate.distinctiveTags.take(3).toList()
        : [
            candidate.contrastLabel.isNotEmpty
                ? candidate.contrastLabel
                : '深夜共鳴型',
          ];
    final displayName = candidate.displayName.trim();
    final name = displayName.isNotEmpty ? displayName : candidate.userId;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 22, end: 0),
      duration: Duration(milliseconds: 360 + index * 80),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: (1 - value / 22).clamp(0, 1).toDouble(),
          child: Transform.translate(offset: Offset(0, value), child: child),
        );
      },
      child: GlassCard(
        radius: 22,
        padding: const EdgeInsets.all(18),
        border: Border.all(
          color: DreamyColors.textPrimaryColor(
            context,
          ).withValues(alpha: DreamyColors.isLight(context) ? 0.12 : 0.55),
          width: 1,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const VibeTag('阿月推薦', icon: Icons.auto_awesome, filled: true),
                const Spacer(),
                Icon(
                  Icons.auto_awesome,
                  color: DreamyColors.textPrimaryColor(
                    context,
                  ).withValues(alpha: 0.55),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(name, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: tags.map((tag) => VibeTag(tag)).toList(),
            ),
            const SizedBox(height: 18),
            Text(
              '你們的頻率很接近',
              style: TextStyle(
                color: DreamyColors.textPrimaryColor(
                  context,
                ).withValues(alpha: DreamyColors.isLight(context) ? 0.45 : 1),
                fontSize: AppFontSize.small,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              candidate.recommendationReason.isEmpty
                  ? '阿月覺得你們可能會聊到忘記時間，從生活節奏到情緒回應都有很自然的接點。'
                  : candidate.recommendationReason,
              style: TextStyle(
                color: DreamyColors.textPrimaryColor(
                  context,
                ).withValues(alpha: 0.7),
                fontSize: AppFontSize.medium,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            if (decision != null)
              SparkleEffect(
                active: decision!.contains('送出') || decision!.contains('接受'),
                child: VibeTag(
                  decision!,
                  icon: Icons.check_circle,
                  filled: true,
                ),
              )
            else if (isPending)
              const Center(child: TypingIndicator(label: '正在把心意送出去'))
            else
              Row(
                children: [
                  Expanded(
                    child: GlowButton(
                      onPressed: onDecline,
                      outlined: true,
                      child: const Text('婉拒'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GlowButton(
                      onPressed: onAccept,
                      child: Text(acceptLabel),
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

String dreamyFallbackName(String id, int index) {
  final fallbacks = ['神秘慢熟型', '深夜共鳴型', '行動派陽光型', '溫柔觀察型', '微醺直覺型'];
  if (id.trim().isEmpty) return fallbacks[index % fallbacks.length];
  if (id.length > 12 || RegExp(r'^[a-zA-Z0-9_\-]{10,}$').hasMatch(id)) {
    return fallbacks[index % fallbacks.length];
  }
  return id;
}
