import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_session.dart';
import 'appwrite_jwt_provider.dart';

Map<String, dynamic> statusMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

/// Only fixed reads are accepted in status mode. A send request must not be
/// answered with a previous message's receipt.
String? operationalStatusQuery(String text) {
  final value = text.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？、]'), '');
  if (const {
    '剩餘額度',
    '我的額度',
    '查額度',
    '查詢額度',
    '我還剩多少額度',
    '還有多少額度',
    '額度還有多少',
    '額度剩多少',
    '我現在額度還剩多少',
    '什麼時候恢復',
    '額度什麼時候恢復',
    '語音和配對共用嗎',
    'quota',
    'remainingquota',
    'checkquota',
    'whatismyremainingquota',
  }.contains(value)) {
    return 'quota';
  }
  if (const {
    '冷卻',
    '冷卻還有多久',
    '還要等多久',
    '幾點可以再傳',
    '可以傳了嗎',
    '現在可以傳了嗎',
    '剛剛有送出嗎',
    '剛剛那則有送出嗎',
    '剛才有送出嗎',
    '查詢傳送狀態',
    '傳送結果',
    'cooldown',
    'deliverystatus',
    'diditsend',
    'howlongisthecooldown',
  }.contains(value)) {
    return 'chat';
  }
  return null;
}

class AgentQuotaSnapshot {
  final Map<String, dynamic> data;
  AgentQuotaSnapshot(Map<String, dynamic> value)
    : data = Map.unmodifiable(value);
  bool get known => data['state'] == 'available';
  bool get unlimited => data['unlimited'] == true;
  bool get exhausted => known && !unlimited && data['exhausted'] == true;
  double get percent =>
      (data['remaining_percent'] as num? ?? 0).toDouble().clamp(0, 100);
  bool get low => known && !unlimited && !exhausted && percent < 10;
  DateTime? get serverTime => DateTime.tryParse('${data['server_time'] ?? ''}');
  String get message {
    if (!known) return '暫時無法確認 Agent 額度，請稍後再查。';
    if (unlimited) return '你的 Agent 共用額度為無限；配對、悄悄話與語音共用同一份額度。';
    final amount = percent > 0 && percent < 1
        ? '不到 1%'
        : '${percent.toStringAsFixed(0)}%';
    return '${exhausted ? 'Agent 共用額度已用完' : 'Agent 共用額度還剩 $amount'}。下次更新是台灣時間午夜十二點。';
  }
}

class VoiceCooldown {
  final Map<String, dynamic> data;
  final Stopwatch _elapsed = Stopwatch()..start();
  VoiceCooldown(Map<String, dynamic> value) : data = Map.unmodifiable(value);
  bool get known =>
      (data['state'] == 'clear' && serverTime != null) ||
      (data['state'] == 'active' && until != null && serverTime != null);
  bool get active => known && data['state'] == 'active';
  DateTime? get until => DateTime.tryParse('${data['until'] ?? ''}')?.toUtc();
  DateTime? get serverTime =>
      DateTime.tryParse('${data['server_time'] ?? ''}')?.toUtc();
  int get remainingSeconds => !active
      ? 0
      : math.max(
          0,
          ((until!.difference(serverTime!).inMilliseconds -
                      _elapsed.elapsedMilliseconds) /
                  1000)
              .ceil(),
        );
  String get summary {
    if (!known) return '暫時無法確認冷卻狀態。';
    if (!active) return '目前沒有生效中的冷卻；再次傳送仍需通過安全檢查。';
    final seconds = remainingSeconds;
    if (seconds == 0) return '倒數已結束，正在確認後端是否解除冷卻。';
    final time = until!.add(const Duration(hours: 8));
    final clock =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    return '冷卻還剩 ${seconds ~/ 60} 分 ${seconds % 60} 秒，預計台灣時間 $clock 可再嘗試。';
  }
}

class ChatSendOutcome {
  final String delivery;
  final String message;
  final String? errorCode;
  final VoiceCooldown cooldown;
  final String senderMessage;
  final bool riskAvailable;
  final String contactId;
  const ChatSendOutcome({
    required this.delivery,
    required this.message,
    required this.cooldown,
    this.errorCode,
    this.senderMessage = '',
    this.riskAvailable = false,
    this.contactId = '',
  });
  bool get sent => delivery == 'delivered';
  Map<String, dynamic> get data => {
    'delivery': {
      'state': delivery,
      'sender_message': senderMessage,
      'risk_available': riskAvailable,
      'checked_at': DateTime.now().toUtc().toIso8601String(),
    },
    'cooldown': cooldown.data,
    if (contactId.isNotEmpty) 'local_contact_id': contactId,
  };
}

class VoiceStatusApi {
  VoiceStatusApi({http.Client? client, Future<String> Function()? jwtProvider})
    : _client = client ?? http.Client(),
      _jwtProvider = jwtProvider ?? AppwriteJwtProvider.instance.getJwt;
  static final instance = VoiceStatusApi();
  final http.Client _client;
  final Future<String> Function() _jwtProvider;
  final Map<String, Future<AgentQuotaSnapshot>> _quotaReads = {};

  Future<Map<String, dynamic>> _read(
    String path,
    Map<String, String> query,
  ) async {
    final epoch = AppSession.instance.epoch;
    final token = await _jwtProvider();
    if (epoch != AppSession.instance.epoch) throw StateError('登入狀態已變更');
    final response = await _client
        .get(
          Uri.https(
            'service.misproject.us.ci',
            '/api/app-voice/status/$path',
            query,
          ),
          headers: {
            'Authorization': 'Bearer $token',
            'Cache-Control': 'no-cache',
          },
        )
        .timeout(const Duration(seconds: 10));
    if (epoch != AppSession.instance.epoch) throw StateError('登入狀態已變更');
    final body = statusMap(jsonDecode(utf8.decode(response.bodyBytes)));
    if (response.statusCode != 200) {
      final detail = statusMap(body['detail']);
      return {
        'success': false,
        'error_code': detail['code'] ?? 'status_unavailable',
        'message': detail['message'] ?? '暫時無法查詢狀態。',
        'data': <String, dynamic>{},
      };
    }
    return body;
  }

  Future<AgentQuotaSnapshot> quota(String owner) =>
      _quotaReads.putIfAbsent(owner, () async {
        try {
          final result = await _read('quota', {});
          return AgentQuotaSnapshot(
            statusMap(statusMap(result['data'])['quota']),
          );
        } catch (_) {
          return AgentQuotaSnapshot(const {'state': 'unknown'});
        } finally {
          _quotaReads.remove(owner);
        }
      });

  Future<Map<String, dynamic>> chat(
    String contactId, {
    String attemptId = '',
  }) async {
    try {
      return await _read('chat', {
        'contact_id': contactId,
        if (attemptId.isNotEmpty) 'client_message_id': attemptId,
      });
    } catch (_) {
      return {
        'success': false,
        'error_code': 'risk_unavailable',
        'message': '暫時無法確認冷卻或傳送結果。',
        'data': {
          'cooldown': {'state': 'unknown'},
          if (attemptId.isNotEmpty) 'delivery': {'state': 'unknown'},
        },
      };
    }
  }
}

class VoiceQuotaWarningStore {
  Future<bool> claim(String owner, AgentQuotaSnapshot snapshot) async {
    if (!snapshot.low || snapshot.serverTime == null) return false;
    final day = snapshot.serverTime!
        .toUtc()
        .add(const Duration(hours: 8))
        .toIso8601String()
        .substring(0, 10);
    final prefs = await SharedPreferences.getInstance();
    final key = 'voice_quota_warning_$owner';
    if (prefs.getString(key) == day) return false;
    await prefs.setString(key, day);
    return true;
  }
}
