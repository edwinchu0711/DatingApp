import 'app_voice_audio_output_base.dart';
import 'app_voice_audio_output_stub.dart'
    if (dart.library.io) 'app_voice_audio_output_native.dart'
    if (dart.library.js_interop) 'app_voice_audio_output_web.dart'
    as platform;

export 'app_voice_audio_output_base.dart';

AppVoiceAudioOutput createAppVoiceAudioOutput() =>
    platform.createAppVoiceAudioOutput();
