import 'dart:typed_data';

import 'app_voice_audio_output_base.dart';

class UnsupportedAppVoiceAudioOutput implements AppVoiceAudioOutput {
  @override
  bool get supportsPcmStream => false;

  @override
  Future<void> addPcmChunk(Uint8List bytes) => Future<void>.error(
    UnsupportedError('app_voice_audio_output_unavailable'),
  );

  @override
  Future<void> dispose() async {}

  @override
  Future<void> finishPcmStream() => Future<void>.error(
    UnsupportedError('app_voice_audio_output_unavailable'),
  );

  @override
  Future<void> play(Uint8List bytes, {Duration? expectedDuration}) =>
      Future<void>.error(
        UnsupportedError('app_voice_audio_output_unavailable'),
      );

  @override
  Future<void> startPcmStream({required int sampleRate}) => Future<void>.error(
    UnsupportedError('app_voice_audio_output_unavailable'),
  );

  @override
  Future<void> stop() async {}
}

AppVoiceAudioOutput createAppVoiceAudioOutput() =>
    UnsupportedAppVoiceAudioOutput();
