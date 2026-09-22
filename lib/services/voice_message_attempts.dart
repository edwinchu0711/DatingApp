import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'voice_operational_status.dart';

/// Private device-local unsent drafts and stable identifiers, scoped to owner.
class VoiceMessageAttempts {
  static final instance = VoiceMessageAttempts();
  String _key(String owner, String contact) =>
      'voice_attempt_${Uri.encodeComponent(owner)}:${Uri.encodeComponent(contact)}';

  Future<Map<String, dynamic>> last(String owner, String contact) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      return statusMap(
        jsonDecode(prefs.getString(_key(owner, contact)) ?? '{}'),
      );
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, dynamic>> prepare(
    String owner,
    String contact,
    String text,
  ) async {
    final previous = await last(owner, contact);
    // Ambiguous attempts must be reconciled; a spoken retry must not mint a new ID.
    if (previous['text'] == text && previous['state'] == 'unknown') {
      return previous;
    }
    final random = Random.secure();
    final nonce = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final attempt = <String, dynamic>{
      'id': 'voice-$nonce',
      'text': text,
      'state': 'not_sent',
      'contact': contact,
    };
    await save(owner, contact, attempt);
    return attempt;
  }

  Future<void> save(
    String owner,
    String contact,
    Map<String, dynamic> attempt,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(owner, contact), jsonEncode(attempt));
    await prefs.setString(
      'voice_recent_contact_${Uri.encodeComponent(owner)}',
      contact,
    );
  }

  Future<String?> lastContact(String owner) async =>
      (await SharedPreferences.getInstance()).getString(
        'voice_recent_contact_${Uri.encodeComponent(owner)}',
      );

  Future<Map<String, dynamic>> readStatus(
    String owner,
    String contact,
    VoiceStatusApi api,
  ) async {
    final attempt = await last(owner, contact);
    final notSent = attempt['state'] == 'not_sent';
    final result = await api.chat(
      contact,
      attemptId: notSent ? '' : attempt['id']?.toString() ?? '',
    );
    if (!notSent) return result;
    return {
      ...result,
      'message': '剛剛的訊息尚未送出，草稿已保留。${result['message'] ?? ''}',
      'data': {
        ...statusMap(result['data']),
        'delivery': {'state': 'not_sent', 'risk_available': false},
      },
    };
  }

  Future<void> clearOwner(String owner) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = 'voice_attempt_${Uri.encodeComponent(owner)}:';
    for (final key in prefs.getKeys().where((key) => key.startsWith(prefix))) {
      await prefs.remove(key);
    }
    await prefs.remove('voice_recent_contact_${Uri.encodeComponent(owner)}');
  }
}
