import 'package:flutter/material.dart';

import '../widgets/custom_widgets.dart';

class AboutAppPage extends StatelessWidget {
  const AboutAppPage({super.key});

  static const _features = <_AboutFeature>[
    _AboutFeature(
      Icons.chat_bubble_outline_rounded,
      '阿月 AI 陪聊',
      '在聊天室裡和阿月聊聊近況，讓對話有一個可以回來的地方。',
    ),
    _AboutFeature(
      Icons.favorite_outline_rounded,
      '牽線邀請',
      '查看阿月整理的配對邀請，決定是否開啟下一段互動。',
    ),
    _AboutFeature(Icons.forum_outlined, '兩人聊天', '配對後和對方在兩人聊天室交流，慢慢認識彼此。'),
    _AboutFeature(
      Icons.mark_unread_chat_alt_outlined,
      '阿月悄悄話',
      '和阿月的獨立私聊，內容不會顯示給對方。',
    ),
    _AboutFeature(
      Icons.calendar_month_outlined,
      '約會行事曆',
      '整理約會安排與日曆連結，讓下一次見面更容易接續。',
    ),
    _AboutFeature(
      Icons.psychology_alt_outlined,
      '記憶可檢視與修正',
      '在「阿月記住的事」查看、修改或撤銷已確認的偏好與關係記憶。',
    ),
    _AboutFeature(Icons.dynamic_feed_outlined, '個人動態', '發布貼文，讓其他人從你的近況認識你。'),
    _AboutFeature(
      Icons.record_voice_over_outlined,
      '語音輔助',
      '支援的裝置可從設定開啟語音輔助，用說的探索 App 裡的功能。',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DreamyColors.background(context),
      appBar: AppBar(
        title: const Text('關於 App'),
        backgroundColor: DreamyColors.background(context),
        surfaceTintColor: Colors.transparent,
      ),
      body: DreamyBackground(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return ListView(
              physics: const ClampingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHero(context, constraints.maxWidth),
                        const SizedBox(height: 24),
                        _buildSectionHeading(context),
                        const SizedBox(height: 12),
                        _buildFeatureGrid(context, constraints.maxWidth),
                        const SizedBox(height: 24),
                        _buildClosingCard(context),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHero(BuildContext context, double availableWidth) {
    final wide = availableWidth >= 560;
    final text = Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          'Folks 深夜配對',
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: DreamyColors.brand(context),
            letterSpacing: 1.2,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '阿月陪你認識彼此。',
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Folks 把陪聊、牽線與日常整理放在同一個地方；阿月協助你依照自己的步調認識彼此。',
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.55),
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: wide ? WrapAlignment.start : WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: const [
            _AboutPill(label: '陪聊'),
            _AboutPill(label: '牽線'),
            _AboutPill(label: '整理'),
          ],
        ),
      ],
    );

    final mascot = Semantics(
      label: '阿月水獺插畫',
      image: true,
      child: Image.asset(
        'assets/images/otter_mascot_1.webp',
        width: wide ? 230 : 190,
        height: wide ? 230 : 190,
        fit: BoxFit.contain,
      ),
    );

    return GlassCard(
      radius: 30,
      padding: EdgeInsets.fromLTRB(wide ? 28 : 20, 22, wide ? 28 : 20, 22),
      child: wide
          ? Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: 16),
                mascot,
              ],
            )
          : Column(children: [mascot, const SizedBox(height: 8), text]),
    );
  }

  Widget _buildSectionHeading(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.auto_awesome_rounded, color: DreamyColors.brand(context)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '你可以在這裡做什麼',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 3),
              Text(
                '每一項功能都可以從 App 裡的入口逐步開始。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFeatureGrid(BuildContext context, double availableWidth) {
    final contentWidth = (availableWidth - 32).clamp(0.0, 760.0).toDouble();
    final wide = contentWidth >= 620;
    final cardWidth = wide ? (contentWidth - 12) / 2 : contentWidth;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final feature in _features)
          SizedBox(
            width: cardWidth,
            child: _buildFeatureCard(context, feature),
          ),
      ],
    );
  }

  Widget _buildFeatureCard(BuildContext context, _AboutFeature feature) {
    return GlassCard(
      key: ValueKey('about-feature-${feature.title}'),
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: DreamyColors.bubbleUser(context).withValues(alpha: .42),
              shape: BoxShape.circle,
            ),
            child: Icon(feature.icon, color: DreamyColors.brand(context)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  feature.title,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 5),
                Text(
                  feature.description,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(height: 1.45),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClosingCard(BuildContext context) {
    return GlassCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.favorite_border_rounded,
            color: DreamyColors.brand(context),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '想了解各入口的位置，可以回到設定查看使用說明；你也可以隨時回到這一頁重新認識阿月。',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutFeature {
  const _AboutFeature(this.icon, this.title, this.description);

  final IconData icon;
  final String title;
  final String description;
}

class _AboutPill extends StatelessWidget {
  const _AboutPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: DreamyColors.bubbleUser(context).withValues(alpha: .38),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: DreamyColors.brand(context).withValues(alpha: .4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: DreamyColors.textPrimaryColor(context),
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
