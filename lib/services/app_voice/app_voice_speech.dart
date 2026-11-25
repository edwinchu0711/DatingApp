import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import 'app_voice_audio_output.dart';
import 'app_voice_preferences.dart';

export 'app_voice_audio_output_base.dart' show appVoiceRemainingPlaybackGuard;

/// A small client-side VAD for the PCM16 Gemini fallback stream.
///
/// It does not decide what was said. It only ends a turn after speech has been
/// heard followed by a short period of silence, so users do not have to press
/// a stop button for every request.
class Pcm16SpeechEndDetector {
  final int sampleRate;
  final double speechRmsThreshold;
  final Duration trailingSilence;

  bool _heardSpeech = false;
  bool _ended = false;
  int _silentSamples = 0;

  Pcm16SpeechEndDetector({
    this.sampleRate = 16000,
    this.speechRmsThreshold = 520,
    this.trailingSilence = const Duration(milliseconds: 900),
  });

  bool add(Uint8List bytes) {
    if (_ended || bytes.length < 2) return _ended;
    final sampleCount = bytes.length ~/ 2;
    final data = ByteData.sublistView(bytes, 0, sampleCount * 2);
    var squareSum = 0.0;
    for (var offset = 0; offset < sampleCount * 2; offset += 2) {
      final sample = data.getInt16(offset, Endian.little);
      squareSum += sample * sample;
    }
    final thresholdSquared = speechRmsThreshold * speechRmsThreshold;
    final speechDetected = squareSum / sampleCount >= thresholdSquared;
    if (speechDetected) {
      _heardSpeech = true;
      _silentSamples = 0;
      return false;
    }
    if (!_heardSpeech) return false;
    _silentSamples += sampleCount;
    final requiredSamples = sampleRate * trailingSilence.inMilliseconds ~/ 1000;
    if (_silentSamples >= requiredSamples) _ended = true;
    return _ended;
  }
}

class Pcm16LiveChunker {
  final int chunkBytes;
  Uint8List _pending = Uint8List(0);

  Pcm16LiveChunker({this.chunkBytes = 1280});

  Iterable<Uint8List> add(Uint8List bytes) sync* {
    if (bytes.isEmpty) return;
    final combined = Uint8List(_pending.length + bytes.length)
      ..setRange(0, _pending.length, _pending)
      ..setRange(_pending.length, _pending.length + bytes.length, bytes);
    var offset = 0;
    while (combined.length - offset >= chunkBytes) {
      yield Uint8List.sublistView(combined, offset, offset + chunkBytes);
      offset += chunkBytes;
    }
    _pending = Uint8List.fromList(combined.sublist(offset));
  }

  void clear() => _pending = Uint8List(0);
}

/// Keeps loudspeaker echo from being mistaken for a barge-in while Gemini is
/// speaking. The first few microphone frames calibrate the acoustic echo level;
/// a real interruption must then stay clearly louder for several frames.
///
/// Suppressed frames are replaced with silence instead of being dropped so the
/// persistent Live session still receives a continuous 16 kHz stream.
class Pcm16BargeInEchoGate {
  final int calibrationFrames;
  final int requiredLoudFrames;
  final double minimumInterruptRms;
  final double echoMultiplier;

  bool _playbackActive = false;
  bool _bargeInDetected = false;
  int _observedFrames = 0;
  int _loudFrames = 0;
  double _echoRms = 0;
  final List<double> _playbackReference = <double>[];

  Pcm16BargeInEchoGate({
    this.calibrationFrames = 10,
    this.requiredLoudFrames = 6,
    this.minimumInterruptRms = 2200,
    this.echoMultiplier = 2.2,
  });

  bool get playbackActive => _playbackActive;
  bool get bargeInDetected => _bargeInDetected;

  void beginPlayback() {
    _playbackActive = true;
    _bargeInDetected = false;
    _observedFrames = 0;
    _loudFrames = 0;
    _echoRms = 0;
    _playbackReference.clear();
  }

  void addPlaybackReference(Uint8List bytes, {int sampleRate = 24000}) {
    if (!_playbackActive || bytes.length < 2 || sampleRate <= 0) return;
    final inputCount = bytes.length ~/ 2;
    final input = ByteData.sublistView(bytes, 0, inputCount * 2);
    final outputCount = (inputCount * 16000 / sampleRate).floor();
    for (var index = 0; index < outputCount; index++) {
      final sourceIndex = (index * sampleRate / 16000)
          .floor()
          .clamp(0, inputCount - 1)
          .toInt();
      _playbackReference.add(
        input.getInt16(sourceIndex * 2, Endian.little).toDouble(),
      );
    }
    const maximumReferenceSamples = 16000;
    if (_playbackReference.length > maximumReferenceSamples) {
      _playbackReference.removeRange(
        0,
        _playbackReference.length - maximumReferenceSamples,
      );
    }
  }

  Uint8List filterMicrophone(Uint8List bytes) {
    if (!_playbackActive || _bargeInDetected || bytes.length < 2) return bytes;
    if (_matchesPlaybackReference(bytes)) return Uint8List(bytes.length);
    final rms = _pcm16Rms(bytes);
    _observedFrames++;
    if (_observedFrames <= calibrationFrames) {
      _echoRms = _echoRms == 0 ? rms : (_echoRms * 0.72) + (rms * 0.28);
      return Uint8List(bytes.length);
    }

    final threshold = (_echoRms * echoMultiplier).clamp(
      minimumInterruptRms,
      12000,
    );
    if (rms >= threshold) {
      _loudFrames++;
      if (_loudFrames >= requiredLoudFrames) {
        _bargeInDetected = true;
        return bytes;
      }
      return Uint8List(bytes.length);
    }

    _loudFrames = 0;
    _echoRms = (_echoRms * 0.9) + (rms * 0.1);
    return Uint8List(bytes.length);
  }

  void endPlayback() {
    _playbackActive = false;
    _bargeInDetected = false;
    _observedFrames = 0;
    _loudFrames = 0;
    _echoRms = 0;
    _playbackReference.clear();
  }

  bool _matchesPlaybackReference(Uint8List bytes) {
    final count = bytes.length ~/ 2;
    if (count < 80 || _playbackReference.length < count) return false;
    final input = ByteData.sublistView(bytes, 0, count * 2);
    final microphone = List<double>.generate(
      count,
      (index) => input.getInt16(index * 2, Endian.little).toDouble(),
      growable: false,
    );
    final microphoneMean = microphone.reduce((a, b) => a + b) / count;
    var microphoneEnergy = 0.0;
    for (final sample in microphone) {
      final centered = sample - microphoneMean;
      microphoneEnergy += centered * centered;
    }
    if (microphoneEnergy < count * 300 * 300) return false;

    final earliest = math.max(0, _playbackReference.length - count - 8000);
    final latest = _playbackReference.length - count;
    for (var start = earliest; start <= latest; start += 80) {
      var referenceMean = 0.0;
      for (var index = 0; index < count; index++) {
        referenceMean += _playbackReference[start + index];
      }
      referenceMean /= count;
      var dot = 0.0;
      var referenceEnergy = 0.0;
      for (var index = 0; index < count; index++) {
        final mic = microphone[index] - microphoneMean;
        final reference = _playbackReference[start + index] - referenceMean;
        dot += mic * reference;
        referenceEnergy += reference * reference;
      }
      if (referenceEnergy <= 0) continue;
      final correlationSquared =
          (dot * dot) / (microphoneEnergy * referenceEnergy);
      if (correlationSquared >= 0.55) return true;
    }
    return false;
  }

  double _pcm16Rms(Uint8List bytes) {
    final sampleCount = bytes.length ~/ 2;
    final data = ByteData.sublistView(bytes, 0, sampleCount * 2);
    var squareSum = 0.0;
    for (var offset = 0; offset < sampleCount * 2; offset += 2) {
      final sample = data.getInt16(offset, Endian.little);
      squareSum += sample * sample;
    }
    return sampleCount == 0 ? 0 : math.sqrt(squareSum / sampleCount);
  }
}

Duration? appVoiceWavDuration(Uint8List bytes) {
  if (bytes.length < 20 ||
      bytes[0] != 0x52 ||
      bytes[1] != 0x49 ||
      bytes[2] != 0x46 ||
      bytes[3] != 0x46 ||
      bytes[8] != 0x57 ||
      bytes[9] != 0x41 ||
      bytes[10] != 0x56 ||
      bytes[11] != 0x45) {
    return null;
  }
  final data = ByteData.sublistView(bytes);
  var offset = 12;
  int? byteRate;
  int? audioBytes;
  while (offset + 8 <= bytes.length) {
    final chunkSize = data.getUint32(offset + 4, Endian.little);
    final payload = offset + 8;
    if (payload + chunkSize > bytes.length) return null;
    final isFormat =
        bytes[offset] == 0x66 &&
        bytes[offset + 1] == 0x6d &&
        bytes[offset + 2] == 0x74 &&
        bytes[offset + 3] == 0x20;
    final isAudio =
        bytes[offset] == 0x64 &&
        bytes[offset + 1] == 0x61 &&
        bytes[offset + 2] == 0x74 &&
        bytes[offset + 3] == 0x61;
    if (isFormat && chunkSize >= 12) {
      byteRate = data.getUint32(payload + 8, Endian.little);
    } else if (isAudio) {
      audioBytes = chunkSize;
    }
    if (byteRate != null && audioBytes != null) break;
    offset = payload + chunkSize + (chunkSize.isOdd ? 1 : 0);
  }
  if (byteRate == null || byteRate <= 0 || audioBytes == null) return null;
  return Duration(microseconds: audioBytes * 1000000 ~/ byteRate);
}

abstract interface class AppVoiceSpeechDriver {
  bool get listening;
  bool get usingFallback;
  bool get supportsLivePcm;
  bool get usingDuplex;
  bool get supportsDuplexInput;

  Future<bool> startOnDevice({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  });

  Future<bool> startWakeWord({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  });

  Future<bool> startGeminiFallback({
    required ValueChanged<Uint8List> onAudio,
    VoidCallback? onSpeechEnd,
  });

  Future<bool> startBargeIn({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  });

  Future<bool> startLiveDuplex({
    required ValueChanged<Uint8List> onAudio,
    ValueChanged<bool>? onCaptureState,
  });

  Future<void> stopListening();
  Future<void> playGemini(Uint8List bytes);
  Future<void> startLivePcm({int sampleRate = 24000});
  Future<void> addLivePcm(Uint8List bytes);
  Future<void> finishLivePcm();
  Future<void> stopPlayback();
  Future<void> stopAll();
  Future<void> dispose();
}

class AppVoiceSpeech implements AppVoiceSpeechDriver {
  static const MethodChannel _wakeWordChannel = MethodChannel(
    'folks/app_voice_wake',
  );
  final SpeechToText _speech;
  final AppVoiceAudioOutput _audioOutput;
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _fallbackAudio;
  Pcm16SpeechEndDetector? _fallbackEndDetector;
  bool _fallbackEndSignaled = false;
  ValueChanged<String>? _onDeviceError;
  VoidCallback? _onDeviceListeningEnded;
  ValueChanged<String>? _wakePartial;
  ValueChanged<String>? _wakeFinal;
  ValueChanged<String>? _wakeError;
  VoidCallback? _wakeEnded;
  bool _initialized = false;
  bool _usingFallback = false;
  bool _usingDuplex = false;
  bool _usingWakeWord = false;
  Pcm16LiveChunker? _duplexChunker;

  AppVoiceSpeech({
    SpeechToText? speech,
    AppVoiceAudioOutput? audioOutput,
    AudioRecorder? recorder,
  }) : _speech = speech ?? SpeechToText(),
       _audioOutput = audioOutput ?? createAppVoiceAudioOutput(),
       _recorder = recorder {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _wakeWordChannel.setMethodCallHandler(_handleWakeWordMethod);
    }
  }

  @override
  bool get listening =>
      _speech.isListening || _usingFallback || _usingDuplex || _usingWakeWord;
  @override
  bool get usingFallback => _usingFallback;
  @override
  bool get supportsLivePcm => _audioOutput.supportsPcmStream;
  @override
  bool get usingDuplex => _usingDuplex;
  @override
  bool get supportsDuplexInput =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  IosRecordConfig _iosRecordConfig() {
    return IosRecordConfig(
      categoryOptions: AppVoicePreferences.instance.speakerphoneEnabled
          ? const <IosAudioCategoryOption>[
              IosAudioCategoryOption.defaultToSpeaker,
              IosAudioCategoryOption.allowBluetooth,
              IosAudioCategoryOption.allowBluetoothA2DP,
            ]
          : const <IosAudioCategoryOption>[
              IosAudioCategoryOption.allowBluetooth,
            ],
    );
  }

  Future<dynamic> _handleWakeWordMethod(MethodCall call) async {
    if (!_usingWakeWord) return;
    final arguments = call.arguments;
    final data = arguments is Map ? arguments : const <dynamic, dynamic>{};
    switch (call.method) {
      case 'result':
        final alternatives =
            (data['alternatives'] as List?)
                ?.map((item) => item.toString().trim())
                .where((item) => item.isNotEmpty)
                .toList(growable: false) ??
            const <String>[];
        for (final alternative in alternatives) {
          _wakePartial?.call(alternative);
          if (!_usingWakeWord) return;
        }
        if (data['final'] == true && alternatives.isNotEmpty) {
          _wakeFinal?.call(alternatives.first);
        }
      case 'error':
        _usingWakeWord = false;
        _wakeError?.call('android_wake_${data['code']}');
      case 'state':
        if (data['listening'] != false) return;
        _usingWakeWord = false;
        _wakeEnded?.call();
    }
  }

  @override
  Future<bool> startWakeWord({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    await stopAll();
    _wakePartial = onPartial;
    _wakeFinal = onFinal;
    _wakeError = onError;
    _wakeEnded = onListeningEnded;
    try {
      final started =
          await _wakeWordChannel.invokeMethod<bool>('start', <String, Object>{
            'locale': 'zh-TW',
          }) ??
          false;
      _usingWakeWord = started;
      return started;
    } on PlatformException catch (error) {
      _usingWakeWord = false;
      onError(error.code);
      return false;
    }
  }

  @override
  Future<bool> startOnDevice({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  }) async {
    if (!kIsWeb &&
        defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    await stopAll();
    _onDeviceError = onError;
    _onDeviceListeningEnded = onListeningEnded;
    if (!_initialized) {
      _initialized = await _speech.initialize(
        onError: (error) => _onDeviceError?.call(error.errorMsg),
        onStatus: (status) {
          if (status == SpeechToText.doneStatus) {
            final callback = _onDeviceListeningEnded;
            if (callback != null) scheduleMicrotask(callback);
          }
        },
      );
    }
    if (!_initialized) return false;
    try {
      await _speech.listen(
        onResult: (result) {
          final words = result.recognizedWords.trim();
          if (words.isEmpty) return;
          if (result.finalResult) {
            onFinal(words);
          } else {
            onPartial(words);
          }
        },
        listenOptions: stt.SpeechListenOptions(
          onDevice: !kIsWeb,
          partialResults: true,
          cancelOnError: true,
          autoPunctuation: true,
          listenMode: stt.ListenMode.confirmation,
          localeId: AppVoicePreferences.instance.recognitionLocale,
          pauseFor: const Duration(seconds: 2),
          listenFor: const Duration(seconds: 20),
        ),
      );
      if (kIsWeb) return true;
      // Android reports `listening` asynchronously. A short grace period avoids
      // both the immediate-status race and silently claiming that an unavailable
      // offline recognizer has started.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return _speech.isListening || _speech.lastRecognizedWords.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> startGeminiFallback({
    required ValueChanged<Uint8List> onAudio,
    VoidCallback? onSpeechEnd,
  }) async {
    await stopAll();
    final recorder = _recorder ??= AudioRecorder();
    if (!await recorder.hasPermission()) return false;
    final stream = await recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
        streamBufferSize: 1280,
        androidConfig: const AndroidRecordConfig(
          audioSource: AndroidAudioSource.voiceCommunication,
        ),
        iosConfig: _iosRecordConfig(),
      ),
    );
    _usingFallback = true;
    _fallbackEndDetector = onSpeechEnd == null
        ? null
        : Pcm16SpeechEndDetector();
    _fallbackEndSignaled = false;
    _fallbackAudio = stream.listen((bytes) {
      if (!_usingFallback) return;
      onAudio(bytes);
      final ended = _fallbackEndDetector?.add(bytes) ?? false;
      if (!ended || _fallbackEndSignaled || onSpeechEnd == null) return;
      _fallbackEndSignaled = true;
      scheduleMicrotask(() {
        if (_usingFallback) onSpeechEnd();
      });
    });
    return true;
  }

  @override
  Future<bool> startBargeIn({
    required ValueChanged<String> onPartial,
    required ValueChanged<String> onFinal,
    required ValueChanged<String> onError,
    VoidCallback? onListeningEnded,
  }) async {
    if (!kIsWeb &&
        defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    await stopListening();
    _onDeviceError = onError;
    _onDeviceListeningEnded = onListeningEnded;
    if (!_initialized) {
      _initialized = await _speech.initialize(
        onError: (error) => _onDeviceError?.call(error.errorMsg),
        onStatus: (status) {
          if (status == SpeechToText.doneStatus) {
            final callback = _onDeviceListeningEnded;
            if (callback != null) scheduleMicrotask(callback);
          }
        },
      );
    }
    if (!_initialized) return false;
    try {
      await _speech.listen(
        onResult: (result) {
          final words = result.recognizedWords.trim();
          if (words.isEmpty) return;
          if (result.finalResult) {
            onFinal(words);
          } else {
            onPartial(words);
          }
        },
        listenOptions: stt.SpeechListenOptions(
          onDevice: !kIsWeb,
          partialResults: true,
          cancelOnError: false,
          autoPunctuation: true,
          listenMode: stt.ListenMode.dictation,
          localeId: AppVoicePreferences.instance.recognitionLocale,
          pauseFor: const Duration(seconds: 1),
          listenFor: const Duration(seconds: 20),
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> startLiveDuplex({
    required ValueChanged<Uint8List> onAudio,
    ValueChanged<bool>? onCaptureState,
  }) async {
    if (!supportsDuplexInput) return false;
    await stopListening();
    final recorder = _recorder ??= AudioRecorder();
    if (!await recorder.hasPermission()) return false;
    final stream = await recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
        streamBufferSize: 1280,
        androidConfig: const AndroidRecordConfig(
          audioSource: AndroidAudioSource.voiceCommunication,
        ),
        iosConfig: _iosRecordConfig(),
      ),
    );
    _duplexChunker = Pcm16LiveChunker();
    _usingDuplex = true;
    onCaptureState?.call(true);
    _fallbackAudio = stream.listen(
      (bytes) {
        if (!_usingDuplex) return;
        for (final chunk in _duplexChunker!.add(bytes)) {
          onAudio(chunk);
        }
      },
      onError: (_) {
        _usingDuplex = false;
        onCaptureState?.call(false);
      },
      onDone: () {
        _usingDuplex = false;
        onCaptureState?.call(false);
      },
    );
    return true;
  }

  @override
  Future<void> stopListening() async {
    if (_usingWakeWord) {
      _usingWakeWord = false;
      _wakePartial = null;
      _wakeFinal = null;
      _wakeError = null;
      _wakeEnded = null;
      try {
        await _wakeWordChannel.invokeMethod<void>('stop');
      } on PlatformException catch (_) {}
    }
    if (_speech.isListening) await _speech.stop();
    if (_usingFallback || _usingDuplex || _fallbackAudio != null) {
      _usingFallback = false;
      _usingDuplex = false;
      await _fallbackAudio?.cancel();
      _fallbackAudio = null;
      _fallbackEndDetector = null;
      _fallbackEndSignaled = false;
      _duplexChunker?.clear();
      _duplexChunker = null;
      try {
        await _recorder?.stop();
      } catch (_) {}
    }
  }

  @override
  Future<void> playGemini(Uint8List bytes) async {
    await stopListening();
    await stopPlayback();
    await _audioOutput.play(
      bytes,
      expectedDuration: appVoiceWavDuration(bytes),
    );
  }

  @override
  Future<void> startLivePcm({int sampleRate = 24000}) async {
    await _audioOutput.startPcmStream(sampleRate: sampleRate);
  }

  @override
  Future<void> addLivePcm(Uint8List bytes) => _audioOutput.addPcmChunk(bytes);

  @override
  Future<void> finishLivePcm() => _audioOutput.finishPcmStream();

  @override
  Future<void> stopPlayback() => _audioOutput.stop();

  @override
  Future<void> stopAll() async {
    await stopListening();
    await stopPlayback();
  }

  @override
  Future<void> dispose() async {
    await stopAll();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _wakeWordChannel.setMethodCallHandler(null);
    }
    await _recorder?.dispose();
    _recorder = null;
    await _audioOutput.dispose();
  }
}
