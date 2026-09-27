import 'dart:convert';

/// Resource validation only. Identity, normalization and reuse belong to server.
abstract final class PreferenceInput {
  static const maxCharacters = 500;
  static const maxSetItems = 64;
  static const maxSetBytes = 16384;

  static String? validate(String value) {
    if (value.trim().isEmpty) return '請輸入完整的偏好內容。';
    if (value.runes.length > maxCharacters) {
      return '每筆偏好最多 500 個 Unicode 字元；不會自動截短。';
    }
    return null;
  }

  static String? validateSet(List<String> prefers, List<String> avoids) {
    final all = [...prefers, ...avoids];
    if (all.isEmpty || all.length > maxSetItems) {
      return '完整集合需有 1–64 筆偏好，不能拆成多次提交。';
    }
    for (final text in all) {
      final error = validate(text);
      if (error != null) return error;
    }
    if (all.fold<int>(0, (n, text) => n + utf8.encode(text).length) >
        maxSetBytes) {
      return '完整集合超過 16 KiB，請自行檢視內容；不會自動截短或拆分。';
    }
    return null;
  }
}

String _text(Map<String, dynamic> data, String key) {
  final value = data[key];
  if (value is! String || value.isEmpty) throw FormatException('Missing $key');
  return value;
}

List<String> _texts(Map<String, dynamic> data, String key) {
  final value = data[key];
  if (value is! List || value.any((e) => e is! String || e.isEmpty)) {
    throw FormatException('Incomplete $key');
  }
  return List<String>.unmodifiable(value.cast<String>());
}

List<Map<String, dynamic>> _records(Map<String, dynamic> data, String key) {
  final value = data[key];
  if (value is! List || value.any((e) => e is! Map)) {
    throw FormatException('Missing $key');
  }
  return value.map((e) => Map<String, dynamic>.from(e as Map)).toList();
}

class PreferenceSourceItem {
  final String text;
  final String polarity;
  final String identityStatus;

  /// Opaque server reference, never constructed from text by the client.
  final String? key;

  const PreferenceSourceItem({
    required this.text,
    required this.polarity,
    required this.identityStatus,
    this.key,
  });
  bool get verified => identityStatus == 'verified_v2';
  bool get actionable => key != null && key!.isNotEmpty;

  factory PreferenceSourceItem.fromJson(Map<String, dynamic> data) {
    final polarity = _text(data, 'polarity');
    final identity = _text(data, 'identity_status');
    if (!{'PREFERS', 'AVOIDS'}.contains(polarity) ||
        !{'verified_v2', 'legacy_unconfirmed'}.contains(identity)) {
      throw const FormatException('Unverified preference source');
    }
    final key = data['key'];
    if (key != null && (key is! String || key.isEmpty)) {
      throw const FormatException('Invalid action reference');
    }
    return PreferenceSourceItem(
      text: _text(data, 'text'),
      polarity: polarity,
      identityStatus: identity,
      key: key as String?,
    );
  }
}

class PreferenceSource {
  final List<PreferenceSourceItem> items;
  final List<String> prefers;
  final List<String> avoids;
  final String receipt;
  final int revision;
  final bool confirmationRequired;
  final bool bootstrapEnabled;
  const PreferenceSource({
    required this.items,
    required this.prefers,
    required this.avoids,
    required this.receipt,
    required this.revision,
    required this.confirmationRequired,
    required this.bootstrapEnabled,
  });
  bool get empty => items.isEmpty;

  factory PreferenceSource.fromJson(Map<String, dynamic> data) {
    if (data['complete'] != true ||
        data['revision'] is! int ||
        (data['revision'] as int) < 0 ||
        data['bootstrap_enabled'] is! bool ||
        !{'current', 'confirmation_required'}.contains(data['status'])) {
      throw const FormatException('Incomplete preference inventory');
    }
    final items = _records(
      data,
      'items',
    ).map(PreferenceSourceItem.fromJson).toList();
    final prefers = _texts(data, 'prefers'), avoids = _texts(data, 'avoids');
    if (jsonEncode(
              items
                  .where((e) => e.polarity == 'PREFERS')
                  .map((e) => e.text)
                  .toList(),
            ) !=
            jsonEncode(prefers) ||
        jsonEncode(
              items
                  .where((e) => e.polarity == 'AVOIDS')
                  .map((e) => e.text)
                  .toList(),
            ) !=
            jsonEncode(avoids) ||
        items.any((e) => !e.verified) !=
            (data['status'] == 'confirmation_required')) {
      throw const FormatException('Conflicting preference inventory');
    }
    final keys = items.map((e) => e.key).whereType<String>().toList();
    if (keys.toSet().length != keys.length) {
      throw const FormatException('Ambiguous preference identity');
    }
    return PreferenceSource(
      items: List.unmodifiable(items),
      prefers: prefers,
      avoids: avoids,
      receipt: _text(data, 'source_token'),
      revision: data['revision'] as int,
      confirmationRequired: data['status'] == 'confirmation_required',
      bootstrapEnabled: data['bootstrap_enabled'] as bool,
    );
  }
}

class PreferencePreview {
  final String receipt;
  final String operationId;
  final String snapshotHash;
  final String planHash;
  final int revision;
  final DateTime expiresAt;
  final List<String> prefers;
  final List<String> avoids;
  final int retiredAssociations;
  const PreferencePreview({
    required this.receipt,
    required this.operationId,
    required this.snapshotHash,
    required this.planHash,
    required this.revision,
    required this.expiresAt,
    required this.prefers,
    required this.avoids,
    required this.retiredAssociations,
  });
  bool get expired => !expiresAt.isAfter(DateTime.now());

  factory PreferencePreview.fromJson(Map<String, dynamic> data, String owner) {
    if (data['owner'] != owner ||
        data['mode'] != 'complete_set' ||
        data['owner_revision'] is! int ||
        data['expires_at'] is! num ||
        !(data['expires_at'] as num).isFinite) {
      throw const FormatException('Unverified preference preview');
    }
    final items = _records(data, 'items');
    if (items.any((e) => !{'PREFERS', 'AVOIDS'}.contains(e['relation']))) {
      throw const FormatException('Invalid preview polarity');
    }
    return PreferencePreview(
      receipt: _text(data, 'preview_token'),
      operationId: _text(data, 'preview_id'),
      snapshotHash: _text(data, 'snapshot_hash'),
      planHash: _text(data, 'plan_hash'),
      revision: data['owner_revision'] as int,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        ((data['expires_at'] as num) * 1000).round(),
        isUtc: true,
      ),
      prefers: items
          .where((e) => e['relation'] == 'PREFERS')
          .map((e) => _text(e, 'semantic_text'))
          .toList(),
      avoids: items
          .where((e) => e['relation'] == 'AVOIDS')
          .map((e) => _text(e, 'semantic_text'))
          .toList(),
      retiredAssociations: _records(data, 'retire_edges').length,
    );
  }
}

class PreferenceConsent {
  final bool confirmItems,
      completeSet,
      reviewedPrefers,
      reviewedAvoids,
      retireLegacy;
  const PreferenceConsent({
    required this.confirmItems,
    required this.completeSet,
    required this.reviewedPrefers,
    required this.reviewedAvoids,
    required this.retireLegacy,
  });
  bool get complete =>
      confirmItems &&
      completeSet &&
      reviewedPrefers &&
      reviewedAvoids &&
      retireLegacy;
  Map<String, dynamic> toJson() => {
    'confirm_items': confirmItems,
    'complete_set': completeSet,
    'reviewed_prefers': reviewedPrefers,
    'reviewed_avoids': reviewedAvoids,
    'retire_legacy': retireLegacy,
  };
}

class PreferenceOperation {
  final String id, status;
  const PreferenceOperation(this.id, this.status);
  bool get committed => status == 'committed';
  bool get pending => status == 'reconciliation_required';
  factory PreferenceOperation.fromJson(
    Map<String, dynamic> data,
    String expectedId,
  ) {
    if (data['operation_id'] != expectedId ||
        !{
          'committed',
          'reconciliation_required',
          'aborted',
          'rolled_back',
        }.contains(data['status'])) {
      throw const FormatException('Unconfirmed preference operation');
    }
    return PreferenceOperation(expectedId, data['status'] as String);
  }
}
