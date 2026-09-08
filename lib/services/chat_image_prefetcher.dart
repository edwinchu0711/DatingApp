import 'dart:async';
import 'dart:collection';

/// Bounds speculative image work to the current page's latest visible intent.
/// Existing cache downloads can finish; hidden/disposed pages start no new work.
class ChatImagePrefetcher {
  final Future<void> Function(String fileId) prefetch;
  final int maxConcurrent;
  final Queue<String> _queued = Queue<String>();
  final Set<String> _active = {};
  final LinkedHashSet<String> _completed = LinkedHashSet<String>();
  bool _visible = false;
  bool _disposed = false;

  ChatImagePrefetcher({required this.prefetch, this.maxConcurrent = 3}) {
    if (maxConcurrent < 1) {
      throw ArgumentError.value(
        maxConcurrent,
        'maxConcurrent',
        'must be positive',
      );
    }
  }

  void schedule(Iterable<String> fileIds) {
    if (_disposed) return;
    _queued.clear();
    final seen = <String>{};
    for (final fileId in fileIds) {
      if (fileId.isEmpty || !seen.add(fileId)) continue;
      if (_active.contains(fileId) || _completed.contains(fileId)) continue;
      _queued.add(fileId);
    }
    _pump();
  }

  void setVisible(bool visible) {
    if (_disposed) return;
    _visible = visible;
    _pump();
  }

  void dispose() {
    _disposed = true;
    _visible = false;
    _queued.clear();
    _completed.clear();
  }

  void _pump() {
    while (!_disposed &&
        _visible &&
        _active.length < maxConcurrent &&
        _queued.isNotEmpty) {
      final fileId = _queued.removeFirst();
      _active.add(fileId);
      unawaited(_run(fileId));
    }
  }

  Future<void> _run(String fileId) async {
    try {
      await prefetch(fileId);
      if (!_disposed) {
        _completed.add(fileId);
        // This is only a recent scheduling hint, not a second image cache.
        while (_completed.length > 64) {
          _completed.remove(_completed.first);
        }
      }
    } catch (_) {
      // A visible image can still retry through the authoritative image cache.
    } finally {
      _active.remove(fileId);
      _pump();
    }
  }
}
