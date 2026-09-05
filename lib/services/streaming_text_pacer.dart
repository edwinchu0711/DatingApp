import 'dart:async';
import 'dart:collection';

import 'package:characters/characters.dart';

class StreamingTextPacer {
  final void Function(String visibleText) onText;
  final Duration interval;
  final Queue<String> _pending = Queue<String>();
  final StringBuffer _visible = StringBuffer();

  Timer? _timer;
  Completer<void>? _drainCompleter;
  bool _disposed = false;

  StreamingTextPacer({
    required this.onText,
    this.interval = const Duration(milliseconds: 25),
  });

  String get visibleText => _visible.toString();
  bool get hasVisibleText => _visible.isNotEmpty;

  void add(String fragment) {
    if (_disposed || fragment.isEmpty) return;
    _pending.addAll(fragment.characters);
    if (_timer == null) {
      // The first grapheme is rendered in the same event turn as the first
      // network token; only the remainder is paced.
      _emitNext();
      _ensureTimer();
    }
  }

  Future<void> drain() {
    if (_disposed || _pending.isEmpty) return Future<void>.value();
    _drainCompleter ??= Completer<void>();
    _ensureTimer();
    return _drainCompleter!.future;
  }

  void reset() {
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    _visible.clear();
    if (_drainCompleter case final completer? when !completer.isCompleted) {
      completer.complete();
    }
    _drainCompleter = null;
  }

  void dispose() {
    reset();
    _disposed = true;
  }

  void _ensureTimer() {
    if (_disposed || _pending.isEmpty || _timer != null) return;
    _timer = Timer.periodic(interval, (_) => _emitNext());
  }

  void _emitNext() {
    if (_disposed || _pending.isEmpty) {
      _completeDrainIfNeeded();
      return;
    }
    _visible.write(_pending.removeFirst());
    onText(_visible.toString());
    if (_pending.isEmpty) _completeDrainIfNeeded();
  }

  void _completeDrainIfNeeded() {
    _timer?.cancel();
    _timer = null;
    final completer = _drainCompleter;
    if (completer != null && !completer.isCompleted) completer.complete();
    _drainCompleter = null;
  }
}
