import 'dart:async';
import 'dart:math' as math;
import 'package:characters/characters.dart';
import 'package:flutter/scheduler.dart';

/// Smoothly reveals received text; transport chunks need not be single letters.
/// Grapheme boundaries keep emoji and combining characters intact.
class StreamingTextPacer {
  final void Function(String visibleText) onText;
  final StringBuffer _received = StringBuffer();
  String _visible = '';
  int? _frameCallbackId;
  Duration? _lastFrame;
  double _credit = 0;
  double _drainRate = 60;
  Completer<void>? _drained;
  bool _disposed = false;

  StreamingTextPacer({required this.onText});

  String get visibleText => _visible;
  bool get hasVisibleText => _visible.isNotEmpty;

  void add(String fragment) {
    if (_disposed || fragment.isEmpty) return;
    _received.write(fragment);
    _schedule();
  }

  Future<void> drain() {
    if (_disposed || _visible == _received.toString()) {
      return Future<void>.value();
    }
    // Keep the final event smooth too, with at most ~1.2s of animated tail.
    _drained ??= Completer<void>();
    _drainRate = math.max(60, _remaining.characters.length / 1.2);
    _schedule();
    return _drained!.future;
  }

  String get _remaining => _received.toString().substring(_visible.length);

  void _schedule() {
    _frameCallbackId ??= SchedulerBinding.instance.scheduleFrameCallback(_tick);
  }

  void _tick(Duration timestamp) {
    _frameCallbackId = null;
    if (_disposed) return;
    final remaining = _remaining.characters;
    if (remaining.isEmpty) {
      _finish();
      return;
    }
    final elapsed = _lastFrame == null
        ? 1 / 60
        : (timestamp - _lastFrame!).inMicroseconds / 1000000;
    _lastFrame = timestamp;
    final rate = _drained != null
        ? _drainRate
        : math.max(60.0, remaining.length / 1.8);
    _credit += elapsed.clamp(0.0, 0.1) * rate;
    final count = math.min(remaining.length, _credit.floor());
    if (count > 0) {
      _credit -= count;
      _visible += remaining.take(count).toString();
      onText(_visible);
    }
    if (_disposed || _visible == _received.toString()) {
      _finish();
    } else {
      _schedule();
    }
  }

  void _finish() {
    _lastFrame = null;
    _credit = 0;
    final completion = _drained;
    _drained = null;
    if (completion != null && !completion.isCompleted) completion.complete();
  }

  void reset() {
    final callbackId = _frameCallbackId;
    _frameCallbackId = null;
    if (callbackId != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(callbackId);
    }
    _received.clear();
    _visible = '';
    _finish();
  }

  void dispose() {
    _disposed = true;
    reset();
  }
}
