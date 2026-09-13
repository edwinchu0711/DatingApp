import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'app_session.dart';
import 'appwrite_jwt_provider.dart';
import 'ayue_v3_api_service.dart';

enum GoogleCalendarConnectionState {
  disconnected,
  connected,
  reauthRequired,
  unavailable,
}

class GoogleCalendarConnectionStatus {
  const GoogleCalendarConnectionStatus({
    required this.state,
    required this.connected,
    this.connectedAt,
    this.lastSyncedAt,
  });

  const GoogleCalendarConnectionStatus.disconnected()
    : state = GoogleCalendarConnectionState.disconnected,
      connected = false,
      connectedAt = null,
      lastSyncedAt = null;

  final GoogleCalendarConnectionState state;
  final bool connected;
  final DateTime? connectedAt;
  final DateTime? lastSyncedAt;

  factory GoogleCalendarConnectionStatus.fromJson(Map<String, dynamic> json) {
    final state = switch (json['state']?.toString()) {
      'connected' => GoogleCalendarConnectionState.connected,
      'reauth_required' => GoogleCalendarConnectionState.reauthRequired,
      'unavailable' => GoogleCalendarConnectionState.unavailable,
      _ => GoogleCalendarConnectionState.disconnected,
    };
    return GoogleCalendarConnectionStatus(
      state: state,
      connected: state == GoogleCalendarConnectionState.connected,
      connectedAt: DateTime.tryParse(json['connected_at']?.toString() ?? ''),
      lastSyncedAt: DateTime.tryParse(json['last_synced_at']?.toString() ?? ''),
    );
  }

  GoogleCalendarConnectionStatus copyWith({DateTime? lastSyncedAt}) {
    return GoogleCalendarConnectionStatus(
      state: state,
      connected: connected,
      connectedAt: connectedAt,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }
}

class GoogleCalendarEventsPage {
  const GoogleCalendarEventsPage({
    required this.events,
    required this.fetchedAt,
    required this.truncated,
  });

  final List<AyueCalendarEvent> events;
  final DateTime? fetchedAt;
  final bool truncated;
}

class GoogleCalendarApiException implements Exception {
  const GoogleCalendarApiException(this.code, {this.statusCode = 0});

  final String code;
  final int statusCode;

  String get displayMessage => switch (code) {
    'google_calendar_unavailable' => 'Google 日曆連線尚未開放。',
    'google_calendar_account_not_allowed' => '這個帳號尚未開放 Google 日曆連線。',
    'google_calendar_reauth_required' => 'Google 授權已失效，請重新授權。',
    'google_calendar_not_connected' => '尚未連接 Google 日曆。',
    'appwrite_jwt_required' ||
    'appwrite_authentication_failed' => '登入已失效，請重新登入。',
    'google_calendar_range_invalid' => '行事曆查詢區間無效。',
    _ => '無法連線 Google 日曆，請稍後再試。',
  };

  @override
  String toString() => displayMessage;
}

abstract interface class GoogleCalendarGateway {
  Future<GoogleCalendarConnectionStatus> getStatus();

  Future<Uri> beginAuthorization();

  Future<GoogleCalendarEventsPage> getEvents({
    required DateTime from,
    required DateTime to,
  });

  Future<void> disconnect();
}

class GoogleCalendarApiService implements GoogleCalendarGateway {
  static const String _productionBaseUrl = 'https://service.misproject.us.ci';

  GoogleCalendarApiService({
    String baseUrl = _productionBaseUrl,
    http.Client? client,
    Future<String> Function()? jwtProvider,
  }) : baseUrl = baseUrl.replaceFirst(RegExp(r'/$'), ''),
       _client = client ?? SessionHttpClient(),
       _ownsClient = client == null,
       _jwtProvider = jwtProvider ?? AppwriteJwtProvider.instance.getJwt;

  final String baseUrl;
  final http.Client _client;
  final bool _ownsClient;
  final Future<String> Function() _jwtProvider;

  @override
  Future<GoogleCalendarConnectionStatus> getStatus() async {
    final json = await _request('GET', '/status');
    return GoogleCalendarConnectionStatus.fromJson(json);
  }

  @override
  Future<Uri> beginAuthorization() async {
    final json = await _request('POST', '/authorize');
    final uri = Uri.tryParse(json['authorization_url']?.toString() ?? '');
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'accounts.google.com' ||
        uri.path != '/o/oauth2/v2/auth') {
      throw const GoogleCalendarApiException('google_oauth_url_invalid');
    }
    return uri;
  }

  @override
  Future<GoogleCalendarEventsPage> getEvents({
    required DateTime from,
    required DateTime to,
  }) async {
    final json = await _request(
      'GET',
      '/events',
      query: <String, String>{'from': _dateOnly(from), 'to': _dateOnly(to)},
    );
    final rows = json['events'];
    return GoogleCalendarEventsPage(
      events: rows is List
          ? rows
                .whereType<Map>()
                .map(
                  (row) => AyueCalendarEvent.fromJson(
                    Map<String, dynamic>.from(row),
                  ),
                )
                .where((event) => event.sourceType == 'google')
                .toList(growable: false)
          : const <AyueCalendarEvent>[],
      fetchedAt: DateTime.tryParse(json['fetched_at']?.toString() ?? ''),
      truncated: json['truncated'] == true,
    );
  }

  @override
  Future<void> disconnect() async {
    await _request('DELETE', '/connection');
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, String>? query,
  }) async {
    final jwt = await _jwtProvider().timeout(const Duration(seconds: 8));
    if (jwt.trim().isEmpty) {
      throw const GoogleCalendarApiException(
        'appwrite_jwt_required',
        statusCode: 401,
      );
    }
    final uri = Uri.parse(
      '$baseUrl/api/integrations/google-calendar$path',
    ).replace(queryParameters: query);
    final headers = <String, String>{
      'Accept': 'application/json',
      'Authorization': 'Bearer ${jwt.trim()}',
    };
    final response = switch (method) {
      'POST' =>
        await _client
            .post(uri, headers: headers)
            .timeout(const Duration(seconds: 12)),
      'DELETE' =>
        await _client
            .delete(uri, headers: headers)
            .timeout(const Duration(seconds: 12)),
      _ =>
        await _client
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 15)),
    };
    final json = _decode(response.bodyBytes);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = json['detail'];
      final code = detail is Map
          ? detail['code']?.toString()
          : json['code']?.toString();
      throw GoogleCalendarApiException(
        code?.isNotEmpty == true ? code! : 'google_calendar_request_failed',
        statusCode: response.statusCode,
      );
    }
    return json;
  }

  static Map<String, dynamic> _decode(List<int> bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  static String _dateOnly(DateTime value) {
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${twoDigits(value.month)}-${twoDigits(value.day)}';
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
