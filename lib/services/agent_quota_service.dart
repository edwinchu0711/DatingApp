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
  AgentQuotaService({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;
  final http.Client Function() _clientFactory;
  static final instance = AgentQuotaService();
  final ValueNotifier<int> revision = ValueNotifier(0);
  bool _warningOpen = false;

  Future<Map<String, String>> headers() async => {
    'Authorization': 'Bearer ${await AppwriteJwtProvider.instance.getJwt()}',
    'Content-Type': 'application/json',
    'Cache-Control': 'no-cache',
  };

  Future<Map<String, dynamic>> load() => _request('');
  Future<Map<String, dynamic>> redeem(String code) =>
      _request('/redeem', code: code);
  Future<void> syncUserName() async {
    await _request('/sync-name', body: const <String, dynamic>{});
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String? code,
    Map<String, dynamic>? body,
  }) async {
    final epoch = AppSession.instance.epoch;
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
      if (epoch != AppSession.instance.epoch) throw StateError('登入狀態已變更');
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

  void changed() => revision.value++;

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
