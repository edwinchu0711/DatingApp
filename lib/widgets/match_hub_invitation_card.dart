import 'package:dating_app/theme/app_typography.dart';
import 'package:flutter/material.dart';

import '../services/match_hub_cards.dart';
import 'custom_widgets.dart';
import 'event_proposal_details.dart';

String _firstNonEmptyInvitationText(Iterable<Object?> values) {
  for (final value in values) {
    final text = value?.toString().trim() ?? '';
    if (text.isNotEmpty) return text;
  }
  return '';
}

/// Returns the viewer-specific explanation for an invitation card.
///
/// ``viewer_reason`` is the canonical V4 projection. ``reasons`` and
/// ``opening`` remain read-time fallbacks for older or partially projected
/// cards; empty values never mask a later usable value.
String matchHubInvitationReason(Map<String, dynamic> card) {
  card = publicHubCard(card);
  final reasons = card['reasons'];
  return _firstNonEmptyInvitationText([
    card['viewer_reason'],
    if (reasons is Iterable) ...reasons,
    card['opening'],
  ]);
}

/// Three visual purposes with one consistent decision footer.
class MatchHubInvitationCard extends StatelessWidget {
  final Map<String, dynamic> card;
  final bool busy;
  final bool readOnly;
  final bool focused;
  final bool compact;
  final bool refreshing;
  final ValueChanged<String> onDecision;
  final VoidCallback onOpenChat;
  final VoidCallback? onOpenSource;
  final VoidCallback? onExpand;

  const MatchHubInvitationCard({
    super.key,
    required this.card,
    required this.onDecision,
    required this.onOpenChat,
    this.onOpenSource,
    this.busy = false,
    this.readOnly = false,
    this.focused = false,
    this.compact = false,
    this.refreshing = false,
    this.onExpand,
  });

  @override
  Widget build(BuildContext context) {
    final kind = hubInvitationKind(card);
    final event = kind == HubInvitationKind.event;
    final topic = hubInvitationTopic(card);
    final receiver =
        card['proposal_role'] == 'receiver' ||
        card['stage'] == 'incoming_decision';
    final color = DreamyColors.textPrimaryColor(context);
    final reason = matchHubInvitationReason(card);
    final name = hubStatus(card) == 'accepted'
        ? '${card['counterparty_nickname'] ?? ''}'.trim()
        : '';
    final disabled = busy || readOnly || refreshing;
    final accept = event
        ? (receiver ? '有興趣，認識看看' : '有興趣，幫我問問')
        : kind == HubInvitationKind.topic
        ? (receiver ? '有興趣，認識看看' : '請阿月介紹')
        : (receiver ? '願意認識' : '請阿月介紹');
    if (compact) {
      return _buildCompact(context, event: event, color: color, topic: topic);
    }
    return Semantics(
      container: true,
      child: GlassCard(
        radius: 22,
        padding: EdgeInsets.zero,
        border: Border.all(
          color: focused
              ? DreamyColors.brand(context)
              : DreamyColors.border(context),
          width: focused ? 2 : 1,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              decoration: BoxDecoration(
                color: DreamyColors.brand(context).withValues(alpha: .055),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(22),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: DreamyColors.brand(context).withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      refreshing ? '更新中' : hubStatusLabel(card),
                      style: TextStyle(
                        color: DreamyColors.textPrimaryColor(context),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (focused)
                    Icon(
                      Icons.bookmark_rounded,
                      size: 17,
                      color: DreamyColors.brand(context),
                    ),
                  const SizedBox(width: 5),
                  Text(
                    event
                        ? '活動同行'
                        : kind == HubInvitationKind.topic
                        ? '話題牽線'
                        : '為你推薦',
                    style: TextStyle(
                      color: DreamyColors.textSubColor(context),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            if (focused)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text(
                  '剛剛對話提到的邀請',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            switch (kind) {
              HubInvitationKind.person => _personHeader(context, name),
              HubInvitationKind.topic => _topicHeader(context, topic),
              HubInvitationKind.event => _eventHeader(context),
            },
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (reason.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: DreamyColors.surface2(
                          context,
                        ).withValues(alpha: .65),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.auto_awesome_outlined,
                                size: 15,
                                color: DreamyColors.brand(context),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '阿月的小觀察',
                                style: TextStyle(
                                  color: DreamyColors.textSubColor(context),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            reason,
                            style: TextStyle(
                              color: color,
                              height: 1.65,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (event && isCurrentHubInvitation(card)) ...[
                    const SizedBox(height: 12),
                    Text(
                      '先認識活動伴，參加安排等雙方同意後再討論。',
                      style: TextStyle(
                        color: DreamyColors.textSubColor(context),
                      ),
                    ),
                  ],
                  if (onOpenSource != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: onOpenSource,
                        icon: const Icon(Icons.arrow_back_rounded, size: 16),
                        label: const Text('回到原對話'),
                      ),
                    ),
                  if (canReplyToHubInvitation(card)) ...[
                    const SizedBox(height: 16),
                    _decisionButtons(
                      context,
                      disabled,
                      accept,
                      kind == HubInvitationKind.person ? '先不用' : '這次先不用',
                    ),
                  ],
                  if (isCurrentHubInvitation(card) &&
                      card['stage'] == 'waiting_other') ...[
                    const SizedBox(height: 12),
                    Text(
                      '已幫你詢問，等待對方回覆。',
                      style: TextStyle(
                        color: DreamyColors.textSubColor(context),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: disabled ? null : () => onDecision('cancel'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        textStyle: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      child: const Text('撤回邀請'),
                    ),
                  ],
                  if (hubStatus(card) == 'accepted') ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: disabled ? null : onOpenChat,
                      style: FilledButton.styleFrom(
                        backgroundColor: DreamyColors.brand(context),
                        foregroundColor:
                            ThemeData.estimateBrightnessForColor(
                                  DreamyColors.brand(context),
                                ) ==
                                Brightness.dark
                            ? Colors.white
                            : const Color(0xff1b2420),
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        textStyle: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      icon: const Icon(Icons.forum_outlined, size: 18),
                      label: Text(
                        card['chat_reused'] == true ? '繼續聊天' : '開始聊天',
                      ),
                    ),
                  ],
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            semanticsLabel: '正在回覆邀請',
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _personHeader(BuildContext context, String name) => Padding(
    key: const ValueKey('hub-person-header'),
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: DreamyColors.surface2(context),
          ),
          child: Icon(
            name.isEmpty ? Icons.spa_outlined : Icons.person_outline_rounded,
            size: 27,
            color: DreamyColors.brand(context),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('認識新朋友', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 2),
              Text(
                name.isEmpty ? '雙方同意後，再揭曉彼此' : '已建立連結',
                style: TextStyle(color: DreamyColors.textSubColor(context)),
              ),
              if (name.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  name,
                  style: TextStyle(color: DreamyColors.textSubColor(context)),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );

  IconData _topicIcon(String topic) {
    if (RegExp('衝浪|水上|游泳|海').hasMatch(topic)) return Icons.waves_rounded;
    if (RegExp('拍照|攝影|街拍').hasMatch(topic)) return Icons.camera_alt_outlined;
    if (RegExp('跑步|運動|健身').hasMatch(topic)) return Icons.directions_run_rounded;
    if (RegExp('登山|爬山|健行').hasMatch(topic)) return Icons.landscape_outlined;
    return Icons.explore_outlined;
  }

  Widget _topicHeader(BuildContext context, String topic) => Container(
    key: const ValueKey('hub-topic-header'),
    padding: const EdgeInsets.all(16),
    color: Color.alphaBlend(
      DreamyColors.tertiary(context).withValues(alpha: 0.12),
      DreamyColors.surface(context),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Icon(
            _topicIcon(topic),
            size: 60,
            color: DreamyColors.textPrimaryColor(context),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '這次想找的主題',
          style: TextStyle(color: DreamyColors.textSubColor(context)),
        ),
        const SizedBox(height: 2),
        Text(
          '找個活動伴',
          style: TextStyle(
            color: DreamyColors.textSubColor(context),
            fontSize: AppFontSize.small,
          ),
        ),
        const SizedBox(height: 4),
        Text(topic, style: Theme.of(context).textTheme.headlineSmall),
      ],
    ),
  );

  Widget _eventHeader(BuildContext context) {
    final event = card['event'] is Map
        ? Map<String, dynamic>.from(card['event'] as Map)
        : <String, dynamic>{};
    final schedule = formatEventProposalSchedule(event);
    final date = RegExp(r'^\d{4}/(\d{2})/(\d{2})').firstMatch(schedule);
    return Container(
      key: const ValueKey('hub-event-header'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          DreamyColors.brand(context).withValues(alpha: 0.10),
          DreamyColors.surface(context),
        ),
        border: Border(bottom: BorderSide(color: DreamyColors.border(context))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: DreamyColors.surface(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: DreamyColors.border(context)),
                ),
                child: date == null
                    ? Icon(
                        Icons.event_outlined,
                        size: 32,
                        color: DreamyColors.textPrimaryColor(context),
                      )
                    : Column(
                        children: [
                          Text('${int.parse(date.group(1)!)} 月'),
                          Text(
                            date.group(2)!,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  '活動邀請',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            '找個活動伴',
            style: TextStyle(
              color: DreamyColors.textSubColor(context),
              fontSize: AppFontSize.small,
            ),
          ),
          const SizedBox(height: 6),
          EventProposalDetails(
            event: event,
            foregroundColor: DreamyColors.textPrimaryColor(context),
          ),
        ],
      ),
    );
  }

  Widget _decisionButtons(
    BuildContext context,
    bool disabled,
    String accept,
    String decline,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final primary = FilledButton(
        onPressed: disabled ? null : () => onDecision('accept'),
        style: FilledButton.styleFrom(
          backgroundColor: DreamyColors.brand(context),
          foregroundColor:
              ThemeData.estimateBrightnessForColor(
                    DreamyColors.brand(context),
                  ) ==
                  Brightness.dark
              ? Colors.white
              : const Color(0xff1b2420),
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: Text(accept, textAlign: TextAlign.center),
      );
      final secondary = OutlinedButton(
        onPressed: disabled ? null : () => onDecision('decline'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: Text(decline, textAlign: TextAlign.center),
      );
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      if (constraints.maxWidth < 260 * scale) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [primary, const SizedBox(height: 8), secondary],
        );
      }
      return Row(
        children: [
          Expanded(child: secondary),
          const SizedBox(width: 12),
          Expanded(child: primary),
        ],
      );
    },
  );

  Widget _buildCompact(
    BuildContext context, {
    required bool event,
    required Color color,
    required String topic,
  }) {
    final title = event
        ? '${(card['event'] as Map?)?['title'] ?? '找個活動伴'}'
        : topic.isNotEmpty
        ? topic
        : '認識新朋友';
    return GlassCard(
      radius: 22,
      padding: const EdgeInsets.all(16),
      onTap: onExpand,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            event
                ? Icons.event_outlined
                : topic.isNotEmpty
                ? _topicIcon(topic)
                : Icons.person_outline_rounded,
            color: color,
            size: 26,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  hubStatusLabel(card),
                  style: TextStyle(color: DreamyColors.textSubColor(context)),
                ),
                if (onExpand != null)
                  TextButton(onPressed: onExpand, child: const Text('查看這張邀請')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
