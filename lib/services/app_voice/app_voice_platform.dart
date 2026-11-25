import 'package:flutter/foundation.dart';

/// Global Ayue voice is supported on native Android and iOS; browsers and
/// desktop platforms are excluded.
bool appVoicePlatformSupported({
  bool isWeb = kIsWeb,
  TargetPlatform? platform,
}) {
  if (isWeb) return false;
  final resolved = platform ?? defaultTargetPlatform;
  return resolved == TargetPlatform.android || resolved == TargetPlatform.iOS;
}

/// Foreground wake-word listening ("嘿！阿月！") is Android-only; iOS starts
/// conversations manually via the floating mascot.
bool appVoiceWakeWordSupported({
  bool isWeb = kIsWeb,
  TargetPlatform? platform,
}) => !isWeb && (platform ?? defaultTargetPlatform) == TargetPlatform.android;
