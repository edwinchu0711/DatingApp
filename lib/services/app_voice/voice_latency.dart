/// Monotonic duration samples only. No audio, transcript, contact or owner IDs.
class VoiceLatency {
  final Stopwatch _clock = Stopwatch()..start();
  int? _speechEnded;
  bool _audioReported = false;
  bool _resultReported = false;
  final Map<String, int> _actions = {};
  void speechEnded() {
    if (_speechEnded != null) return;
    _speechEnded = _clock.elapsedMilliseconds;
    _audioReported = false;
    _resultReported = false;
  }

  void speechStarted() {
    _speechEnded = null;
    _audioReported = false;
    _resultReported = false;
  }

  int? firstAudio() {
    if (_speechEnded == null || _audioReported) return null;
    _audioReported = true;
    return _clock.elapsedMilliseconds - _speechEnded!;
  }

  int? firstResult() {
    if (_speechEnded == null || _resultReported) return null;
    _resultReported = true;
    return _clock.elapsedMilliseconds - _speechEnded!;
  }

  void actionStarted(String id) {
    if (_actions.length >= 16) _actions.remove(_actions.keys.first);
    _actions[id] = _clock.elapsedMilliseconds;
  }

  int? actionFinished(String id) {
    final start = _actions.remove(id);
    return start == null ? null : _clock.elapsedMilliseconds - start;
  }

  void reset() {
    _speechEnded = null;
    _actions.clear();
  }
}
