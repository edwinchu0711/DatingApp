import 'package:flutter/services.dart';

/// Only Android's verified on-device recognizer and offline TTS are allowed.
class AppVoiceStatusSpeech {
  static const channel = MethodChannel('folks/app_voice_status');
  Future<bool> speak(String text, String locale) async {
    try {
      return await channel.invokeMethod<bool>('speak', {
            'text': text,
            'locale': locale,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> listen(String locale) async {
    try {
      return await channel.invokeMethod<String>('listen', {'locale': locale});
    } catch (_) {
      return null;
    }
  }

  Future<void> stop() async {
    try {
      await channel.invokeMethod<void>('stop');
    } catch (_) {}
  }
}
