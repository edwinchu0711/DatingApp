import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

enum RegistrationVoicePhase { idle, connecting, listening, processing, failed }

class RegistrationVoiceEvent {
  final String type;
  final Map<String, dynamic> data;

  const RegistrationVoiceEvent(this.type, [this.data = const {}]);

  factory RegistrationVoiceEvent.fromJson(Map<String, dynamic> json) {
    return RegistrationVoiceEvent(
      json['type']?.toString() ?? 'unknown',
      Map<String, dynamic>.from(json),
    );
  }

  Map<String, dynamic> get changes =>
      Map<String, dynamic>.from(data['changes'] as Map? ?? const {});

  List<Map<String, dynamic>> get rejected =>
      (data['rejected'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);

  List<String> get warnings => (data['warnings'] as List? ?? const [])
      .map((item) => item.toString())
      .toList();

  int get baseRevision => (data['base_revision'] as num?)?.toInt() ?? -1;
  int get revision => (data['revision'] as num?)?.toInt() ?? baseRevision;
  String get text => data['text']?.toString() ?? '';
  bool get finalTranscript => data['final'] == true;
}

abstract interface class RegistrationVoiceClient {
  Stream<RegistrationVoiceEvent> get events;
  RegistrationVoicePhase get phase;
  bool get isActive;

  Future<void> start({
    required Map<String, dynamic> form,
    required int revision,
  });

  void updateForm(Map<String, dynamic> form, int revision);
  Future<void> stop();
  Future<void> dispose();
}

typedef VoiceSocketConnector = Future<WebSocketChannel> Function(Uri uri);

Future<WebSocketChannel> _defaultSocketConnector(Uri uri) async {
  final channel = WebSocketChannel.connect(uri);
  await channel.ready;
  return channel;
}

class RegistrationVoiceService implements RegistrationVoiceClient {
  static const String _baseUrl = 'https://service.misproject.us.ci';
  static const String _consentVersion = 'free-tier-voice-v1';
  static const String _installationIdKey =
      'registration_voice_installation_id_v1';

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  AudioRecorder? _recorder;
  final VoiceSocketConnector _socketConnector;
  final StreamController<RegistrationVoiceEvent> _eventsController =
      StreamController<RegistrationVoiceEvent>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _socketSubscription;
  StreamSubscription<Uint8List>? _audioSubscription;
  Timer? _durationTimer;
  Timer? _forceCloseTimer;
  Completer<void>? _readyCompleter;
  RegistrationVoicePhase _phase = RegistrationVoicePhase.idle;
  Map<String, dynamic> _latestForm = const {};
  int _latestRevision = 0;
  bool _closing = false;
  bool _disposed = false;

  RegistrationVoiceService({
    http.Client? httpClient,
    AudioRecorder? recorder,
    VoiceSocketConnector socketConnector = _defaultSocketConnector,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _recorder = recorder,
       _socketConnector = socketConnector;

  @override
  Stream<RegistrationVoiceEvent> get events => _eventsController.stream;

  @override
  RegistrationVoicePhase get phase => _phase;

  @override
  bool get isActive => switch (_phase) {
    RegistrationVoicePhase.connecting ||
    RegistrationVoicePhase.listening ||
    RegistrationVoicePhase.processing => true,
    _ => false,
  };

  void _emit(RegistrationVoiceEvent event) {
    if (!_disposed && !_eventsController.isClosed) {
      _eventsController.add(event);
    }
  }

  void _setPhase(RegistrationVoicePhase phase, [String? message]) {
    _phase = phase;
    _emit(
      RegistrationVoiceEvent('state', {
        'phase': phase.name,
        'message': ?message,
      }),
    );
  }

  Future<String> _installationId() async {
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getString(_installationIdKey);
    if (existing != null && existing.length >= 16) return existing;
    final random = Random.secure();
    final generated = List<int>.generate(
      16,
      (_) => random.nextInt(256),
    ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    await preferences.setString(_installationIdKey, generated);
    return generated;
  }

  @override
  Future<void> start({
    required Map<String, dynamic> form,
    required int revision,
  }) async {
    if (_disposed || isActive) return;
    _closing = false;
    _latestForm = _safeForm(form);
    _latestRevision = revision;
    _setPhase(RegistrationVoicePhase.connecting, '正在取得麥克風權限');

    try {
      final recorder = _recorder ??= AudioRecorder();
      if (!await recorder.hasPermission()) {
        throw const RegistrationVoiceException('microphone_permission_denied');
      }

      final response = await _httpClient
          .post(
            Uri.parse('$_baseUrl/api/registration/voice/session'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'installation_id': await _installationId(),
              'consent_version': _consentVersion,
              'consent_accepted_at': DateTime.now().toUtc().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 10));
      final payload = _decodeObject(response.body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw RegistrationVoiceException(
          payload['detail']?.toString() ?? 'session_request_failed',
        );
      }

      final ticket = payload['ticket']?.toString() ?? '';
      final socketUri = Uri.tryParse(
        payload['websocket_url']?.toString() ?? '',
      );
      if (ticket.isEmpty || socketUri == null || socketUri.scheme != 'wss') {
        throw const RegistrationVoiceException('invalid_session_response');
      }
      if (socketUri.host != 'service.misproject.us.ci') {
        throw const RegistrationVoiceException('unexpected_websocket_host');
      }

      final ready = Completer<void>();
      _readyCompleter = ready;
      final channel = await _socketConnector(
        socketUri,
      ).timeout(const Duration(seconds: 10));
      _channel = channel;
      _socketSubscription = channel.stream.listen(
        _handleSocketMessage,
        onError: (Object error, StackTrace stackTrace) {
          unawaited(_fail('websocket_error'));
        },
        onDone: () {
          if (!_closing && _phase != RegistrationVoicePhase.idle) {
            unawaited(_fail('websocket_closed'));
          }
        },
      );
      channel.sink.add(
        jsonEncode({
          'type': 'hello',
          'ticket': ticket,
          'revision': _latestRevision,
          'form': _latestForm,
        }),
      );
      await ready.future.timeout(const Duration(seconds: 12));

      final audioStream = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          autoGain: true,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      _audioSubscription = audioStream.listen(
        (chunk) {
          if (!_closing && isActive) _channel?.sink.add(chunk);
        },
        onError: (Object error, StackTrace stackTrace) {
          unawaited(_fail('audio_stream_error'));
        },
      );

      final maxSeconds =
          (payload['max_duration_seconds'] as num?)?.toInt() ?? 120;
      _durationTimer = Timer(
        Duration(seconds: maxSeconds.clamp(10, 600)),
        stop,
      );
    } on RegistrationVoiceException catch (error) {
      await _fail(error.code);
    } on TimeoutException {
      await _fail('connection_timeout');
    } catch (_) {
      await _fail('voice_start_failed');
    }
  }

  static Map<String, dynamic> _decodeObject(String body) {
    try {
      final value = jsonDecode(body);
      return value is Map ? Map<String, dynamic>.from(value) : const {};
    } catch (_) {
      return const {};
    }
  }

  static Map<String, dynamic> _safeForm(Map<String, dynamic> form) {
    const allowed = {
      'nickname',
      'email',
      'gender',
      'phone',
      'age',
      'region',
      'interest',
    };
    return {
      for (final entry in form.entries)
        if (allowed.contains(entry.key)) entry.key: entry.value,
    };
  }

  void _handleSocketMessage(dynamic message) {
    if (message is! String) return;
    final payload = _decodeObject(message);
    final event = RegistrationVoiceEvent.fromJson(payload);
    switch (event.type) {
      case 'ready':
        if (!(_readyCompleter?.isCompleted ?? true)) {
          _readyCompleter!.complete();
        }
        _setPhase(RegistrationVoicePhase.listening, '正在聆聽');
        break;
      case 'provider_reconnecting':
        _setPhase(RegistrationVoicePhase.connecting, '正在切換語音服務');
        break;
      case 'session_timeout' || 'audio_limit_reached':
        _setPhase(RegistrationVoicePhase.processing, '正在整理最後的內容');
        break;
      case 'provider_unavailable' || 'local_rate_limit':
        unawaited(_fail(event.type));
        break;
      case 'closed':
        _emit(event);
        unawaited(_finish());
        break;
      default:
        _emit(event);
        break;
    }
  }

  @override
  void updateForm(Map<String, dynamic> form, int revision) {
    _latestForm = _safeForm(form);
    _latestRevision = revision;
    if (!isActive || _closing) return;
    _channel?.sink.add(
      jsonEncode({
        'type': 'form_state_changed',
        'revision': _latestRevision,
        'form': _latestForm,
      }),
    );
  }

  @override
  Future<void> stop() async {
    if (!isActive || _closing) return;
    _closing = true;
    _durationTimer?.cancel();
    _durationTimer = null;
    _setPhase(RegistrationVoicePhase.processing, '正在整理最後的內容');
    await _audioSubscription?.cancel();
    _audioSubscription = null;
    try {
      await _recorder?.stop();
    } catch (_) {}
    _channel?.sink.add(jsonEncode({'type': 'stop'}));
    _forceCloseTimer?.cancel();
    _forceCloseTimer = Timer(const Duration(seconds: 5), _finish);
  }

  Future<void> _fail(String code) async {
    if (_disposed || _phase == RegistrationVoicePhase.failed) return;
    _closing = true;
    _emit(RegistrationVoiceEvent('error', {'code': code}));
    _setPhase(RegistrationVoicePhase.failed, code);
    await _cleanupSocket();
    _closing = false;
  }

  Future<void> _finish() async {
    if (_disposed) return;
    _closing = true;
    await _cleanupSocket();
    _closing = false;
    _setPhase(RegistrationVoicePhase.idle);
  }

  Future<void> _cleanupSocket() async {
    _durationTimer?.cancel();
    _forceCloseTimer?.cancel();
    _durationTimer = null;
    _forceCloseTimer = null;
    await _audioSubscription?.cancel();
    _audioSubscription = null;
    try {
      await _recorder?.stop();
    } catch (_) {}
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    try {
      await _channel?.sink.close(ws_status.normalClosure);
    } catch (_) {}
    _channel = null;
    final ready = _readyCompleter;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(
        const RegistrationVoiceException('connection_closed'),
      );
    }
    _readyCompleter = null;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _closing = true;
    await _cleanupSocket();
    if (_ownsHttpClient) _httpClient.close();
    await _recorder?.dispose();
    _recorder = null;
    await _eventsController.close();
  }
}

class RegistrationVoiceException implements Exception {
  final String code;

  const RegistrationVoiceException(this.code);

  @override
  String toString() => 'RegistrationVoiceException($code)';
}
