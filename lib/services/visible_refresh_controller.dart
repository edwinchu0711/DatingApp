import 'dart:async';

/// Runs a lightweight refresh immediately when visible and then periodically.
///
/// Overlapping refreshes are coalesced. Hidden pages own no timer, which keeps
/// the IndexedStack-based matching page from polling while another tab is open.
class VisibleRefreshController {
  final Duration interval;
  final Future<void> Function() onRefresh;

  Timer? _timer;
  bool _visible = false;
  bool _running = false;
  bool _disposed = false;

  VisibleRefreshController({required this.interval, required this.onRefresh});

  bool get isVisible => _visible;
  bool get isRunning => _running;

  void setVisible(bool visible) {
    if (_disposed || _visible == visible) return;
    _visible = visible;
    _timer?.cancel();
    _timer = null;
    if (!visible) return;
    unawaited(refreshNow());
    _timer = Timer.periodic(interval, (_) => unawaited(refreshNow()));
  }

  void handleAppResumed() {
    if (_visible) unawaited(refreshNow());
  }

  Future<void> refreshNow() async {
    if (_disposed || !_visible || _running) return;
    _running = true;
    try {
      await onRefresh();
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _disposed = true;
    _visible = false;
    _timer?.cancel();
    _timer = null;
  }
}
