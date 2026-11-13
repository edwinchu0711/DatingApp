import '../agent_quota_service.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'app_voice_models.dart';
import '../appwrite_jwt_provider.dart';

abstract interface class AppVoiceClient {
  Stream<AppVoiceEvent> get events;
  bool get connected;
  String get consentVersion;
  bool get supportsLiveAudio;
  bool get supportsFullDuplex;
  bool get supportsStructuredConfirmation;
  int get protocolVersion;
  bool get supportsTasks;

  Future<void> prepare();

  Future<void> connect({
    required String userId,
    required AppVoicePageContext context,
    required String inputMode,
    required String outputMode,
    List<String>? scriptLines,
    bool resumeVoice = false,
    List<Map<String, String>>? recentTurns,
  });

  void updateContext(AppVoicePageContext context);
  void sendUtterance(String text);
  void sendInterrupt();
  void sendScriptLine(String text);
  void sendConfirmationResponse({
    required String confirmationId,
    required String spokenPhrase,
  });
  void sendAudio(Uint8List bytes);
  void endAudio();
  void sendActionResult(String actionId, AppVoiceActionResult result);
  void sendTaskCancel(String taskRef, {int? expectedRevision});
  void sendTaskInteraction(
    String action,
    String taskRef, {
    int? expectedRevision,
    Map<String, dynamic>? values,
  });
  Future<void> close();
  Future<void> dispose();
}

abstract interface class AppVoiceStatusCapability {
  bool get supportsOperationalStatus;
}

abstract interface class AppVoiceExperienceTransport {
  void sendExperienceEvent(Map<String, dynamic> event);
}

class AppVoiceSocketClient
    implements
        AppVoiceClient,
        AppVoiceStatusCapability,
        AppVoiceExperienceTransport {
  @override
  void sendExperienceEvent(Map<String, dynamic> event) => _send(event);
  @override
  bool supportsOperationalStatus = false;
  static const String _baseUrl = 'https://service.misproject.us.ci';
  static const String _defaultConsentVersion =
      'demo-free-gemini-live-ollama-memory-v1';
  static const String _installationKey = 'app_voice_installation_id_v1';

  final http.Client _http;
  final bool _ownsHttp;
  final Future<String> Function() _jwtProvider;
  final StreamController<AppVoiceEvent> _events =
      StreamController<AppVoiceEvent>.broadcast();

  WebSocketChannel? _channel;
  WebSocketChannel? _lastContextChannel;
  String? _lastContextPayload;
  StreamSubscription<dynamic>? _subscription;
  Completer<void>? _ready;
  Completer<void>? _duplexReady;
  bool _disposed = false;
  bool _capabilityLoaded = false;
  bool _supportsLiveAudio = false;
  bool _supportsFullDuplex = false;
  bool _supportsStructuredConfirmation = false;
  bool _requiresAuthenticatedSession = false;
  int _protocolVersion = 1;
  bool _supportsTasks = false;
  String _consentVersion = _defaultConsentVersion;

  AppVoiceSocketClient({
    http.Client? httpClient,
    Future<String> Function()? jwtProvider,
  }) : _http = httpClient ?? http.Client(),
       _ownsHttp = httpClient == null,
       _jwtProvider = jwtProvider ?? AppwriteJwtProvider.instance.getJwt;

  @override
  Stream<AppVoiceEvent> get events => _events.stream;

  @override
  bool get connected => _channel != null;

  @override
  String get consentVersion => _consentVersion;

  @override
  bool get supportsLiveAudio => _supportsLiveAudio;

  @override
  bool get supportsFullDuplex => _supportsFullDuplex;

  @override
  bool get supportsStructuredConfirmation => _supportsStructuredConfirmation;

  @override
  int get protocolVersion => _protocolVersion;

  @override
  bool get supportsTasks => _supportsTasks;

  @override
  Future<void> prepare() async {
    if (_capabilityLoaded) return;
    final response = await _http
        .get(Uri.parse('$_baseUrl/api/app-voice/capability'))
        .timeout(const Duration(seconds: 10));
    final payload = _decode(response.body);
    supportsOperationalStatus = payload['operational_status_version'] == 1;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('app_voice_capability_failed');
    }
    if (payload['enabled'] != true) {
      throw StateError('app_voice_unavailable');
    }
    _consentVersion =
        payload['consent_version']?.toString() ?? _defaultConsentVersion;
    final protocolVersion =
        int.tryParse(payload['protocol_version']?.toString() ?? '') ?? 1;
    _protocolVersion = protocolVersion;
    _supportsLiveAudio =
        protocolVersion >= 2 && payload['gemini_live_audio'] == true;
    _supportsFullDuplex =
        protocolVersion >= 3 && payload['full_duplex_live'] == true;
    _supportsStructuredConfirmation =
        protocolVersion >= 2 && payload['structured_confirmation'] == true;
    _supportsTasks =
        protocolVersion >= 4 &&
        payload['task_service'] == true &&
        (int.tryParse(payload['task_protocol_version']?.toString() ?? '') ??
                0) >=
            1;
    _requiresAuthenticatedSession =
        payload['authenticated_session_required'] == true ||
        payload['session_memory'] == true;
    _capabilityLoaded = true;
  }

  Future<String> _installationId() async {
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getString(_installationKey);
    if (existing != null && existing.length >= 16) return existing;
    final random = Random.secure();
    final generated = List<int>.generate(
      16,
      (_) => random.nextInt(256),
    ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    await preferences.setString(_installationKey, generated);
    return generated;
  }

  @override
  Future<void> connect({
    required String userId,
    required AppVoicePageContext context,
    required String inputMode,
    required String outputMode,
    List<String>? scriptLines,
    bool resumeVoice = false,
    List<Map<String, String>>? recentTurns,
  }) async {
    if (_disposed || connected) return;
    await prepare();
    final jwt = _requiresAuthenticatedSession
        ? await _jwtProvider().timeout(const Duration(seconds: 5))
        : '';
    if (_requiresAuthenticatedSession && jwt.trim().isEmpty) {
      throw StateError('app_voice_authenticated_session_required');
    }
    final response = await _http
        .post(
          Uri.parse('$_baseUrl/api/app-voice/session'),
          headers: <String, String>{
            'Content-Type': 'application/json',
            if (jwt.isNotEmpty) 'Authorization': 'Bearer $jwt',
          },
          body: jsonEncode(<String, dynamic>{
            'installation_id': await _installationId(),
            'user_id': userId,
            'consent_version': consentVersion,
            'consent_accepted_at': DateTime.now().toUtc().toIso8601String(),
            'input_mode': inputMode,
            'output_mode': outputMode,
            'client_protocol_version': protocolVersion,
          }),
        )
        .timeout(const Duration(seconds: 10));
    final payload = _decode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = payload['detail'];
      final code = detail is Map
          ? detail['code']?.toString()
          : detail?.toString();
      if (code == 'agent_quota_exhausted' ||
          code == 'agent_quota_unavailable') {
        unawaited(
          AgentQuotaService.instance.warn(
            code == 'agent_quota_exhausted'
                ? agentQuotaExhausted
                : agentQuotaUnavailable,
          ),
        );
      }
      throw StateError(code ?? 'app_voice_session_failed');
    }
    final uri = Uri.tryParse(payload['websocket_url']?.toString() ?? '');
    final ticket = payload['ticket']?.toString() ?? '';
    if (uri == null ||
        uri.scheme != 'wss' ||
        uri.host != 'service.misproject.us.ci') {
      throw StateError('invalid_app_voice_websocket');
    }
    final ready = Completer<void>();
    _ready = ready;
    final duplexReady = outputMode == 'gemini_live_duplex'
        ? Completer<void>()
        : null;
    _duplexReady = duplexReady;
    final channel = WebSocketChannel.connect(uri);
    await channel.ready.timeout(const Duration(seconds: 10));
    _channel = channel;
    _subscription = channel.stream.listen(
      _handleMessage,
      onError: (Object error, StackTrace stack) {
        _emit(
          AppVoiceEvent('error', <String, dynamic>{'code': 'websocket_error'}),
        );
        unawaited(close());
      },
      onDone: () {
        _channel = null;
        if (!(_ready?.isCompleted ?? true)) {
          _ready!.completeError(StateError('app_voice_connection_closed'));
        }
        if (!(_duplexReady?.isCompleted ?? true)) {
          _duplexReady!.completeError(
            StateError('app_voice_duplex_connection_closed'),
          );
        }
        _emit(const AppVoiceEvent('closed'));
      },
    );
    final connectHello = <String, dynamic>{
      'type': 'hello',
      'ticket': ticket,
      'input_mode': inputMode,
      'output_mode': outputMode,
      'client_protocol_version': protocolVersion,
      'context': context.toJson(),
      if (resumeVoice) 'resume_voice': true,
      if (recentTurns != null && recentTurns.isNotEmpty)
        'recent_turns': <Map<String, String>>[
          for (final item in recentTurns) Map<String, String>.from(item),
        ],
      if (scriptLines != null && scriptLines.isNotEmpty)
        'script_lines': List<String>.unmodifiable(scriptLines),
    };
    channel.sink.add(jsonEncode(connectHello));
    try {
      await ready.future.timeout(const Duration(seconds: 10));
      if (duplexReady != null) {
        await duplexReady.future.timeout(const Duration(seconds: 12));
      }
    } catch (_) {
      await close();
      rethrow;
    }
  }

  static Map<String, dynamic> _decode(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
    } catch (_) {
      return const {};
    }
  }

  void _handleMessage(dynamic message) {
    if (message is! String) return;
    final event = AppVoiceEvent.fromJson(_decode(message));
    if ({
      'audio_complete',
      'audio_unavailable',
      'closed',
    }.contains(event.type)) {
      AgentQuotaService.instance.changed();
    }
    if (event.type == 'ready' && !(_ready?.isCompleted ?? true)) {
      _ready!.complete();
    }
    if (event.type == 'state' &&
        event.data['state'] == 'duplex_ready' &&
        !(_duplexReady?.isCompleted ?? true)) {
      _duplexReady!.complete();
    }
    _emit(event);
  }

  void _emit(AppVoiceEvent event) {
    if (!_disposed && !_events.isClosed) _events.add(event);
  }

  void _send(Map<String, dynamic> payload) {
    _channel?.sink.add(jsonEncode(payload));
  }

  @override
  void updateContext(AppVoicePageContext context) {
    if (_channel == null) return;
    final safe = context.toJson();
    final encoded = jsonEncode(safe);
    if (identical(_lastContextChannel, _channel) &&
        _lastContextPayload == encoded)
      return;
    _lastContextChannel = _channel;
    _lastContextPayload = encoded;
    _send(<String, dynamic>{'type': 'context_changed', 'context': safe});
  }

  @override
  void sendUtterance(String text) {
    _send(<String, dynamic>{'type': 'utterance', 'text': text});
  }

  @override
  void sendInterrupt() {
    _send(const <String, dynamic>{'type': 'interrupt'});
  }

  @override
  void sendScriptLine(String text) {
    _send(<String, dynamic>{'type': 'script_line_request', 'text': text});
  }

  @override
  void sendConfirmationResponse({
    required String confirmationId,
    required String spokenPhrase,
  }) {
    _send(<String, dynamic>{
      'type': 'confirmation_response',
      'confirmation_id': confirmationId,
      'accepted': true,
      'spoken_phrase': spokenPhrase,
    });
  }

  @override
  void sendAudio(Uint8List bytes) => _channel?.sink.add(bytes);

  @override
  void endAudio() => _send(const <String, dynamic>{'type': 'audio_end'});

  @override
  void sendActionResult(String actionId, AppVoiceActionResult result) {
    _send(<String, dynamic>{
      'type': 'action_result',
      'action_id': actionId,
      ...result.toJson(),
    });
  }

  @override
  void sendTaskCancel(String taskRef, {int? expectedRevision}) {
    _send(<String, dynamic>{
      'type': 'task_cancel',
      'task_ref': taskRef,
      'expected_revision': ?expectedRevision,
    });
  }

  @override
  void sendTaskInteraction(
    String action,
    String taskRef, {
    int? expectedRevision,
    Map<String, dynamic>? values,
  }) {
    if (!const <String>{
      'retry',
      'input',
      'dismiss',
      'undo',
      'pause',
    }.contains(action)) {
      return;
    }
    _send(<String, dynamic>{
      'type': 'task_$action',
      'task_ref': taskRef,
      'expected_revision': ?expectedRevision,
      if (action == 'input' && values != null) 'values': values,
    });
  }

  Future<List<AppVoiceTask>> loadTasks({String filter = 'all'}) async {
    if (!supportsTasks) return const <AppVoiceTask>[];
    final jwt = await _jwtProvider().timeout(const Duration(seconds: 5));
    if (jwt.trim().isEmpty) {
      throw StateError('app_voice_authenticated_session_required');
    }
    final response = await _http
        .get(
          Uri.parse('$_baseUrl/api/app-voice/tasks?filter=$filter&limit=20'),
          headers: <String, String>{'Authorization': 'Bearer ${jwt.trim()}'},
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('app_voice_tasks_failed');
    }
    final payload = _decode(response.body);
    return <AppVoiceTask>[
      for (final item in payload['tasks'] as List? ?? const <dynamic>[])
        if (item is Map) AppVoiceTask.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  @override
  Future<void> close() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        channel.sink.add(jsonEncode(const <String, dynamic>{'type': 'stop'}));
        await channel.sink.close(ws_status.normalClosure);
      } catch (_) {}
    }
    await _subscription?.cancel();
    _subscription = null;
    final ready = _ready;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(StateError('app_voice_connection_closed'));
    }
    _ready = null;
    final duplexReady = _duplexReady;
    if (duplexReady != null && !duplexReady.isCompleted) {
      duplexReady.completeError(StateError('app_voice_duplex_closed'));
    }
    _duplexReady = null;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    await close();
    _disposed = true;
    if (_ownsHttp) _http.close();
    await _events.close();
  }
}
