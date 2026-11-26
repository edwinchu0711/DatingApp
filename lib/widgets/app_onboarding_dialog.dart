import 'package:dating_app/theme/app_typography.dart';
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
  final String assetPath;
  final String eyebrow;
  final String title;
  final String body;
  final List<String> tips;

  const _OnboardingStep({
    required this.assetPath,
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
      assetPath: 'assets/images/navbar_messages.webp',
      eyebrow: '第一頁 · 底部導覽列：聊天',
      title: '聊天：回到聊天歷史',
      body: '點選底部的「聊天」圖示，就能回到你的聊天歷史，查看最近的對話與配對後的聊天室。從這裡可以繼續和對方聊天，也能重新打開已保存的對話。',
      tips: ['查看聊天歷史與最近對話', '點進聊天室即可繼續交流'],
    ),
    _OnboardingStep(
      assetPath: 'assets/images/navbar_heart.webp',
      eyebrow: '第二頁 · 底部導覽列：配對',
      title: '配對：和阿月聊聊',
      body: '點選底部的「配對」圖示，進入和阿月的聊天空間。你可以告訴阿月最近的狀態、想認識什麼樣的人，或直接請阿月幫你開始配對。',
      tips: ['大圓盤是進入阿月聊天的入口', '「阿月牽線」會整理人物、主題與活動邀請'],
    ),
    _OnboardingStep(
      assetPath: 'assets/images/otter_mascot_2.webp',
      eyebrow: '第三頁 · 阿月會持續陪你',
      title: '越聊越懂你，遇到機會就幫你牽線',
      body:
          '阿月會根據你在聊天中分享的近況，逐步更新對你的理解；當找到合適的機會，就會幫你和其他使用者配對。想找餐廳、景點、活動，或安排一起出門的地方，也只要直接問阿月就可以。',
      tips: ['分享近況，讓推薦慢慢變得更貼近你', '想找地點或活動時，直接問：「幫我找個地方」'],
    ),
    _OnboardingStep(
      assetPath: 'assets/images/navbar_profile.webp',
      eyebrow: '第四頁 · 底部導覽列：個人',
      title: '個人：更新你的資料',
      body:
          '點選底部的「個人」圖示，查看並更新自己的個人資料、照片、興趣與公開資訊。資料越貼近現在的你，阿月越能提供合適的理解與建議。右側的「設定」圖示則可回看使用說明、管理通知與帳號設定。',
      tips: ['隨時更新照片、興趣與個人介紹', '設定頁可以管理通知、帳號與使用說明'],
    ),
    _OnboardingStep(
      assetPath: 'assets/images/whisper.webp',
      eyebrow: '第五頁 · 聊天室右上角：悄悄話',
      title: '悄悄話：需要時，讓阿月陪你社交',
      body:
          '和其他使用者聊天時，點選聊天室右上角的「悄悄話」圖示，就能開啟只有你看得到的阿月悄悄話。你可以請阿月幫忙想開場、理解互動、整理下一步，也可以一起規劃約會與活動。',
      tips: ['悄悄話內容不會顯示給對方', '可請阿月協助社交與安排活動'],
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
        constraints: BoxConstraints(
          maxWidth: 390,
          maxHeight: MediaQuery.sizeOf(context).height - 48,
        ),
        child: SingleChildScrollView(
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
                        fontSize: AppFontSize.small,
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
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.asset(
                            data.assetPath,
                            fit: BoxFit.contain,
                            semanticLabel: data.title,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        data.eyebrow,
                        style: TextStyle(
                          fontSize: AppFontSize.small,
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
                          fontSize: AppFontSize.large,
                          fontWeight: FontWeight.bold,
                          color: DreamyColors.textPrimaryColor(context),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        data.body,
                        style: TextStyle(
                          fontSize: AppFontSize.medium,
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
                                    fontSize: AppFontSize.small,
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
      ),
    );
  }
}
