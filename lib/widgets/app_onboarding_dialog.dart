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
      eyebrow: '第一步 · 先讓阿月知道你的需求',
      title: '先聊聊此刻的你',
      body:
          '你可以在一般對話說出最近想做的事，或直接說「幫我找人」。如果指定攝影、衝浪等主題，這次搜尋會直接用你剛說的主題，不必等近期情境更新。',
      tips: ['「和阿月聊聊」是聊天與提問的地方', '「阿月牽線」只整理人物、主題與活動牽線邀請'],
    ),
    _OnboardingStep(
      icon: Icons.favorite_rounded,
      eyebrow: '第二步 · 在牽線專區看清楚來源',
      title: '每次邀請都由你決定',
      body:
          '近期情境配對、這次指定主題，以及阿月主動找到的真實活動，會放在「阿月牽線」並各自標示來源。約會邀請卡則會出現在你和對方的雙人聊天室；配對首頁的「最近消息」只在需要你處理時提供入口。',
      tips: ['人物／主題／活動牽線邀請會在「阿月牽線」處理', '約會卡會留在你和對方的聊天室'],
    ),
    _OnboardingStep(
      icon: Icons.forum_rounded,
      eyebrow: '第三步 · 你決定是否認識',
      title: '卡住時，私下問阿月',
      body:
          '按下「請阿月介紹」或「有興趣」後，阿月才會詢問對方。等待對方時，你仍可稍後再找新的主動配對；收到別人的邀請也不會佔用你的主動次數。雙方同意後，再由你按按鈕開始聊天。',
      tips: ['搜尋進度會留在原本的聊天，結果入口會指向指定卡片', '每天最多 3 次主動介紹；阿月主動找到的活動另計 1 次'],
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
        constraints: const BoxConstraints(maxWidth: 390),
        child: GlassCard(
          radius: 24,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          color: DreamyColors.surface(context).withValues(alpha: 0.97),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'FOLKS FIELD GUIDE',
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.w600,
                      color: DreamyColors.textPrimaryColor(
                        context,
                      ).withValues(alpha: 0.5),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('跳過'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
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
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: DreamyColors.brand(
                          context,
                        ).withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        data.icon,
                        size: 24,
                        color: DreamyColors.textPrimaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      data.eyebrow,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: DreamyColors.textPrimaryColor(
                          context,
                        ).withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      data.title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: DreamyColors.textPrimaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      data.body,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.45,
                        color: DreamyColors.textPrimaryColor(
                          context,
                        ).withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 14),
                    ...data.tips.map(
                      (tip) => Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              size: 16,
                              color: DreamyColors.brand(context),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                tip,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: DreamyColors.textPrimaryColor(
                                    context,
                                  ).withValues(alpha: 0.8),
                                ),
                              ),
                            ),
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
