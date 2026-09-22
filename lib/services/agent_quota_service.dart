import '../widgets/agent_quota_warning_dialog.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'appwrite_jwt_provider.dart';
import 'app_session.dart';
import 'push_notification_service.dart';

const agentQuotaExhausted = 'Agent 額度不足，請至設定 → Agent額度查看。';
const agentQuotaUnavailable = '暫時無法確認額度，請稍後再試。';

String formatAgentTokens(num value) {
  if (value <= 0) return '0';
  final millions = value >= 999950;
  final amount = value / (millions ? 1000000 : 1000);
  if (amount < 0.1) return '<0.1K';
  final number = amount.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  return '$number${millions ? 'M' : 'K'}';
}

class AgentQuotaService {
  AgentQuotaService({
    http.Client Function()? clientFactory,
    DateTime Function()? clock,
  }) : _clientFactory = clientFactory ?? http.Client.new,
       _clock = clock ?? DateTime.now;

  static const snapshotTtl = Duration(seconds: 20);
  final http.Client Function() _clientFactory;
  final DateTime Function() _clock;
  static final instance = AgentQuotaService();
  final ValueNotifier<int> revision = ValueNotifier(0);
  bool _warningOpen = false;
  Map<String, dynamic>? _snapshot;
  String? _snapshotUserId;
  int? _snapshotEpoch;
  DateTime? _snapshotAt;
  Future<Map<String, dynamic>>? _loadInFlight;
  _QuotaSession? _loadInFlightSession;
  int? _loadInFlightMutation;
  int _mutationGeneration = 0;

  Map<String, dynamic>? get cachedSnapshot {
    final session = _currentSession;
    if (session == null || !_snapshotBelongsTo(session) || _snapshot == null) {
      if (session == null ||
          _snapshot != null && !_snapshotBelongsTo(session)) {
        _discardSnapshot();
      }
      return null;
    }
    return Map<String, dynamic>.from(_snapshot!);
  }

  bool get hasFreshSnapshot {
    final session = _currentSession;
    final fetchedAt = _snapshotAt;
    if (session == null ||
        (_snapshot != null && !_snapshotBelongsTo(session))) {
      _discardSnapshot();
      return false;
    }
    return _snapshotBelongsTo(session) &&
        _snapshot != null &&
        fetchedAt != null &&
        _clock().difference(fetchedAt) <= snapshotTtl;
  }

  _QuotaSession? get _currentSession {
    final session = AppSession.instance;
    final userId = session.userId;
    if (session.mode != SessionMode.online || userId == null) return null;
    return _QuotaSession(userId, session.epoch);
  }

  bool _sameSession(_QuotaSession? left, _QuotaSession? right) =>
      left?.userId == right?.userId && left?.epoch == right?.epoch;

  bool _snapshotBelongsTo(_QuotaSession session) =>
      _snapshotUserId == session.userId && _snapshotEpoch == session.epoch;

  void _rememberSnapshot(Map<String, dynamic> quota, _QuotaSession session) {
    _snapshot = Map<String, dynamic>.from(quota);
    _snapshotUserId = session.userId;
    _snapshotEpoch = session.epoch;
    _snapshotAt = _clock();
  }

  void _invalidateSnapshot() {
    _mutationGeneration++;
    _discardSnapshot();
  }

  void _discardSnapshot() {
    _snapshot = null;
    _snapshotUserId = null;
    _snapshotEpoch = null;
    _snapshotAt = null;
  }

  Future<Map<String, String>> headers() async => {
    'Authorization': 'Bearer ${await AppwriteJwtProvider.instance.getJwt()}',
    'Content-Type': 'application/json',
    'Cache-Control': 'no-cache',
  };

  Future<Map<String, dynamic>> load({bool forceFresh = false}) {
    final session = _currentSession;
    if (!forceFresh && hasFreshSnapshot) {
      return Future<Map<String, dynamic>>.value(cachedSnapshot!);
    }
    final inFlight = _loadInFlight;
    if (inFlight != null &&
        _sameSession(_loadInFlightSession, session) &&
        _loadInFlightMutation == _mutationGeneration) {
      return inFlight.then(Map<String, dynamic>.from);
    }

    final mutationAtStart = _mutationGeneration;
    final future = _request('').then((quota) {
      if (_sameSession(session, _currentSession) &&
          mutationAtStart == _mutationGeneration &&
          session != null) {
        _rememberSnapshot(quota, session);
      }
      return Map<String, dynamic>.from(quota);
    });
    _loadInFlight = future;
    _loadInFlightSession = session;
    _loadInFlightMutation = mutationAtStart;
    void clearInFlight() {
      if (identical(_loadInFlight, future)) {
        _loadInFlight = null;
        _loadInFlightSession = null;
        _loadInFlightMutation = null;
      }
    }

    future.then<void>(
      (_) => clearInFlight(),
      onError: (Object _, StackTrace _) => clearInFlight(),
    );
    return future;
  }

  Future<Map<String, dynamic>> redeem(String code) async {
    final session = _currentSession;
    final result = await _request('/redeem', code: code);
    final rawQuota = result['quota'];
    if (session != null &&
        _sameSession(session, _currentSession) &&
        rawQuota is Map) {
      _mutationGeneration++;
      _rememberSnapshot(Map<String, dynamic>.from(rawQuota), session);
    }
    return result;
  }

  Future<void> syncUserName() async {
    await _request('/sync-name', body: const <String, dynamic>{});
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String? code,
    Map<String, dynamic>? body,
  }) async {
    final epoch = AppSession.instance.epoch;
    final ownerId = AppSession.instance.userId;
    final client = _clientFactory();
    try {
      final uri = Uri.parse(
        'https://service.misproject.us.ci/api/agent-quota$path',
      );
      final response =
          await (code == null && body == null
                  ? client.get(uri, headers: await headers())
                  : client.post(
                      uri,
                      headers: await headers(),
                      body: jsonEncode(body ?? {'code': code}),
                    ))
              .timeout(const Duration(seconds: 20));
      if (epoch != AppSession.instance.epoch ||
          ownerId != AppSession.instance.userId) {
        throw StateError('登入狀態已變更');
      }
      if (response.statusCode != 200) throw StateError(agentQuotaUnavailable);
      return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    } finally {
      client.close();
    }
  }

  Future<void> initialize() async {
    final session = AppSession.instance;
    if (session.mode != SessionMode.online || session.userId == null) return;
    try {
      // Each authenticated login refresh checks Appwrite. The server date marker
      // makes repeated login/refresh safe, including multiple devices.
      await load();
    } catch (_) {
      // A refill outage must not block login; the next quota check retries.
    }
  }

  void changed() {
    _invalidateSnapshot();
    revision.value++;
  }

  Future<void> warn(String message) async {
    final context =
        PushNotificationService.instance.navigatorKey.currentContext;
    if (_warningOpen || context == null || !context.mounted) return;
    _warningOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (context) => AgentQuotaWarningDialog(
          message: message,
          exhausted: message == agentQuotaExhausted,
        ),
      );
    } finally {
      _warningOpen = false;
    }
  }

  /// Preserve the response body for existing callers; quota failures are business errors.
  Future<http.StreamedResponse> inspect(http.StreamedResponse response) async {
    if (response.statusCode != 403 && response.statusCode != 503) {
      return response;
    }
    final bytes = await response.stream.toBytes();
    try {
      final detail = (jsonDecode(utf8.decode(bytes)) as Map)['detail'];
      final code = detail is Map ? detail['code'] : detail;
      if (code == 'agent_quota_exhausted' ||
          code == 'agent_quota_unavailable') {
        unawaited(
          warn(
            code == 'agent_quota_exhausted'
                ? agentQuotaExhausted
                : agentQuotaUnavailable,
          ),
        );
      }
    } catch (_) {
      /* Let the existing caller interpret non-quota errors. */
    }
    return http.StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      headers: response.headers,
      request: response.request,
      reasonPhrase: response.reasonPhrase,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      contentLength: bytes.length,
    );
  }
}

class _QuotaSession {
  const _QuotaSession(this.userId, this.epoch);

  final String userId;
  final int epoch;
}
