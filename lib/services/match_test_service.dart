import 'dart:convert';

import 'package:http/http.dart' as http;

import 'app_session.dart';

bool isMatchTestAccountId(String? userId) {
  final id = userId?.trim() ?? '';
  return id == 'seed_user_01' ||
      id == 'seed_user_04' ||
      id.startsWith('match_test_');
}

class MatchTestAccount {
  final String userId;
  final String email;
  final String displayName;
  final String topic;
  final String currentContext;

  const MatchTestAccount({
    required this.userId,
    required this.email,
    required this.displayName,
    this.topic = '',
    this.currentContext = '',
  });

  factory MatchTestAccount.fromJson(Map<String, dynamic> json) {
    return MatchTestAccount(
      userId: json['user_id']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      displayName: json['display_name']?.toString() ?? '',
      topic: json['topic']?.toString() ?? '',
      currentContext: json['current_context']?.toString() ?? '',
    );
  }
}

class MatchTestProposal {
  final String matchId;
  final String status;
  final String statusLabel;
  final MatchTestAccount from;
  final MatchTestAccount to;
  final MatchTestAccount? waitingFor;

  const MatchTestProposal({
    required this.matchId,
    required this.status,
    required this.statusLabel,
    required this.from,
    required this.to,
    this.waitingFor,
  });

  factory MatchTestProposal.fromJson(Map<String, dynamic> json) {
    MatchTestAccount? optionalAccount(Object? value) {
      return value is Map<String, dynamic>
          ? MatchTestAccount.fromJson(value)
          : null;
    }

    return MatchTestProposal(
      matchId: json['match_id']?.toString() ?? '',
      status: json['status']?.toString() ?? '',
      statusLabel: json['status_label']?.toString() ?? '狀態待確認',
      from:
          optionalAccount(json['from']) ??
          const MatchTestAccount(userId: '', email: '', displayName: ''),
      to:
          optionalAccount(json['to']) ??
          const MatchTestAccount(userId: '', email: '', displayName: ''),
      waitingFor: optionalAccount(json['waiting_for']),
    );
  }
}

class MatchTestOverview {
  final String sharedPassword;
  final List<MatchTestAccount> accounts;
  final List<MatchTestProposal> proposals;

  const MatchTestOverview({
    required this.sharedPassword,
    required this.accounts,
    required this.proposals,
  });

  factory MatchTestOverview.fromJson(Map<String, dynamic> json) {
    return MatchTestOverview(
      sharedPassword: json['shared_password']?.toString() ?? '',
      accounts: (json['accounts'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MatchTestAccount.fromJson)
          .where((account) => account.userId.isNotEmpty)
          .toList(),
      proposals: (json['proposals'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MatchTestProposal.fromJson)
          .where((proposal) => proposal.matchId.isNotEmpty)
          .toList(),
    );
  }
}

class MatchTestService {
  static const String _defaultBaseUrl = 'https://service.misproject.us.ci';
  final String baseUrl;
  final http.Client _client;

  MatchTestService({String? baseUrl, http.Client? client})
    : baseUrl = (baseUrl ?? _defaultBaseUrl).replaceFirst(RegExp(r'/$'), ''),
      _client = client ?? SessionHttpClient();

  Future<MatchTestOverview> getOverview(String userId) async {
    try {
      final uri = Uri.parse(
        '$baseUrl/api/demo/match-test',
      ).replace(queryParameters: {'user_id': userId});
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));
      final body = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError(body['detail']?.toString() ?? '無法讀取配對測試資料');
      }
      return MatchTestOverview.fromJson(body);
    } catch (error) {
      throw StateError('目前無法讀取配對測試資料：$error');
    }
  }

  void dispose() => _client.close();
}
