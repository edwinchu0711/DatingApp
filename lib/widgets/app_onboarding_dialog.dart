import 'package:flutter/material.dart';

import 'custom_widgets.dart';

Future<void> showAppOnboardingDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => const _AppOnboardingDialog(),
  );
}

class _OnboardingStep {
  final IconData icon;
  final String eyebrow;
  final String title;
  final String body;
  final List<String> tips;

  const _OnboardingStep({
    required this.icon,
    required this.eyebrow,
    required this.title,
    required this.body,
    required this.tips,
  });
}

class _AppOnboardingDialog extends StatefulWidget {
  const _AppOnboardingDialog();

  @override
  State<_AppOnboardingDialog> createState() => _AppOnboardingDialogState();
}

class _AppOnboardingDialogState extends State<_AppOnboardingDialog> {
  static const _steps = [
    _OnboardingStep(
      icon: Icons.nights_stay_rounded,
      eyebrow: '第一站 · 認識阿月',
      title: '先聊聊此刻的你',
      body: '到「心動對頻」找阿月聊天。近況、期待和相處節奏說得越自然，推薦就會越貼近你。',
      tips: ['也可以直接說「幫我找下一位」', '個性與價值觀資料可以之後慢慢補'],
    ),
    _OnboardingStep(
      icon: Icons.favorite_rounded,
      eyebrow: '第二站 · 回應牽線',
      title: '每次邀請都由你決定',
      body: '阿月提出人選後，你可以接受或婉拒。婉拒原因只用來改善推薦，不會轉述給對方。',
      tips: ['收到的邀請會出現在心動對頻頁', '雙方都接受後才會開啟聊天室'],
    ),
    _OnboardingStep(
      icon: Icons.forum_rounded,
      eyebrow: '第三站 · 聊天助攻',
      title: '卡住時，私下問阿月',
      body: '進入雙人聊天室後，可打開「阿月悄悄話」，請她觀察聊天或發起約會協調。共同表單會回到雙人聊天室顯示。',
      tips: ['阿月只根據已知互動提供建議', '你可以隨時回到個人頁調整設定'],
    ),
  ];

  int _step = 0;

  @override
  Widget build(BuildContext context) {
    final data = _steps[_step];
    final isLast = _step == _steps.length - 1;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: GlassCard(
          radius: 28,
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
          color: DreamyColors.surface(context).withValues(alpha: 0.97),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'FOLKS FIELD GUIDE',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      letterSpacing: 1.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('跳過'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0.06, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: Column(
                  key: ValueKey(_step),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: DreamyColors.brand(
                          context,
                        ).withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(
                        data.icon,
                        size: 32,
                        color: DreamyColors.textPrimaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      data.eyebrow,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      data.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      data.body,
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(height: 1.55),
                    ),
                    const SizedBox(height: 18),
                    ...data.tips.map(
                      (tip) => Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.check_circle_rounded, size: 18),
                            const SizedBox(width: 9),
                            Expanded(child: Text(tip)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: List.generate(
                  _steps.length,
                  (index) => Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      height: 4,
                      margin: EdgeInsets.only(
                        right: index == _steps.length - 1 ? 0 : 6,
                      ),
                      decoration: BoxDecoration(
                        color: index <= _step
                            ? DreamyColors.brand(context)
                            : DreamyColors.textPrimaryColor(
                                context,
                              ).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  if (_step > 0)
                    TextButton(
                      onPressed: () => setState(() => _step -= 1),
                      child: const Text('上一步'),
                    ),
                  const Spacer(),
                  ElevatedButton(
                    onPressed: () {
                      if (isLast) {
                        Navigator.pop(context);
                      } else {
                        setState(() => _step += 1);
                      }
                    },
                    child: Text(isLast ? '開始使用' : '下一步'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
