import 'app_session.dart';
import 'match_hub_cards.dart';
import 'appwrite_jwt_provider.dart';
import 'device_location_service.dart';
import 'memory_cache_events.dart';
import 'preference_lifecycle_models.dart';
import 'ai_room_repository.dart';
import 'cache/app_cache.dart';
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

const _publicStreamEventTypes = <String>{
  'run_started',
  'stage',
  'tool_started',
  'tool_finished',
  'token',
  'final',
  'error',
};

class AyueV3ApiException implements Exception {
  final String message;
  final int? statusCode;
  final String? currentStatus;
  final int? currentRevision;
  final String? code;
  final bool retryable;

  const AyueV3ApiException(
    this.message, {
    this.statusCode,
    this.currentStatus,
    this.currentRevision,
    this.code,
    this.retryable = false,
  });

  bool get isStaleMatchDecision => statusCode == 409;

  @override
  String toString() => message;
}

class AyueV3StreamEvent {
  final String type;
  final String? agentRunId;
  final String? text;
  final String? outcome;
  final String? reply;
  final AyueV3FinalResponse? response;

  const AyueV3StreamEvent({
    required this.type,
    this.agentRunId,
    this.text,
    this.outcome,
    this.reply,
    this.response,
  });

  bool get isTerminal => type == 'final' || type == 'error';

  factory AyueV3StreamEvent.fromJson(Map<String, dynamic> json) {
    final type = json['type']?.toString() ?? '';
    if (!_publicStreamEventTypes.contains(type)) {
      throw const FormatException('Unsupported Ayue stream event.');
    }
    final rawResponse = json['response'];
    return AyueV3StreamEvent(
      type: type,
      agentRunId: json['agent_run_id']?.toString(),
      text: json['text']?.toString(),
      outcome: json['outcome']?.toString(),
      reply: json['reply']?.toString(),
      response: rawResponse is Map
          ? AyueV3FinalResponse.fromJson(Map<String, dynamic>.from(rawResponse))
          : null,
    );
  }
}

class AyueV3FinalResponse {
  final String reply;
  final List<String> messages;
  final List<Map<String, dynamic>> presentationBlocks;
  final List<Map<String, dynamic>> placeCards;
  final List<Map<String, dynamic>> sources;
  final Map<String, dynamic>? mediatorCard;
  final String assessmentState;
  final String assessmentKind;
  final int? assessmentRevision;
  final bool contextConfirmationNeeded;
  final bool profileUpdatePending;
  final String? profileProcessRunKey;
  final bool calendarStateChanged;
  final bool matchStateChanged;
  final String matchReadinessState;
  final num? matchReadinessScore;
  final String agentVersion;
  final List<Map<String, dynamic>> interactionBlocksV1;
  final Map<String, dynamic>? relationshipMemoryEntry;
  final AyueChatChoice? choicePrompt;
  final AyueChatChoice? choiceResolution;

  const AyueV3FinalResponse({
    required this.reply,
    required this.messages,
    required this.presentationBlocks,
    required this.placeCards,
    required this.sources,
    required this.mediatorCard,
    required this.assessmentState,
    required this.assessmentKind,
    required this.assessmentRevision,
    required this.contextConfirmationNeeded,
    required this.profileUpdatePending,
    required this.profileProcessRunKey,
    required this.calendarStateChanged,
    required this.matchStateChanged,
    required this.matchReadinessState,
    required this.matchReadinessScore,
    required this.agentVersion,
    this.interactionBlocksV1 = const <Map<String, dynamic>>[],
    this.relationshipMemoryEntry,
    this.choicePrompt,
    this.choiceResolution,
  });

  factory AyueV3FinalResponse.scripted(String reply) {
    return AyueV3FinalResponse(
      reply: reply,
      messages: <String>[reply],
      presentationBlocks: const <Map<String, dynamic>>[],
      placeCards: const <Map<String, dynamic>>[],
      sources: const <Map<String, dynamic>>[],
      mediatorCard: null,
      assessmentState: '',
      assessmentKind: '',
      assessmentRevision: null,
      contextConfirmationNeeded: false,
      profileUpdatePending: false,
      profileProcessRunKey: null,
      calendarStateChanged: false,
      matchStateChanged: false,
      matchReadinessState: '',
      matchReadinessScore: null,
      agentVersion: 'whisper-script',
      interactionBlocksV1: const <Map<String, dynamic>>[],
      relationshipMemoryEntry: null,
      choicePrompt: null,
      choiceResolution: null,
    );
  }

  factory AyueV3FinalResponse.fromJson(Map<String, dynamic> json) {
    final parsedMessages = _stringList(json['messages']);
    final reply = json['reply']?.toString() ?? '';
    return AyueV3FinalResponse(
      reply: reply,
      messages: parsedMessages.isEmpty && reply.isNotEmpty
          ? <String>[reply]
          : parsedMessages,
      presentationBlocks: _mapList(json['presentation_blocks']),
      placeCards: _mapList(json['place_cards']),
      sources: _mapList(json['sources']),
      mediatorCard: json['mediator_card'] is Map
          ? Map<String, dynamic>.from(json['mediator_card'] as Map)
          : null,
      assessmentState: json['assessment_state']?.toString() ?? '',
      assessmentKind: json['assessment_kind']?.toString() ?? '',
      assessmentRevision: _nullableInt(json['assessment_revision']),
      contextConfirmationNeeded: json['context_confirmation_needed'] == true,
      profileUpdatePending: json['profile_update_pending'] == true,
      profileProcessRunKey: json['profile_process_run_key']?.toString(),
      calendarStateChanged: json['calendar_state_changed'] == true,
      matchStateChanged: json['match_state_changed'] == true,
      matchReadinessState: json['match_readiness_state']?.toString() ?? '',
      matchReadinessScore: json['match_readiness_score'] is num
          ? json['match_readiness_score'] as num
          : null,
      agentVersion: json['agent_version']?.toString() ?? '',
      interactionBlocksV1: _mapList(json['interaction_blocks_v1']),
      relationshipMemoryEntry: json['relationship_memory_entry'] is Map
          ? Map<String, dynamic>.from(json['relationship_memory_entry'] as Map)
          : null,
      choicePrompt: AyueChatChoice.tryParse(json['choice_prompt']),
      choiceResolution: AyueChatChoice.tryParse(json['choice_resolution']),
    );
  }
}

class AyueChatChoice {
  final String id;
  final String state;
  final String? selected;
  final double expiresAt;
  final String confirmLabel;
  final String cancelLabel;
  final bool hubOnly;
  final Map<String, String>? display;

  const AyueChatChoice({
    required this.id,
    required this.state,
    required this.selected,
    required this.expiresAt,
    this.confirmLabel = '確認',
    this.cancelLabel = '取消',
    this.hubOnly = false,
    this.display,
  });

  bool get isExpired =>
      state == 'expired' ||
      (state == 'pending' &&
          expiresAt > 0 &&
          expiresAt <= DateTime.now().millisecondsSinceEpoch / 1000);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'state': isExpired ? 'expired' : state,
    'selected': selected,
    'expires_at': expiresAt,
    if (confirmLabel != '確認') 'confirm_label': confirmLabel,
    if (cancelLabel != '取消') 'cancel_label': cancelLabel,
    if (hubOnly) 'hub_only': true,
    if (display != null) 'display': display,
  };

  static String _label(Object? value, String fallback) {
    if (value is! String) return fallback;
    final label = value.trim();
    return label.isNotEmpty && label.length <= 24 ? label : fallback;
  }

  static AyueChatChoice? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final id = json['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;
    final expires = json['expires_at'];
    final confirmLabel = _label(json['confirm_label'], '確認');
    final rawDisplay = json['display'];
    final display = rawDisplay is Map
        ? <String, String>{
            for (final key in const <String>['title', 'summary', 'consequence'])
              if (rawDisplay[key]?.toString().trim().isNotEmpty == true)
                key: rawDisplay[key].toString().trim(),
          }
        : null;
    return AyueChatChoice(
      id: id,
      state: json['state']?.toString() ?? 'failed',
      selected: json['selected']?.toString(),
      confirmLabel: confirmLabel,
      cancelLabel: _label(json['cancel_label'], '取消'),
      hubOnly:
          json['hub_only'] == true ||
          <String>['接受', '撤回', '放棄'].any(confirmLabel.contains),
      display: display == null || display.isEmpty ? null : display,
      expiresAt: expires is num
          ? expires.toDouble()
          : double.tryParse(expires?.toString() ?? '') ?? 0,
    );
  }
}

/// Result of ensuring the account-scoped Public Ayue introduction.
///
/// The server owns the copy and its durable message identity. A missing or
/// malformed message is represented as null so an older server can still be
/// read without the client inventing a duplicate local bubble.
class AyuePublicOnboardingResult {
  final int version;
  final bool created;
  final Map<String, dynamic>? message;

  const AyuePublicOnboardingResult({
    required this.version,
    required this.created,
    this.message,
  });

  factory AyuePublicOnboardingResult.fromJson(Map<String, dynamic> json) {
    final rawMessage = json['message'];
    return AyuePublicOnboardingResult(
      version: _nullableInt(json['version']) ?? 0,
      created: json['created'] == true,
      message: rawMessage is Map ? Map<String, dynamic>.from(rawMessage) : null,
    );
  }

  String get messageId {
    final raw = message;
    if (raw == null) return '';
    for (final value in [raw['message_id'], raw['_id'], raw['id']]) {
      final id = value?.toString().trim() ?? '';
      if (id.isNotEmpty) return id;
    }
    return '';
  }
}

class AyuePublicConversationState {
  final List<Map<String, dynamic>> messages;
  final String assessmentState;
  final String assessmentKind;
  final int? assessmentRevision;
  final bool hasMore;

  const AyuePublicConversationState({
    required this.messages,
    required this.assessmentState,
    required this.assessmentKind,
    required this.assessmentRevision,
    this.hasMore = false,
  });

  factory AyuePublicConversationState.fromJson(Map<String, dynamic> json) {
    return AyuePublicConversationState(
      messages: _mapList(json['messages']),
      assessmentState: json['assessment_state']?.toString() ?? '',
      assessmentKind: json['assessment_kind']?.toString() ?? '',
      assessmentRevision: _nullableInt(json['assessment_revision']),
      hasMore: json['has_more'] == true,
    );
  }
}

class AyueRecentContextState {
  final String currentContext;
  final int revision;
  final String processState;
  final String? outcome;

  const AyueRecentContextState({
    required this.currentContext,
    required this.revision,
    required this.processState,
    this.outcome,
  });

  bool get isTerminal => const {
    'completed',
    'timeout',
    'superseded',
    'unavailable',
  }.contains(processState);

  factory AyueRecentContextState.fromJson(Map<String, dynamic> json) {
    final process = json['process'];
    final processMap = process is Map
        ? Map<String, dynamic>.from(process)
        : const <String, dynamic>{};
    return AyueRecentContextState(
      currentContext: json['current_context']?.toString() ?? '',
      revision: _nullableInt(json['revision']) ?? 0,
      processState: processMap['state']?.toString() ?? '',
      outcome: processMap['outcome']?.toString(),
    );
  }
}

class AyueProfileMemory {
  final String key;
  final String label;
  final String stance;
  final String category;
  final String? identityStatus;
  final String? embeddingStatus;

  const AyueProfileMemory({
    required this.key,
    required this.label,
    required this.stance,
    required this.category,
    this.identityStatus,
    this.embeddingStatus,
  });

  factory AyueProfileMemory.fromJson(Map<String, dynamic> json) {
    return AyueProfileMemory(
      key: json['key']?.toString() ?? '',
      label: (json['semantic_text'] ?? json['label'])?.toString() ?? '',
      stance: json['stance']?.toString() ?? '',
      category: json['category']?.toString() ?? '',
      identityStatus: json['fidelity_status']?.toString(),
      embeddingStatus: json['embedding_status']?.toString(),
    );
  }
}

class AyueRelationshipFacet {
  final String facetId;
  final String text;
  final double updatedAt;

  const AyueRelationshipFacet({
    required this.facetId,
    required this.text,
    required this.updatedAt,
  });

  factory AyueRelationshipFacet.fromJson(Map<String, dynamic> json) {
    return AyueRelationshipFacet(
      facetId: json['facet_id']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      updatedAt: (json['updated_at'] as num?)?.toDouble() ?? 0,
    );
  }
}

class AyueRelationshipMemory {
  final String memoryId;
  final String otherUserId;
  final String otherDisplayName;
  final String topic;
  final String statement;
  final int schemaVersion;
  final List<AyueRelationshipFacet> facets;
  final int version;
  final double updatedAt;

  const AyueRelationshipMemory({
    required this.memoryId,
    required this.otherUserId,
    required this.otherDisplayName,
    required this.topic,
    required this.statement,
    required this.schemaVersion,
    required this.facets,
    required this.version,
    required this.updatedAt,
  });

  factory AyueRelationshipMemory.fromJson(Map<String, dynamic> json) {
    return AyueRelationshipMemory(
      memoryId: json['memory_id']?.toString() ?? '',
      otherUserId: json['other_user_id']?.toString() ?? '',
      otherDisplayName: json['other_display_name']?.toString() ?? '對方',
      topic: json['topic']?.toString() ?? '',
      statement: json['statement']?.toString() ?? '',
      schemaVersion: _nullableInt(json['schema_version']) ?? 1,
      facets: _mapList(json['facets'])
          .map(AyueRelationshipFacet.fromJson)
          .where((facet) => facet.facetId.isNotEmpty && facet.text.isNotEmpty)
          .toList(growable: false),
      version: _nullableInt(json['version']) ?? 1,
      updatedAt: (json['updated_at'] as num?)?.toDouble() ?? 0,
    );
  }
}

class AyueProfileLocation {
  final String city;
  final String district;
  final String displayName;

  const AyueProfileLocation({
    required this.city,
    required this.district,
    required this.displayName,
  });

  factory AyueProfileLocation.fromJson(Map<String, dynamic> json) {
    return AyueProfileLocation(
      city: json['city']?.toString() ?? '',
      district: json['district']?.toString() ?? '',
      displayName: json['display_name']?.toString() ?? '',
    );
  }
}

class AyueNdjsonDecoder {
  final List<int> _pending = <int>[];
  bool _closed = false;
  bool _terminalSeen = false;

  List<AyueV3StreamEvent> add(List<int> chunk) {
    if (_closed) throw StateError('The NDJSON decoder is already closed.');
    _pending.addAll(chunk);
    return _drain(complete: false);
  }

  List<AyueV3StreamEvent> close() {
    if (_closed) return const [];
    _closed = true;
    final events = _drain(complete: true);
    if (!_terminalSeen) {
      throw const FormatException(
        'Ayue stream ended without a terminal event.',
      );
    }
    return events;
  }

  List<AyueV3StreamEvent> _drain({required bool complete}) {
    final events = <AyueV3StreamEvent>[];
    while (true) {
      final newline = _pending.indexOf(10);
      if (newline < 0) break;
      final line = _pending.sublist(0, newline);
      _pending.removeRange(0, newline + 1);
      final event = _decodeLine(line);
      if (event != null) events.add(event);
    }
    if (complete && _pending.isNotEmpty) {
      final event = _decodeLine(List<int>.from(_pending));
      _pending.clear();
      if (event != null) events.add(event);
    }
    return events;
  }

  AyueV3StreamEvent? _decodeLine(List<int> bytes) {
    final line = utf8.decode(bytes).trim();
    if (line.isEmpty) return null;
    if (_terminalSeen) {
      throw const FormatException('Ayue stream emitted data after terminal.');
    }
    final decoded = jsonDecode(line);
    if (decoded is! Map) {
      throw const FormatException('Ayue stream event must be an object.');
    }
    final event = AyueV3StreamEvent.fromJson(
      Map<String, dynamic>.from(decoded),
    );
    if (event.isTerminal) _terminalSeen = true;
    return event;
  }
}

class AyueMatchSearchState {
  final String status;
  final String step;
  final int progress;
  final bool cancellable;

  const AyueMatchSearchState({
    required this.status,
    required this.step,
    required this.progress,
    required this.cancellable,
  });

  bool get isRunning => status == 'queued' || status == 'running';

  factory AyueMatchSearchState.fromJson(Map<String, dynamic> json) {
    return AyueMatchSearchState(
      status: json['status']?.toString() ?? 'idle',
      step: json['step']?.toString() ?? '',
      progress:
          _nullableInt(json['progress']) ??
          _nullableInt(json['progress_percent']) ??
          0,
      cancellable: json['cancellable'] == true,
    );
  }
}

class AyueMatchStatus {
  final AyueMatchSearchState search;
  final Map<String, dynamic>? activeProposalCard;
  final Map<String, dynamic>? relationshipProposal;
  final Map<String, dynamic>? eventInvitation;
  final String hubRoomId;
  final bool? matchHubV1Enabled;
  final int pendingActionCount;
  final int waitingOtherCount;
  final List<Map<String, dynamic>> hubCards;
  final Map<String, dynamic> dailyQuota;
  final Map<String, dynamic> statusSnapshot;

  const AyueMatchStatus({
    required this.search,
    this.activeProposalCard,
    this.relationshipProposal,
    this.eventInvitation,
    this.hubRoomId = '',
    this.matchHubV1Enabled,
    this.pendingActionCount = 0,
    this.waitingOtherCount = 0,
    this.hubCards = const [],
    this.dailyQuota = const {},
    required this.statusSnapshot,
  });

  factory AyueMatchStatus.fromJson(Map<String, dynamic> json) {
    final rawSearch = json['search'] ?? json['match_search'];
    final active = json['active_proposals'];
    final activeMap = active is Map
        ? Map<String, dynamic>.from(active)
        : const <String, dynamic>{};
    final featureFlags = json['feature_flags'];
    final explicitHubFlag =
        featureFlags is Map && featureFlags.containsKey('match_hub_v1')
        ? featureFlags['match_hub_v1'] == true
        : null;
    final hubRoomId = json['hub_room_id']?.toString() ?? '';
    Map<String, dynamic>? proposal(Object? raw) =>
        raw is Map ? Map<String, dynamic>.from(raw) : null;
    return AyueMatchStatus(
      search: AyueMatchSearchState.fromJson(
        rawSearch is Map ? Map<String, dynamic>.from(rawSearch) : const {},
      ),
      activeProposalCard: json['active_proposal_card'] is Map
          ? Map<String, dynamic>.from(json['active_proposal_card'] as Map)
          : null,
      relationshipProposal: proposal(activeMap['relationship_match']),
      eventInvitation: proposal(activeMap['event_invitation']),
      hubRoomId: hubRoomId,
      matchHubV1Enabled:
          explicitHubFlag ??
          (json.containsKey('hub_room_id')
              ? hubRoomId.trim().isNotEmpty
              : null),
      pendingActionCount: _nullableInt(json['pending_action_count']) ?? 0,
      waitingOtherCount: _nullableInt(json['waiting_other_count']) ?? 0,
      hubCards: _mapList(json['hub_cards']),
      dailyQuota: json['daily_quota'] is Map
          ? Map<String, dynamic>.from(json['daily_quota'] as Map)
          : const {},
      statusSnapshot: json['status_snapshot'] is Map
          ? Map<String, dynamic>.from(json['status_snapshot'] as Map)
          : const {},
    );
  }
}

class AyueMatchProposalProjection {
  const AyueMatchProposalProjection._();

  static Map<String, dynamic>? proposalFrom(Map<String, dynamic> metadata) {
    final matches = metadata['matches'];
    if (matches is! List || matches.isEmpty || matches.first is! Map) {
      return null;
    }
    return Map<String, dynamic>.from(matches.first as Map);
  }

  static String matchId(Map<String, dynamic> metadata) {
    final direct = metadata['match_id']?.toString().trim() ?? '';
    if (direct.isNotEmpty) return direct;
    return proposalFrom(metadata)?['match_id']?.toString().trim() ?? '';
  }

  static String? namespaceOf(Map<String, dynamic> metadata) {
    for (final value in [
      metadata['proposal_namespace'],
      proposalFrom(metadata)?['proposal_namespace'],
    ]) {
      if (value is String &&
          const {
            'relationship_match',
            'event_invitation',
          }.contains(value.trim())) {
        return value.trim();
      }
    }
    return null;
  }

  static Map<String, dynamic>? eventFrom(Map<String, dynamic> metadata) {
    final raw = metadata['event'] ?? proposalFrom(metadata)?['event'];
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  static bool isEventInvitation(Map<String, dynamic> metadata) {
    final namespace = namespaceOf(metadata);
    return namespace == 'event_invitation' ||
        (namespace == null && eventFrom(metadata) != null);
  }

  static String statusOf(Map<String, dynamic> metadata) {
    final proposal = proposalFrom(metadata);
    return (metadata['canonical_status'] ??
                metadata['status'] ??
                proposal?['canonical_status'] ??
                proposal?['status'])
            ?.toString() ??
        '';
  }

  static String sourceRoomIdOf(Map<String, dynamic> metadata) {
    final proposal = proposalFrom(metadata);
    return (metadata['source_room_id'] ?? proposal?['source_room_id'])
            ?.toString() ??
        '';
  }

  static String sourceSummaryOf(Map<String, dynamic> metadata) {
    final proposal = proposalFrom(metadata);
    return (metadata['source_summary'] ?? proposal?['source_summary'])
            ?.toString() ??
        '';
  }

  static String focusMatchIdOf(Map<String, dynamic> metadata) {
    return metadata['focus_match_id']?.toString().trim().isNotEmpty == true
        ? metadata['focus_match_id'].toString().trim()
        : matchId(metadata);
  }

  static List<String> declineReasons(Map<String, dynamic> metadata) {
    final proposal = proposalFrom(metadata);
    List<String> strings(List values) => values
        .whereType<String>()
        .where((value) => value.trim().isNotEmpty)
        .toSet()
        .toList();
    for (final raw in [
      metadata['decline_reason_options'],
      proposal?['decline_reason_options'],
    ]) {
      // An explicitly empty canonical list must not revive stale legacy tags.
      if (raw is List) return strings(raw);
    }
    for (final raw in [
      metadata['distinctive_tags'],
      proposal?['distinctive_tags'],
    ]) {
      if (raw is List && strings(raw).isNotEmpty) return strings(raw);
    }
    for (final raw in [
      metadata['other_context'],
      proposal?['current_context'],
      proposal?['contrast_label'],
    ]) {
      if (raw is String && raw.trim().isNotEmpty) return [raw];
    }
    return const [];
  }

  static String reason(
    Map<String, dynamic> metadata, {
    required bool isReceiver,
    required String fallbackText,
  }) {
    final safe = publicHubCard({
      ...metadata,
      'voice_fallback_text': fallbackText,
    });
    fallbackText = '${safe.remove('voice_fallback_text') ?? ''}';
    metadata = safe;
    final proposal = proposalFrom(metadata);
    String proposalText(String key) => proposal?[key]?.toString().trim() ?? '';

    final canonical =
        metadata['viewer_reason']?.toString().trim() ??
        proposalText('viewer_reason');
    if (canonical.isNotEmpty) return _withNickname(metadata, canonical);
    final primary = isReceiver
        ? proposalText('receiver_reason')
        : proposalText('recommendation_reason');
    if (primary.isNotEmpty) return _withNickname(metadata, primary);
    final compatibility = isReceiver
        ? proposalText('recommendation_reason')
        : proposalText('receiver_reason');
    return _withNickname(
      metadata,
      compatibility.isNotEmpty ? compatibility : fallbackText,
    );
  }

  static String nicknameOf(Map<String, dynamic> metadata) {
    if (statusOf(metadata) != 'accepted') {
      return '';
    }
    final raw = metadata.containsKey('counterparty_nickname')
        ? metadata['counterparty_nickname']
        : proposalFrom(metadata)?['counterparty_nickname'];
    return raw is String ? String.fromCharCodes(raw.trim().runes.take(30)) : '';
  }

  static String _withNickname(Map<String, dynamic> metadata, String text) {
    final nickname = nicknameOf(metadata);
    if (nickname.isEmpty) return text;
    final introduction = '這次的牽線對象是「$nickname」。';
    if (text.startsWith(introduction)) return text;
    return text.trim().isEmpty ? introduction : '$introduction\n$text';
  }

  static bool isTerminal(String status) {
    return const {
      'accepted',
      'declined',
      'expired',
      'unavailable',
    }.contains(status);
  }

  static Map<String, dynamic> mergeState(
    Map<String, dynamic> metadata,
    Map<String, dynamic> state,
  ) {
    if (matchId(metadata) != state['match_id']?.toString()) return metadata;
    final oldRevision =
        _nullableInt(metadata['proposal_revision']) ??
        _nullableInt(proposalFrom(metadata)?['proposal_revision']) ??
        0;
    final newRevision = _nullableInt(state['proposal_revision']);
    if (newRevision != null && newRevision < oldRevision) return metadata;
    final oldStatus = metadata['canonical_status']?.toString() ?? '';
    final status = state['status']?.toString() ?? '';
    if (isTerminal(oldStatus) &&
        oldStatus != 'unavailable' &&
        !isTerminal(status)) {
      return metadata;
    }
    final namespace = namespaceOf(state);
    final event = eventFrom(state);
    return {
      ...metadata,
      if (status.isNotEmpty) 'canonical_status': status,
      if (state['stage']?.toString().isNotEmpty == true)
        'stage': state['stage'],
      'proposal_revision': ?newRevision,
      if (state['decision_action']?.toString().isNotEmpty == true)
        'decision_action': state['decision_action'],
      if (state['viewer_reason']?.toString().trim().isNotEmpty == true)
        'viewer_reason': state['viewer_reason'],
      if (state.containsKey('counterparty_nickname'))
        'counterparty_nickname': nicknameOf(state),
      'proposal_namespace': ?namespace,
      'event': ?event,
      if (state['decline_reason_options'] is List)
        'decline_reason_options': declineReasons(state),
      if (state['chat_reused'] is bool) 'chat_reused': state['chat_reused'],
    };
  }

  static String terminalLabel(
    String status, {
    String decisionAction = '',
    bool chatReused = false,
  }) {
    if (status == 'declined' && decisionAction == 'cancel') return '這張提案已撤回。';
    if (status == 'accepted' && chatReused) return '雙方都已接受，沿用既有聊天室。';
    return switch (status) {
      'accepted' => '雙方都已接受，聊天室已開啟。',
      'declined' => '這張提案已婉拒。',
      'expired' => '這張提案已過期。',
      'unavailable' => '目前無法確認這張提案，請稍後重新整理。',
      _ => '已處理',
    };
  }
}

class AyueMatchDecisionResult {
  final String status;
  final String newStatus;
  final String otherId;
  final String otherName;
  final int? revision;
  final String proposalNamespace;
  final bool chatReused;

  const AyueMatchDecisionResult({
    required this.status,
    required this.newStatus,
    required this.otherId,
    required this.otherName,
    this.revision,
    this.proposalNamespace = '',
    this.chatReused = false,
  });

  bool get isAccepted => newStatus == 'accepted';

  factory AyueMatchDecisionResult.fromJson(Map<String, dynamic> json) {
    return AyueMatchDecisionResult(
      status: json['status']?.toString() ?? '',
      newStatus: json['new_status']?.toString() ?? '',
      otherId: json['other_id']?.toString() ?? '',
      otherName: json['other_name']?.toString() ?? '',
      revision: _nullableInt(
        json['current_revision'] ??
            json['proposal_revision'] ??
            json['revision'],
      ),
      proposalNamespace: json['proposal_namespace']?.toString() ?? '',
      chatReused: json['chat_reused'] == true,
    );
  }
}

class AyueCalendarEvent {
  final String eventId;
  final String sourceType;
  final String status;
  final String title;
  final DateTime? startAt;
  final DateTime? endAt;
  final bool allDay;
  final String timezone;
  final String location;
  final String notes;
  final List<String> participants;
  final String activity;
  final String budget;
  final int revision;
  final String? coordinationId;
  final Map<String, dynamic>? pendingChange;

  const AyueCalendarEvent({
    required this.eventId,
    required this.sourceType,
    required this.status,
    required this.title,
    required this.startAt,
    required this.endAt,
    this.allDay = false,
    required this.timezone,
    required this.location,
    required this.notes,
    this.participants = const [],
    this.activity = '',
    this.budget = '',
    required this.revision,
    this.coordinationId,
    this.pendingChange,
  });

  factory AyueCalendarEvent.fromJson(Map<String, dynamic> json) {
    return AyueCalendarEvent(
      eventId: json['event_id']?.toString() ?? '',
      sourceType: json['source_type']?.toString() ?? '',
      status: json['status']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      startAt: DateTime.tryParse(json['start_at']?.toString() ?? ''),
      endAt: DateTime.tryParse(json['end_at']?.toString() ?? ''),
      allDay: json['all_day'] == true,
      timezone: json['timezone']?.toString() ?? 'Asia/Taipei',
      location: json['location']?.toString() ?? '',
      notes: json['notes']?.toString() ?? '',
      participants: _stringList(json['participants']),
      activity: json['activity']?.toString() ?? '',
      budget: json['budget']?.toString() ?? '',
      revision: _nullableInt(json['revision']) ?? 1,
      coordinationId: json['coordination_id']?.toString(),
      pendingChange: json['pending_change'] is Map
          ? Map<String, dynamic>.from(json['pending_change'] as Map)
          : null,
    );
  }
}

/// 一筆「待確認約會訊息」：跨已接受配對的約會協調，尚需本使用者回應。
class AyuePendingDate {
  final String coordinationId;
  final String otherId;
  final String otherName;
  final String status; // pending_partner | active
  final int revision;
  final String? initiatorId;
  final String? inviteeId;
  final Map<String, dynamic> form;
  final Map<String, dynamic> confirmations;

  const AyuePendingDate({
    required this.coordinationId,
    required this.otherId,
    required this.otherName,
    required this.status,
    required this.revision,
    this.initiatorId,
    this.inviteeId,
    required this.form,
    required this.confirmations,
  });

  /// 本使用者是否需要接受/拒絕邀請（pending_partner 且為受邀者）。
  bool get needsInviteResponse => status == 'pending_partner';

  /// 本使用者是否需要確認協調中的表單（active 且尚未確認）。
  bool get needsConfirmation => status == 'active';

  factory AyuePendingDate.fromJson(Map<String, dynamic> json) {
    return AyuePendingDate(
      coordinationId: json['coordination_id']?.toString() ?? '',
      otherId: json['other_id']?.toString() ?? '',
      otherName: json['other_name']?.toString() ?? '對方',
      status: json['status']?.toString() ?? '',
      revision: _nullableInt(json['revision']) ?? 1,
      initiatorId: json['initiator_id']?.toString(),
      inviteeId: json['invitee_id']?.toString(),
      form: json['form'] is Map
          ? Map<String, dynamic>.from(json['form'] as Map)
          : const <String, dynamic>{},
      confirmations: json['confirmations'] is Map
          ? Map<String, dynamic>.from(json['confirmations'] as Map)
          : const <String, dynamic>{},
    );
  }
}

class AyueV3ApiService {
  static const configuredBaseUrl = String.fromEnvironment(
    'MATCHMAKER_API_URL',
    defaultValue: '',
  );

  final String baseUrl;
  final http.Client _client;
  final Future<String?> Function() _agentJwtProvider;

  AyueV3ApiService({
    String? baseUrl,
    http.Client? client,
    Future<String?> Function()? agentJwtProvider,
  }) : baseUrl = (baseUrl ?? _defaultBaseUrl).replaceFirst(RegExp(r'/$'), ''),
       _client = client ?? SessionHttpClient(),
       _agentJwtProvider =
           agentJwtProvider ?? AppwriteJwtProvider.instance.getJwt;

  static String get _defaultBaseUrl => configuredBaseUrl.isNotEmpty
      ? configuredBaseUrl
      : 'https://service.misproject.us.ci';

  Future<void> _attachAgentAuthorization(
    http.Request request,
    String userId,
  ) async {
    final uri = request.url;
    if (uri.scheme != 'https' ||
        uri.host != 'service.misproject.us.ci' ||
        (uri.hasPort && uri.port != 443) ||
        uri.userInfo.isNotEmpty) {
      return;
    }
    if (AppSession.instance.mode != SessionMode.online ||
        AppSession.instance.userId != userId) {
      return;
    }
    try {
      final jwt = await _agentJwtProvider().timeout(const Duration(seconds: 5));
      if (jwt?.trim().isNotEmpty == true) {
        request.headers['Authorization'] = 'Bearer ${jwt!.trim()}';
      }
    } catch (_) {
      // Existing chat remains available; only external Calendar data is
      // withheld when the owner proof cannot be produced.
    }
  }

  Future<Map<String, dynamic>> getHealth() => _get('/api/health');

  Future<Map<String, dynamic>> getBootstrap(String userId) {
    return _get('/api/init', <String, String>{'user_id': userId});
  }

  Future<AyueProfileLocation> getProfileLocation(String userId) async {
    final json = await getBootstrap(userId);
    final location = json['user_location'];
    return AyueProfileLocation.fromJson(
      location is Map
          ? Map<String, dynamic>.from(location)
          : const <String, dynamic>{},
    );
  }

  Future<AyueProfileLocation> updateProfileLocation({
    required String userId,
    required String city,
    required String district,
  }) async {
    final json = await _patch('/api/profile/location', <String, dynamic>{
      'user_id': userId,
      'city': city,
      'district': district,
    });
    final location = json['location'];
    if (location is! Map) {
      throw const AyueV3ApiException('所在地格式錯誤。');
    }
    return AyueProfileLocation.fromJson(Map<String, dynamic>.from(location));
  }

  Future<void> syncProfileToMongo({
    required String userId,
    required Map<String, dynamic> data,
  }) async {
    await _patch('/api/profile', <String, dynamic>{'user_id': userId, ...data});
  }

  Future<List<Map<String, dynamic>>> getContacts(String userId) async {
    final json = await _get('/api/contacts', <String, String>{
      'user_id': userId,
    });
    return _mapList(json['contacts']);
  }

  Future<List<Map<String, dynamic>>> getMessages(
    String userId,
    String contactId,
  ) async {
    final json = await _get(
      '/api/messages/${Uri.encodeComponent(contactId)}',
      <String, String>{'user_id': userId},
    );
    return _mapList(json['messages']);
  }

  Future<List<Map<String, dynamic>>> autocompletePlaces({
    required String input,
    String? sessionToken,
  }) async {
    final json = await _post('/api/places/autocomplete', <String, dynamic>{
      'input': input,
      if (sessionToken != null && sessionToken.trim().isNotEmpty)
        'session_token': sessionToken.trim(),
    });
    return _mapList(json['suggestions']);
  }

  Future<Map<String, dynamic>?> getPlaceDetails({
    required String placeId,
    required String sessionToken,
  }) async {
    final json = await _post('/api/places/details', <String, dynamic>{
      'place_id': placeId,
      'session_token': sessionToken,
    });
    final place = json['place'];
    return place is Map ? Map<String, dynamic>.from(place) : null;
  }

  Future<Map<String, dynamic>> getAiRoomMessages({
    required String userId,
    required String aiRoomId,
    int? limit,
    double? before,
  }) async {
    final json = await _get('/api/messages/ai_assistant', <String, String>{
      'user_id': userId,
      'ai_room_id': aiRoomId,
      if (limit != null && limit > 0) 'limit': '$limit',
      if (before != null) 'before': '$before',
    });
    return json;
  }

  Future<AyuePublicConversationState> getPublicConversationState(
    String userId, {
    int? limit,
    double? before,
  }) async {
    final json = await _get('/api/messages/ai_assistant', <String, String>{
      'user_id': userId,
      if (limit != null && limit > 0) 'limit': '$limit',
      if (before != null) 'before': '$before',
    });
    return AyuePublicConversationState.fromJson(json);
  }

  /// Idempotently creates or returns the persisted first-room introduction.
  ///
  /// This endpoint is intentionally separate from history reads: the normal
  /// Public Ayue room can start its ensure request in parallel with history,
  /// while retries and multiple devices converge on one server message id.
  Future<AyuePublicOnboardingResult> ensurePublicAyueOnboarding(
    String userId, {
    String? aiRoomId,
  }) async {
    final body = <String, dynamic>{'user_id': userId};
    final roomId = aiRoomId?.trim() ?? '';
    if (roomId.isNotEmpty) body['ai_room_id'] = roomId;
    final json = await _post('/api/public-ayue/onboarding/ensure', body);
    return AyuePublicOnboardingResult.fromJson(json);
  }

  Future<AyueRecentContextState> getRecentContextStatus({
    required String userId,
    String? runKey,
  }) async {
    final json =
        await _get('/api/profile/recent-context/status', <String, String>{
          'user_id': userId,
          if (runKey?.trim().isNotEmpty == true) 'run_key': runKey!.trim(),
        });
    return AyueRecentContextState.fromJson(json);
  }

  Future<List<AyueProfileMemory>> getProfileMemories(String userId) async {
    final source = await getPreferenceSource(userId);
    return source.items
        .map(
          (item) => AyueProfileMemory(
            key: item.key ?? '',
            label: item.text,
            stance: item.polarity == 'PREFERS' ? 'like' : 'avoid',
            category: 'preference',
            identityStatus: item.identityStatus,
          ),
        )
        .toList();
  }

  Future<List<AyueRelationshipMemory>> getRelationshipMemories(
    String userId, {
    String? otherUserId,
  }) async {
    final parameters = <String, String>{
      'user_id': userId,
      if (otherUserId?.trim().isNotEmpty == true)
        'other_id': otherUserId!.trim(),
    };
    final uri = Uri.parse(
      '$baseUrl/api/relationship/memories',
    ).replace(queryParameters: parameters);
    final request = http.Request('GET', uri);
    await _attachAgentAuthorization(request, userId);
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 45));
    final json = _decodeResponse(response);
    return _mapList(json['memories'])
        .map(AyueRelationshipMemory.fromJson)
        .where(
          (memory) => memory.memoryId.isNotEmpty && memory.statement.isNotEmpty,
        )
        .toList();
  }

  Future<AyueRelationshipMemory> updateRelationshipMemory({
    required String userId,
    required String memoryId,
    required int expectedVersion,
    String? statement,
    String? facetId,
    bool delete = false,
  }) async {
    final scope = MemoryCacheScope.capture(userId);
    final request =
        http.Request(
            'POST',
            Uri.parse('$baseUrl/api/relationship/memories/action'),
          )
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode(<String, dynamic>{
            'user_id': userId,
            'memory_id': memoryId,
            'expected_version': expectedVersion,
            'action': delete ? 'delete' : 'update',
            if (facetId?.isNotEmpty == true) 'facet_id': facetId,
            if (!delete) 'statement': statement,
          });
    await _attachAgentAuthorization(request, userId);
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 45));
    final json = _decodeResponse(response);
    final raw = json['memory'];
    if (raw is! Map) {
      throw const AyueV3ApiException('Server 沒有回傳更新後的關係記憶。');
    }
    final value = Map<String, dynamic>.from(raw);
    final memory = AyueRelationshipMemory.fromJson(value);
    MemoryCacheEvents.publish(
      MemoryCacheChange(
        scope: scope,
        kind: MemoryCacheKind.relationship,
        id: memoryId,
        value:
            (delete && (facetId == null || facetId.isEmpty)) ||
                memory.statement.trim().isEmpty
            ? null
            : value,
      ),
    );
    return memory;
  }

  Future<void> disableProfileMemory({
    required String userId,
    required String key,
  }) async {
    final scope = MemoryCacheScope.capture(userId);
    if (key.isEmpty) {
      throw const AyueV3ApiException(
        '尚無 server 操作識別，不能刪除。',
        code: 'preference_identity_missing',
      );
    }
    final result = await _ownerRequest(
      'POST',
      '/api/profile/memories/action',
      userId,
      <String, dynamic>{'user_id': userId, 'key': key, 'action': 'disable'},
    );
    if (result['status'] != 'success') {
      throw const AyueV3ApiException(
        '刪除結果未確認，請重新讀取。',
        code: 'preference_result_unknown',
      );
    }
    MemoryCacheEvents.publish(
      MemoryCacheChange(scope: scope, kind: MemoryCacheKind.profile, id: key),
    );
  }

  Future<AyueProfileMemory> addProfileMemory({
    required String userId,
    required String label,
    required String stance,
    required String requestId,
  }) async {
    final scope = MemoryCacheScope.capture(userId);
    final invalid = PreferenceInput.validate(label);
    if (invalid != null) {
      throw AyueV3ApiException(invalid, code: 'invalid_preference_text');
    }
    final json = await _ownerRequest(
      'POST',
      '/api/profile/memories/add',
      userId,
      <String, dynamic>{
        'user_id': userId,
        'label': label,
        'stance': stance,
        'request_id': requestId,
      },
    );
    final raw = json['memory'];
    if (raw is! Map) {
      throw const AyueV3ApiException('Server 沒有回傳已新增的阿月記憶。');
    }
    final memory = AyueProfileMemory.fromJson(Map<String, dynamic>.from(raw));
    if (memory.key.isEmpty ||
        memory.label.isEmpty ||
        raw['canonicalization_version'] != 'v2' ||
        raw['semantic_text'] is! String ||
        raw['fidelity_status'] != 'complete') {
      throw const AyueV3ApiException('新增的阿月記憶格式不完整。');
    }
    MemoryCacheEvents.publish(
      MemoryCacheChange(
        scope: scope,
        kind: MemoryCacheKind.profile,
        id: memory.key,
        value: Map<String, dynamic>.from(raw),
      ),
    );
    return memory;
  }

  Future<void> correctProfileMemory({
    required String userId,
    required String key,
    required String value,
  }) async {
    if (key.isEmpty) {
      throw const AyueV3ApiException(
        '尚無 server 操作識別，不能修改。',
        code: 'preference_identity_missing',
      );
    }
    final invalid = PreferenceInput.validate(value);
    if (invalid != null) {
      throw AyueV3ApiException(invalid, code: 'invalid_preference_text');
    }
    final scope = MemoryCacheScope.capture(userId);
    final result = await _ownerRequest(
      'POST',
      '/api/profile/memories/action',
      userId,
      {'user_id': userId, 'key': key, 'action': 'correct', 'value': value},
    );
    if (result['status'] != 'success') {
      throw const AyueV3ApiException(
        '修改結果尚未確認，請重新讀取。',
        code: 'preference_result_unknown',
      );
    }
    MemoryCacheEvents.publish(
      MemoryCacheChange(scope: scope, kind: MemoryCacheKind.profile, id: key),
    );
  }

  Future<PreferenceSource> getPreferenceSource(String userId) async =>
      PreferenceSource.fromJson(
        await _ownerRequest(
          'GET',
          '/api/profile/preferences/bootstrap/source',
          userId,
        ),
      );

  Future<PreferencePreview> previewPreferences({
    required String userId,
    required PreferenceSource source,
    required List<String> prefers,
    required List<String> avoids,
  }) async {
    final invalid = PreferenceInput.validateSet(prefers, avoids);
    if (invalid != null) {
      throw AyueV3ApiException(invalid, code: 'invalid_preference_set');
    }
    return PreferencePreview.fromJson(
      await _ownerRequest(
        'POST',
        '/api/profile/preferences/bootstrap/preview',
        userId,
        {
          'mode': 'complete_set',
          'prefers': prefers,
          'avoids': avoids,
          'source_token': source.receipt,
        },
      ),
      userId,
    );
  }

  Future<PreferenceOperation> commitPreferences({
    required String userId,
    required PreferencePreview preview,
    required PreferenceConsent consent,
  }) async {
    if (!consent.complete) {
      throw const AyueV3ApiException(
        '請明確確認完整喜好、不喜歡與變更內容。',
        code: 'confirmation_required',
      );
    }
    if (preview.expired) {
      throw const AyueV3ApiException(
        '預覽已到期，請重新讀取並確認。',
        code: 'preview_expired',
      );
    }
    final scope = MemoryCacheScope.capture(userId);
    final result = PreferenceOperation.fromJson(
      await _ownerRequest(
        'POST',
        '/api/profile/preferences/bootstrap/commit',
        userId,
        {'preview_token': preview.receipt, 'consent': consent.toJson()},
      ),
      preview.operationId,
    );
    MemoryCacheEvents.publish(
      MemoryCacheChange(
        scope: scope,
        kind: MemoryCacheKind.profile,
        id: 'bootstrap:${result.id}',
      ),
    );
    return result;
  }

  Future<PreferenceOperation> preferenceOperation(
    String userId,
    String operationId, {
    bool reconcile = false,
  }) async {
    final scope = MemoryCacheScope.capture(userId);
    final result = PreferenceOperation.fromJson(
      await _ownerRequest(
        reconcile ? 'POST' : 'GET',
        '/api/profile/preferences/bootstrap/operations/${Uri.encodeComponent(operationId)}${reconcile ? '/reconcile' : ''}',
        userId,
      ),
      operationId,
    );
    if (result.committed) {
      MemoryCacheEvents.publish(
        MemoryCacheChange(
          scope: scope,
          kind: MemoryCacheKind.profile,
          id: 'bootstrap:${result.id}',
        ),
      );
    }
    return result;
  }

  /// Strict owner proof for preference authority; no optional-auth fallback,
  /// redirected JWT, cross-account completion, or automatic write retry.
  Future<Map<String, dynamic>> _ownerRequest(
    String method,
    String path,
    String userId, [
    Map<String, dynamic>? body,
  ]) async {
    final scope = MemoryCacheScope.capture(userId);
    bool current() =>
        scope.current &&
        scope.cacheable &&
        AppSession.instance.mode == SessionMode.online;
    if (!current()) {
      throw const AyueV3ApiException(
        '請重新登入後操作偏好。',
        statusCode: 401,
        code: 'owner_auth_required',
      );
    }
    final uri = Uri.parse('$baseUrl$path');
    if (uri.scheme != 'https' ||
        uri.host != 'service.misproject.us.ci' ||
        (uri.hasPort && uri.port != 443) ||
        uri.userInfo.isNotEmpty) {
      throw const AyueV3ApiException(
        '未信任的偏好 API 位址；未送出登入憑證。',
        code: 'untrusted_owner_api',
      );
    }
    String? jwt;
    try {
      jwt = await _agentJwtProvider().timeout(const Duration(seconds: 5));
    } catch (_) {
      throw const AyueV3ApiException(
        '無法確認登入身分，請重新登入。',
        statusCode: 401,
        code: 'owner_auth_required',
      );
    }
    if (!current() || jwt?.trim().isNotEmpty != true) {
      throw const AyueV3ApiException(
        '登入狀態已變更。',
        statusCode: 401,
        code: 'owner_auth_required',
      );
    }
    final request = http.Request(method, uri)..followRedirects = false;
    request.headers['Authorization'] = 'Bearer ${jwt!.trim()}';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 45));
    if (!current()) {
      throw const AyueV3ApiException(
        '登入狀態已變更；請重新讀取。',
        statusCode: 401,
        code: 'owner_auth_required',
      );
    }
    return _decodeResponse(response);
  }

  Future<void> updateSettings({
    required String userId,
    bool? proactiveCareEnabled,
    String? proactiveFrequency,
  }) {
    final body = <String, dynamic>{'user_id': userId};
    if (proactiveCareEnabled != null) {
      body['proactive_care_enabled'] = proactiveCareEnabled;
    }
    if (proactiveFrequency != null) {
      body['proactive_frequency'] = proactiveFrequency;
    }
    return _post('/api/settings', body).then((_) {});
  }

  Stream<AyueV3StreamEvent> streamPublicMessage({
    required String userId,
    required String message,
    List<String> mentionedOtherIds = const [],
    String? assessmentAction,
    String? aiRoomId,
    String? choiceId,
    String? choiceAction,
    String? focusedMatchId,
    String? focusedMatchNamespace,
    int? focusedMatchRevision,
    DeviceLocationSnapshot? deviceLocation,
  }) async* {
    final request =
        http.Request('POST', Uri.parse('$baseUrl/api/direct_chat/stream'))
          ..headers['Content-Type'] = 'application/json'
          ..headers['X-Ayue-Stream-Tokens'] = 'v1'
          ..body = jsonEncode(<String, dynamic>{
            'user_id': userId,
            'contact_id': 'ai_assistant',
            'message': message,
            'mentioned_other_ids': mentionedOtherIds,
            'mentions_inline': false,
            'assessment_action': assessmentAction,
            if (choiceId?.isNotEmpty == true) 'choice_id': choiceId,
            if (choiceAction?.isNotEmpty == true) 'choice_action': choiceAction,
            if (focusedMatchId?.trim().isNotEmpty == true)
              'focused_match_id': focusedMatchId!.trim(),
            if (focusedMatchNamespace?.trim().isNotEmpty == true)
              'focused_match_namespace': focusedMatchNamespace!.trim(),
            'focused_match_revision': ?focusedMatchRevision,
            if (aiRoomId != null && aiRoomId.isNotEmpty) 'ai_room_id': aiRoomId,
            if (deviceLocation != null)
              'device_location': deviceLocation.toRequestJson(),
          });
    await _attachAgentAuthorization(request, userId);
    late http.StreamedResponse response;
    try {
      response = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const AyueV3ApiException('連線回應較慢，已送出的請求可能仍在處理。請重新整理查看結果，避免重複送出。');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      throw _exceptionFromBody(response.statusCode, body);
    }
    final decoder = AyueNdjsonDecoder();
    final iterator = StreamIterator<List<int>>(response.stream);
    final deadlineReached = Completer<bool>();
    final deadlineTimer = Timer(const Duration(seconds: 150), () {
      deadlineReached.completeError(TimeoutException('public turn deadline'));
    });
    try {
      // A heartbeat keeps the transport alive, but cannot extend this overall
      // wait forever. Server reasoning retains its own 90/120-second budget.
      while (true) {
        final hasNext = await Future.any<bool>([
          iterator.moveNext().timeout(const Duration(minutes: 2)),
          deadlineReached.future,
        ]);
        if (!hasNext) break;
        for (final event in decoder.add(iterator.current)) {
          yield event;
        }
      }
      for (final event in decoder.close()) {
        yield event;
      }
    } on TimeoutException {
      throw const AyueV3ApiException('等待回覆逾時，後端可能仍在處理。請重新整理查看結果，避免重複送出。');
    } on FormatException {
      throw const AyueV3ApiException('阿月回傳的串流格式不完整，請稍後再試。');
    } finally {
      deadlineTimer.cancel();
      // Cancellation starts synchronously. A slow transport cleanup must not
      // delay delivery of the timeout error to the UI.
      unawaited(iterator.cancel().catchError((Object _) {}));
    }
  }

  Stream<AyueV3StreamEvent> streamPrivateMessage({
    required String userId,
    required String otherId,
    required String message,
    String? choiceId,
    String? choiceAction,
  }) async* {
    final request =
        http.Request('POST', Uri.parse('$baseUrl/api/mediator/private/stream'))
          ..headers['Content-Type'] = 'application/json'
          ..headers['X-Ayue-Stream-Tokens'] = 'v1'
          ..body = jsonEncode(<String, dynamic>{
            'user_id': userId,
            'other_id': otherId,
            'message': message,
            if (choiceId?.isNotEmpty == true) 'choice_id': choiceId,
            if (choiceAction?.isNotEmpty == true) 'choice_action': choiceAction,
          });
    await _attachAgentAuthorization(request, userId);
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      throw _exceptionFromBody(response.statusCode, body);
    }
    final decoder = AyueNdjsonDecoder();
    try {
      await for (final chunk in response.stream.timeout(
        const Duration(minutes: 2),
      )) {
        for (final event in decoder.add(chunk)) {
          yield event;
        }
      }
      for (final event in decoder.close()) {
        yield event;
      }
    } on TimeoutException {
      throw const AyueV3ApiException('阿月悄悄話等待超過 120 秒，請稍後再試。');
    } on FormatException {
      throw const AyueV3ApiException('阿月悄悄話串流格式不完整，請稍後再試。');
    }
  }

  Future<AyueMatchStatus> getMatchStatus(String userId) async {
    final json = await _get('/api/match/status', <String, String>{
      'user_id': userId,
    });
    return AyueMatchStatus.fromJson(json);
  }

  Future<String> requestMatchSearch({
    required String userId,
    bool confirmed = false,
    bool forceNew = true,
    String source = 'explicit_next',
    Map<String, dynamic>? searchContext,
    String? originRoomId,
    String? idempotencyKey,
  }) async {
    final json = await _ownerRequest(
      'POST',
      '/api/match/request',
      userId,
      <String, dynamic>{
        'user_id': userId,
        'source': source,
        'force_new': forceNew,
        'confirmed': confirmed,
        'search_context': ?searchContext,
        if (originRoomId?.trim().isNotEmpty == true)
          'origin_room_id': originRoomId!.trim(),
        if (idempotencyKey?.trim().isNotEmpty == true)
          'idempotency_key': idempotencyKey!.trim(),
      },
    );
    return json['status']?.toString() ?? '';
  }

  Future<void> cancelMatchSearch(String userId) {
    return _post('/api/match/cancel', <String, dynamic>{
      'user_id': userId,
      'source': 'explicit_next',
      'force_new': false,
      'confirmed': false,
    }).then((_) {});
  }

  Future<Map<String, dynamic>> getMatchState({
    required String userId,
    required String matchId,
  }) {
    return _get('/api/match/state', <String, String>{
      'user_id': userId,
      'match_id': matchId,
    });
  }

  Future<AyueMatchDecisionResult> decideMatch({
    required String userId,
    required String matchId,
    required String action,
    required String expectedStatus,
    int? expectedRevision,
    String? proposalNamespace,
    List<String> explicitReasons = const [],
  }) async {
    final json = await _post('/api/match/decision', <String, dynamic>{
      'user_id': userId,
      'match_id': matchId,
      'action': action,
      'expected_status': expectedStatus,
      'expected_revision': ?expectedRevision,
      if (proposalNamespace?.trim().isNotEmpty == true)
        'proposal_namespace': proposalNamespace!.trim(),
      'explicit_reasons': explicitReasons,
    });
    return AyueMatchDecisionResult.fromJson(json);
  }

  Future<String> resolveAcceptedChatTarget({
    required String userId,
    required String matchId,
    required AyueMatchDecisionResult decision,
  }) async {
    if (decision.status != 'success' || !decision.isAccepted) return '';
    if (decision.otherId.trim().isNotEmpty) return decision.otherId.trim();
    // The write may have succeeded while its optional navigation read failed.
    // Recover from canonical state once; never repeat the decision request.
    try {
      final state = await getMatchState(userId: userId, matchId: matchId);
      if (state['status'] == 'accepted' && state['other_id'] is String) {
        return (state['other_id'] as String).trim();
      }
    } catch (_) {
      // The caller still presents the committed acceptance, not a failed write.
    }
    return '';
  }

  Future<List<AyueCalendarEvent>> getCalendarEvents({
    required String userId,
    required DateTime from,
    required DateTime to,
  }) async {
    final json = await _get('/api/calendar/events', <String, String>{
      'user_id': userId,
      'from': _dateOnly(from),
      'to': _dateOnly(to),
    });
    return _mapList(json['events'])
        .map(AyueCalendarEvent.fromJson)
        .where((event) => event.eventId.isNotEmpty)
        .toList();
  }

  Future<AyueCalendarEvent> createCalendarEvent({
    required String userId,
    required String title,
    required String date,
    required String startTime,
    required String endTime,
    String timezone = 'Asia/Taipei',
    String location = '',
    String notes = '',
  }) async {
    final json = await _post('/api/calendar/events', <String, dynamic>{
      'user_id': userId,
      'title': title,
      'date': date,
      'start_time': startTime,
      'end_time': endTime,
      'timezone': timezone,
      'location': location,
      'notes': notes,
    });
    return _eventFromEnvelope(json);
  }

  Future<AyueCalendarEvent> cancelCalendarEvent({
    required String userId,
    required AyueCalendarEvent event,
  }) async {
    final json = await _post(
      '/api/calendar/events/${Uri.encodeComponent(event.eventId)}/cancel',
      <String, dynamic>{'user_id': userId, 'expected_revision': event.revision},
    );
    return _eventFromEnvelope(json);
  }

  Future<AyueCalendarEvent> updateCalendarEvent({
    required String userId,
    required AyueCalendarEvent event,
    required Map<String, dynamic> changes,
  }) async {
    final json = await _patch(
      '/api/calendar/events/${Uri.encodeComponent(event.eventId)}',
      <String, dynamic>{
        'user_id': userId,
        'expected_revision': event.revision,
        ...changes,
      },
    );
    return _eventFromEnvelope(json);
  }

  Future<AyueCalendarEvent> rescheduleCalendarEvent({
    required String userId,
    required AyueCalendarEvent event,
    required String date,
    required String startTime,
    required String endTime,
    required String location,
    required String notes,
  }) async {
    final json = await _post(
      '/api/calendar/events/${Uri.encodeComponent(event.eventId)}/reschedule',
      <String, dynamic>{
        'user_id': userId,
        'expected_revision': event.revision,
        'date': date,
        'start_time': startTime,
        'end_time': endTime,
        'timezone': event.timezone,
        'activity': event.activity,
        'location': location,
        'budget': event.budget,
        'notes': notes,
      },
    );
    return _eventFromEnvelope(json);
  }

  Future<AyueCalendarEvent> cancelCalendarReschedule({
    required String userId,
    required AyueCalendarEvent event,
  }) async {
    final json = await _post(
      '/api/calendar/events/${Uri.encodeComponent(event.eventId)}/reschedule/cancel',
      <String, dynamic>{'user_id': userId, 'expected_revision': event.revision},
    );
    return _eventFromEnvelope(json);
  }

  Future<bool> getMediatorCalendarAccess(String userId) async {
    final json = await _get('/api/calendar/settings', <String, String>{
      'user_id': userId,
    });
    return json['mediator_calendar_access'] != false;
  }

  Future<bool> updateMediatorCalendarAccess({
    required String userId,
    required bool enabled,
  }) async {
    final json = await _patch('/api/calendar/settings', <String, dynamic>{
      'user_id': userId,
      'mediator_calendar_access': enabled,
    });
    return json['mediator_calendar_access'] == true;
  }

  Future<List<AyuePendingDate>> getPendingDates({
    required String userId,
  }) async {
    final json = await _get('/api/relationship/date/pending', <String, String>{
      'user_id': userId,
    });
    return _mapList(json['items'])
        .map(AyuePendingDate.fromJson)
        .where((item) => item.coordinationId.isNotEmpty)
        .toList();
  }

  Future<Map<String, dynamic>?> getRelationshipDateState({
    required String userId,
    required String otherId,
  }) async {
    final json = await _get('/api/relationship/date/state', <String, String>{
      'user_id': userId,
      'other_id': otherId,
    });
    return json['coordination'] is Map
        ? Map<String, dynamic>.from(json['coordination'] as Map)
        : null;
  }

  Future<Map<String, dynamic>> respondToRelationshipDateInvite({
    required String userId,
    required String otherId,
    required String coordinationId,
    required bool accepted,
  }) {
    return _post('/api/relationship/date/invite/respond', <String, dynamic>{
      'user_id': userId,
      'other_id': otherId,
      'coordination_id': coordinationId,
      'accepted': accepted,
    });
  }

  Future<Map<String, dynamic>> updateRelationshipDate({
    required String userId,
    required String otherId,
    required String coordinationId,
    required int revision,
    required Map<String, dynamic> form,
  }) async {
    return _post('/api/relationship/date/update', <String, dynamic>{
      'user_id': userId,
      'other_id': otherId,
      'coordination_id': coordinationId,
      'revision': revision,
      'form': form,
    });
  }

  Future<Map<String, dynamic>> confirmRelationshipDate({
    required String userId,
    required String otherId,
    required String coordinationId,
    required int revision,
  }) {
    return _post('/api/relationship/date/confirm', <String, dynamic>{
      'user_id': userId,
      'other_id': otherId,
      'coordination_id': coordinationId,
      'revision': revision,
    });
  }

  Future<Map<String, dynamic>> cancelRelationshipDate({
    required String userId,
    required String otherId,
    required String coordinationId,
    int? expectedRevision,
  }) {
    final uri = Uri.parse('$baseUrl/api/relationship/date/cancel').replace(
      queryParameters: <String, String>{
        'other_id': otherId,
        'coordination_id': coordinationId,
      },
    );
    return _postUri(uri, <String, dynamic>{
      'user_id': userId,
      'expected_revision': ?expectedRevision,
    });
  }

  Future<Map<String, dynamic>> _get(
    String path, [
    Map<String, String> parameters = const {},
  ]) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: parameters);
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 45));
    return _decodeResponse(response);
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await _client
        .post(
          Uri.parse('$baseUrl$path'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));
    return _decodeResponse(response);
  }

  Future<Map<String, dynamic>> _postUri(
    Uri uri,
    Map<String, dynamic> body,
  ) async {
    final response = await _client
        .post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));
    return _decodeResponse(response);
  }

  Future<Map<String, dynamic>> _patch(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await _client
        .patch(
          Uri.parse('$baseUrl$path'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));
    return _decodeResponse(response);
  }

  // --- AI multi-room surface ---

  Future<List<Map<String, dynamic>>> listAiRooms(String userId) async {
    final json = await _get('/api/ai_rooms', <String, String>{
      'user_id': userId,
    });
    return _mapList(json['rooms']);
  }

  Future<Map<String, dynamic>> createAiRoom(
    String userId, {
    String roomKind = 'conversation',
  }) async {
    final owner = AppSession.instance.userId;
    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(userId);
    final response = await _post('/api/ai_rooms', <String, dynamic>{
      'user_id': userId,
      'room_kind': roomKind,
    });
    if (owner == userId &&
        AppSession.instance.userId == owner &&
        AppSession.instance.epoch == epoch &&
        AppCache.instance.isCurrent(userId, generation)) {
      final room = response['room'];
      if (room is Map) {
        await AiRoomRepository.instance.recordCreated(
          userId,
          Map<String, dynamic>.from(room),
        );
      } else {
        await AiRoomRepository.instance.invalidate(userId);
      }
    }
    return response;
  }

  Future<Map<String, dynamic>> renameAiRoom({
    required String roomId,
    required String userId,
    required String title,
  }) async {
    final owner = AppSession.instance.userId;
    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(userId);
    final response = await _patch(
      '/api/ai_rooms/${Uri.encodeComponent(roomId)}',
      <String, dynamic>{'user_id': userId, 'title': title},
    );
    if (owner == userId &&
        AppSession.instance.userId == owner &&
        AppSession.instance.epoch == epoch &&
        AppCache.instance.isCurrent(userId, generation)) {
      await AiRoomRepository.instance.recordRenamed(userId, roomId, title);
    }
    return response;
  }

  Future<void> deleteAiRoom({
    required String roomId,
    required String userId,
  }) async {
    final owner = AppSession.instance.userId;
    final epoch = AppSession.instance.epoch;
    final generation = AppCache.instance.generation(userId);
    final uri = Uri.parse(
      '$baseUrl/api/ai_rooms/${Uri.encodeComponent(roomId)}',
    ).replace(queryParameters: <String, String>{'user_id': userId});
    final response = await _client
        .delete(uri)
        .timeout(const Duration(seconds: 45));
    _decodeResponse(response);
    if (owner == userId &&
        AppSession.instance.userId == owner &&
        AppSession.instance.epoch == epoch &&
        AppCache.instance.isCurrent(userId, generation)) {
      await AiRoomRepository.instance.recordDeleted(userId, roomId);
    }
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _exceptionFromBody(response.statusCode, response.body);
    }
    if (response.bodyBytes.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) {
      throw const AyueV3ApiException('後端回傳格式錯誤。');
    }
    return Map<String, dynamic>.from(decoded);
  }

  AyueV3ApiException _exceptionFromBody(int statusCode, String body) {
    dynamic decoded;
    try {
      decoded = body.isEmpty ? null : jsonDecode(body);
    } catch (_) {
      decoded = null;
    }
    final detail = decoded is Map ? decoded['detail'] : null;
    final detailMap = detail is Map ? Map<String, dynamic>.from(detail) : null;
    final message =
        detailMap?['message']?.toString() ??
        (detail is String ? detail : null) ??
        '後端請求失敗 ($statusCode)。';
    return AyueV3ApiException(
      message,
      statusCode: statusCode,
      currentStatus: detailMap?['current_status']?.toString(),
      currentRevision: _nullableInt(detailMap?['current_revision']),
      code:
          detailMap?['code']?.toString() ??
          detailMap?['error_code']?.toString(),
      retryable: detailMap?['retryable'] == true || statusCode >= 500,
    );
  }

  AyueCalendarEvent _eventFromEnvelope(Map<String, dynamic> json) {
    final event = json['event'];
    if (event is! Map) {
      throw const AyueV3ApiException('行事曆事件格式錯誤。');
    }
    return AyueCalendarEvent.fromJson(Map<String, dynamic>.from(event));
  }

  void dispose() => _client.close();
}

List<String> _stringList(dynamic value) {
  if (value is! List) return const [];
  return value
      .map((item) => item.toString().trim())
      .where((item) => item.isNotEmpty)
      .toList();
}

List<Map<String, dynamic>> _mapList(dynamic value) {
  if (value is! List) return const [];
  return value
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
}

int? _nullableInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

String _dateOnly(DateTime value) {
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '${value.year}-$month-$day';
}
