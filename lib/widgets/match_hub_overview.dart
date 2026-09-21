import 'package:flutter/material.dart';
import 'custom_widgets.dart';

class MatchHubOverview extends StatelessWidget {
  const MatchHubOverview({
    super.key,
    required this.pending,
    required this.waiting,
    required this.connected,
    this.remaining,
  });
  final int pending, waiting, connected;
  final int? remaining;
  @override
  Widget build(BuildContext context) {
    final accent = DreamyColors.brand(context);
    return Container(
      key: const ValueKey('match-hub-overview'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(accent, const Color(0xff153f3c), .58)!,
            Color.lerp(accent, const Color(0xff285d52), .42)!,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: .14),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.connect_without_contact_rounded,
                  color: Color(0xffddf5e5),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  '阿月為你牽一條線',
                  style: TextStyle(
                    color: Color(0xffdef2e8),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            '讓相遇，多一點共鳴',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              height: 1.3,
              fontWeight: FontWeight.w700,
              letterSpacing: .5,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '先看看彼此的契合點，再決定是否認識。',
            style: TextStyle(
              color: Color(0xffdfebe6),
              fontSize: 13,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .09),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                _count('待你回覆', pending),
                _divider(),
                _count('等待對方', waiting),
                _divider(),
                _count('已建立連結', connected),
              ],
            ),
          ),
          if (remaining != null) ...[
            const SizedBox(height: 12),
            Text(
              '今天還能主動找 $remaining 位 · 收到邀請不佔次數',
              style: const TextStyle(
                color: Color(0xffdeebe3),
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _count(String label, int count) => Expanded(
    child: Column(
      children: [
        Text(
          '$count',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xffdeebe3),
            fontSize: 11,
            height: 1.3,
          ),
        ),
      ],
    ),
  );
  Widget _divider() => Container(
    height: 28,
    width: 1,
    color: Colors.white.withValues(alpha: .16),
  );
}

class HubSectionHeading extends StatelessWidget {
  const HubSectionHeading({
    super.key,
    required this.title,
    required this.count,
    this.expanded,
    this.onTap,
    this.icon = Icons.inbox_outlined,
  });
  final String title;
  final int count;
  final bool? expanded;
  final VoidCallback? onTap;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(
            children: [
              Icon(icon, size: 19, color: DreamyColors.brand(context)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: DreamyColors.surface2(context),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$count',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
              if (expanded != null) ...[
                const SizedBox(width: 6),
                Icon(
                  expanded! ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
