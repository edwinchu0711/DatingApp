import 'package:flutter/scheduler.dart';

/// Presents received model text together on the next frame, without imposing
/// a character rate. Network bursts stay bursts and network gaps stay gaps.
class StreamingTextPacer {
  final void Function(String visibleText) onText;
  final StringBuffer _pending = StringBuffer();
  final StringBuffer _visible = StringBuffer();

  int? _frameCallbackId;
  bool _disposed = false;

  StreamingTextPacer({required this.onText});

  String get visibleText => _visible.toString();
  bool get hasVisibleText => _visible.isNotEmpty;

  void add(String fragment) {
    if (_disposed || fragment.isEmpty) return;
    _pending.write(fragment);
    _frameCallbackId ??= SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frameCallbackId = null;
      _flushReceived();
    });
  }

  Future<void> drain() {
    // A final response never waits for an artificial typing queue. Flush now
    // and cancel the scheduled frame so it cannot overwrite canonical text.
    _cancelFrame();
    _flushReceived();
    return Future<void>.value();
  }

  void reset() {
    _cancelFrame();
    _pending.clear();
    _visible.clear();
  }

  void dispose() {
    reset();
    _disposed = true;
  }

  void _flushReceived() {
    if (_disposed || _pending.isEmpty) return;
    _visible.write(_pending.toString());
    _pending.clear();
    onText(_visible.toString());
  }

  void _cancelFrame() {
    final callbackId = _frameCallbackId;
    _frameCallbackId = null;
    if (callbackId != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(callbackId);
    }
  }
}
