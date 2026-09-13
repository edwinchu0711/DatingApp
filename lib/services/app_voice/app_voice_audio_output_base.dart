import 'dart:typed_data';

abstract interface class AppVoiceAudioOutput {
  bool get supportsPcmStream;

  Future<void> play(Uint8List bytes, {Duration? expectedDuration});
  Future<void> startPcmStream({required int sampleRate});
  Future<void> addPcmChunk(Uint8List bytes);
  Future<void> finishPcmStream();
  Future<void> stop();
  Future<void> dispose();
}

Duration appVoiceRemainingPlaybackGuard(Duration expected, Duration elapsed) {
  final minimumMs = (expected.inMilliseconds - 80).clamp(0, 30000);
  final remainingMs = minimumMs - elapsed.inMilliseconds;
  return Duration(milliseconds: remainingMs.clamp(0, 30000));
}
