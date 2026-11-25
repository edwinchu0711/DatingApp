import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_voice_audio_output_base.dart';
import 'app_voice_preferences.dart';

class NativeAppVoiceAudioOutput implements AppVoiceAudioOutput {
  static const MethodChannel _pcmChannel = MethodChannel('folks/app_voice_pcm');

  AudioPlayer? _player;
  Completer<void>? _playbackStopped;
  Stopwatch? _pcmStopwatch;
  int _pcmBytes = 0;
  int _pcmSampleRate = 24000;

  AudioPlayer get _audioPlayer => _player ??= AudioPlayer();

  @override
  bool get supportsPcmStream =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<void> play(Uint8List bytes, {Duration? expectedDuration}) async {
    await stop();
    final completed = Completer<void>();
    final stopped = Completer<void>();
    _playbackStopped = stopped;
    final player = _audioPlayer;
    final completionSubscription = player.onPlayerComplete.listen((_) {
      if (!completed.isCompleted) completed.complete();
    });
    final stopwatch = Stopwatch()..start();
    try {
      await player.play(BytesSource(bytes));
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
      await completionSubscription.cancel();
      if (identical(_playbackStopped, stopped)) _playbackStopped = null;
    }
  }

  @override
  Future<void> startPcmStream({required int sampleRate}) async {
    if (!supportsPcmStream) {
      throw UnsupportedError('app_voice_pcm_stream_unavailable');
    }
    await stop();
    _pcmSampleRate = sampleRate;
    _pcmBytes = 0;
    _pcmStopwatch = Stopwatch()..start();
    _playbackStopped = Completer<void>();
    await AppVoicePreferences.instance.load();
    await _pcmChannel.invokeMethod<void>('start', <String, Object>{
      'sampleRate': sampleRate,
      'speakerphone': AppVoicePreferences.instance.speakerphoneEnabled,
    });
  }

  @override
  Future<void> addPcmChunk(Uint8List bytes) async {
    if (bytes.isEmpty || _pcmStopwatch == null) return;
    _pcmBytes += bytes.length;
    await _pcmChannel.invokeMethod<void>('write', bytes);
  }

  @override
  Future<void> finishPcmStream() async {
    final stopwatch = _pcmStopwatch;
    final stopped = _playbackStopped;
    if (stopwatch == null || stopped == null) return;
    final expected = Duration(
      microseconds: _pcmBytes * 1000000 ~/ (_pcmSampleRate * 2),
    );
    final remaining = Duration(
      milliseconds:
          (expected.inMilliseconds + 180 - stopwatch.elapsed.inMilliseconds)
              .clamp(0, 30000),
    );
    if (remaining > Duration.zero) {
      await Future.any(<Future<void>>[
        Future<void>.delayed(remaining),
        stopped.future,
      ]);
    }
    if (identical(_playbackStopped, stopped)) {
      await _pcmChannel.invokeMethod<void>('finish');
      _playbackStopped = null;
      _pcmStopwatch = null;
      _pcmBytes = 0;
    }
  }

  @override
  Future<void> stop() async {
    final stopped = _playbackStopped;
    _playbackStopped = null;
    if (stopped != null && !stopped.isCompleted) stopped.complete();
    if (_pcmStopwatch != null && supportsPcmStream) {
      _pcmStopwatch = null;
      _pcmBytes = 0;
      try {
        await _pcmChannel.invokeMethod<void>('stop');
      } catch (_) {}
    }
    await _player?.stop();
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _player?.dispose();
    _player = null;
  }
}

AppVoiceAudioOutput createAppVoiceAudioOutput() => NativeAppVoiceAudioOutput();
