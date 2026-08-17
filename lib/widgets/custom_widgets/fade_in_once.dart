import 'package:flutter/material.dart';

/// Fades in its child only once, on the first build.
///
/// Rebuilds (e.g. token-by-token streaming updates) keep the child fully
/// visible instead of replaying the entrance animation. The widget is
/// intentionally stateless at the tree level; the animation is driven by a
/// [SingleTickerProviderStateMixin] owned by an internal state so the tween
/// is not re-created on every parent rebuild.
class FadeInOnce extends StatefulWidget {
  final Widget child;
  final Duration duration;
  final Curve curve;

  const FadeInOnce({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 240),
    this.curve = Curves.easeOutCubic,
  });

  @override
  State<FadeInOnce> createState() => _FadeInOnceState();
}

class _FadeInOnceState extends State<FadeInOnce>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..forward();
    final curved = CurvedAnimation(parent: _controller, curve: widget.curve);
    _fade = Tween<double>(begin: 0, end: 1).animate(curved);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.03),
      end: Offset.zero,
    ).animate(curved);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}
