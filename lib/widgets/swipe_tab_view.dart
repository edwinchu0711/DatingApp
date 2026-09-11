import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Horizontal main tabs, preserving each visited page's state and scroll offset.
class SwipeTabView extends StatefulWidget {
  const SwipeTabView({
    super.key,
    required this.index,
    required this.onChanged,
    required this.children,
    this.onTransitionCompleted,
  });
  final int index;
  final ValueChanged<int> onChanged;
  final List<Widget> children;
  final ValueChanged<int>? onTransitionCompleted;

  @override
  State<SwipeTabView> createState() => _SwipeTabViewState();
}

class _SwipeTabViewState extends State<SwipeTabView> {
  late final PageController _controller = PageController(
    initialPage: widget.index,
  );
  int? _programmaticTarget;

  @override
  void didUpdateWidget(covariant SwipeTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index &&
        _controller.hasClients &&
        _controller.page?.round() != widget.index) {
      _programmaticTarget = widget.index;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _controller.hasClients &&
            _controller.page?.round() != widget.index) {
          _controller
              .animateToPage(
                widget.index,
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
              )
              .then((_) {
                if (!mounted || _programmaticTarget != widget.index) return;
                _programmaticTarget = null;
                widget.onTransitionCompleted?.call(widget.index);
              });
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(
      dragDevices: {
        ...ScrollConfiguration.of(context).dragDevices,
        PointerDeviceKind.mouse,
      },
    ),
    child: PageView(
      controller: _controller,
      physics: const ClampingScrollPhysics(),
      onPageChanged: (index) {
        if (_programmaticTarget != null) return;
        if (index != widget.index) widget.onChanged(index);
      },
      children: [
        for (var i = 0; i < widget.children.length; i++)
          _KeptTab(
            key: ValueKey(i),
            active: widget.index == i,
            child: widget.children[i],
          ),
      ],
    ),
  );
}

class _KeptTab extends StatefulWidget {
  const _KeptTab({super.key, required this.child, required this.active});
  final Widget child;
  final bool active;
  @override
  State<_KeptTab> createState() => _KeptTabState();
}

class _KeptTabState extends State<_KeptTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return TickerMode(enabled: widget.active, child: widget.child);
  }
}
