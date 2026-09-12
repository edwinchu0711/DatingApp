import 'package:flutter/foundation.dart';

/// Global Ayue voice is native Android only; all browsers are excluded.
bool appVoicePlatformSupported({
  bool isWeb = kIsWeb,
  TargetPlatform? platform,
}) => !isWeb && (platform ?? defaultTargetPlatform) == TargetPlatform.android;
