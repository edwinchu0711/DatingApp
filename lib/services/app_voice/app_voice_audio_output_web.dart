import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'app_voice_audio_output_base.dart';

class WebAppVoiceAudioOutput implements AppVoiceAudioOutput {
  web.HTMLAudioElement? _audio;
  Completer<void>? _playbackStopped;

  @override
  bool get supportsPcmStream => false;

  @override
  Future<void> play(Uint8List bytes, {Duration? expectedDuration}) async {
    await stop();
    final audio = web.HTMLAudioElement()
      ..preload = 'auto'
      ..src = Uri.dataFromBytes(bytes, mimeType: 'audio/wav').toString();
    _audio = audio;
    final completed = Completer<void>();
    final stopped = Completer<void>();
    _playbackStopped = stopped;
    final endedSubscription = audio.onEnded.listen((_) {
      if (!completed.isCompleted) completed.complete();
    });
    final stopwatch = Stopwatch()..start();
    try {
      audio.load();
      await audio.play().toDart;
      final expectedMs = expectedDuration?.inMilliseconds ?? 8000;
      final timeout = Duration(
        milliseconds: (expectedMs + 2000).clamp(3000, 30000),
      );
      await Future.any([
        completed.future,
        stopped.future,
      ]).timeout(timeout, onTimeout: () {});
      if (!stopped.isCompleted && expectedDuration != null) {
        final remaining = appVoiceRemainingPlaybackGuard(
          expectedDuration,
          stopwatch.elapsed,
        );
        if (remaining > Duration.zero) await Future<void>.delayed(remaining);
      }
    } finally {
      await endedSubscription.cancel();
      if (identical(_playbackStopped, stopped)) _playbackStopped = null;
      if (identical(_audio, audio)) _audio = null;
      audio.pause();
      audio.src = '';
      audio.load();
    }
  }

  @override
  Future<void> startPcmStream({required int sampleRate}) =>
      Future<void>.error(UnsupportedError('app_voice_pcm_stream_unavailable'));

  @override
  Future<void> addPcmChunk(Uint8List bytes) =>
      Future<void>.error(UnsupportedError('app_voice_pcm_stream_unavailable'));

  @override
  Future<void> finishPcmStream() =>
      Future<void>.error(UnsupportedError('app_voice_pcm_stream_unavailable'));

  @override
  Future<void> stop() async {
    final stopped = _playbackStopped;
    _playbackStopped = null;
    if (stopped != null && !stopped.isCompleted) stopped.complete();
    final audio = _audio;
    _audio = null;
    if (audio != null) {
      audio.pause();
      audio.currentTime = 0;
    }
  }

  @override
  Future<void> dispose() => stop();
}

AppVoiceAudioOutput createAppVoiceAudioOutput() => WebAppVoiceAudioOutput();
