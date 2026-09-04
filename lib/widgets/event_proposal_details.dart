import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

String _eventText(Object? value, int limit) {
  if (value is! String) return '';
  final text = value.trim();
  return String.fromCharCodes(text.runes.take(limit));
}

DateTime? _taipeiEventTime(Object? value) {
  final seconds = value is num ? value.toDouble() : double.tryParse('$value');
  if (seconds == null || !seconds.isFinite || seconds <= 0) return null;
  final milliseconds = seconds * 1000;
  if (!milliseconds.isFinite || milliseconds > 8640000000000000 - 28800000) {
    return null;
  }
  try {
    return DateTime.fromMillisecondsSinceEpoch(
      milliseconds.round(),
      isUtc: true,
    ).add(const Duration(hours: 8));
  } on ArgumentError {
    return null;
  }
}

String _eventDate(DateTime time) =>
    '${time.year}/${time.month.toString().padLeft(2, '0')}/${time.day.toString().padLeft(2, '0')}';

String _eventClock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

String? _eventSession(Map session) {
  final start = _taipeiEventTime(session['starts_at']);
  if (start == null) return null;
  final end = _taipeiEventTime(session['ends_at']);
  if (session['time_precision'] != 'datetime') {
    return end != null &&
            end.isAfter(start) &&
            _eventDate(start) != _eventDate(end)
        ? '${_eventDate(start)} ～ ${_eventDate(end)}'
        : _eventDate(start);
  }
  final begins = '${_eventDate(start)} ${_eventClock(start)}';
  if (end == null || !end.isAfter(start)) return begins;
  final finishes = _eventDate(start) == _eventDate(end)
      ? _eventClock(end)
      : '${_eventDate(end)} ${_eventClock(end)}';
  return '$begins ～ $finishes';
}

/// Backend Event timestamps are Unix seconds, always displayed in Asia/Taipei.
String formatEventProposalSchedule(Map<String, dynamic> event) {
  final sessions = event['sessions'];
  if (sessions is List) {
    final labels = sessions
        .whereType<Map>()
        .take(8)
        .map(_eventSession)
        .whereType<String>()
        .toSet()
        .toList();
    if (labels.isNotEmpty) return labels.join('\n');
  }
  return _eventSession(event) ?? '日期待確認';
}

/// Keep historical cards from opening local, credential-bearing or script URLs.
Uri? eventProposalSourceUri(Map<String, dynamic> event) {
  final value = event['source_url'];
  if (value is! String || value.trim().length > 500) return null;
  final raw = value.trim();
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
  if (!host.contains('.') ||
      host.contains(':') ||
      host == 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local') ||
      RegExp(r'^[0-9.]+$').hasMatch(host)) {
    return null;
  }
  return uri;
}

Map<String, dynamic>? eventAcceptedChatCardEvent({
  required String messageType,
  required Map<String, dynamic> metadata,
}) {
  if (messageType != 'system' ||
      metadata['event_type'] != 'event_invitation_accepted') {
    return null;
  }
  final raw = metadata['event'];
  if (raw is! Map) return null;
  final event = Map<String, dynamic>.from(raw);
  return _eventText(event['title'], 160).isEmpty ? null : event;
}

class EventProposalDetails extends StatelessWidget {
  final Map<String, dynamic> event;
  final Color? foregroundColor;
  final Future<bool> Function(Uri)? openSource;

  const EventProposalDetails({
    super.key,
    required this.event,
    this.foregroundColor,
    this.openSource,
  });

  Future<void> _openSource(BuildContext context, Uri uri) async {
    var opened = false;
    try {
      opened =
          await (openSource?.call(uri) ??
              launchUrl(uri, mode: LaunchMode.externalApplication));
    } catch (_) {
      // An unavailable external browser must not interrupt proposal decisions.
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('目前無法開啟活動來源，請稍後再試。')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _eventText(event['title'], 160);
    if (title.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium?.copyWith(
      color: foregroundColor,
      height: 1.4,
    );
    final category = _eventText(event['category'], 30);
    final region = _eventText(event['region'], 40);
    final venue = _eventText(event['venue'], 120);
    final contextLabel = [
      category,
      region,
    ].where((value) => value.isNotEmpty).join(' · ');
    final source = eventProposalSourceUri(event);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: foregroundColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (contextLabel.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(contextLabel, style: body),
        ],
        const SizedBox(height: 8),
        Text(
          '活動日期／時間（台灣時間）',
          style: theme.textTheme.labelSmall?.copyWith(color: foregroundColor),
        ),
        Text(formatEventProposalSchedule(event), style: body),
        if (venue.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('地點：$venue', style: body),
        ],
        if (source != null)
          TextButton.icon(
            onPressed: () => _openSource(context, source),
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('查看活動來源'),
          ),
      ],
    );
  }
}

class EventAcceptedChatCard extends StatelessWidget {
  final Map<String, dynamic> event;
  final String message;

  const EventAcceptedChatCard({
    super.key,
    required this.event,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bodyText = _eventText(message, 500);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Center(
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxWidth: 520),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.primary.withValues(alpha: 0.24)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.celebration_outlined, color: colors.primary),
                  const SizedBox(width: 8),
                  Text(
                    '阿月把活動接上了',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (bodyText.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  bodyText,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Divider(color: colors.onSurface.withValues(alpha: 0.12)),
              const SizedBox(height: 4),
              EventProposalDetails(
                event: event,
                foregroundColor: colors.onSurface,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
