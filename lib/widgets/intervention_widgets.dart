import 'package:dating_app/theme/app_typography.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../services/chat_service.dart';
import 'custom_widgets.dart';

/// 吉祥物圖檔對應（依 03_前端規格 §5）。
///
/// 寄件方 blocked 與所有豁免級刻意無圖（回傳空字串），
/// 由呼叫端決定略過圖片區。所有圖檔皆為本地資產，不使用任何 emoji。
String interventionMascotAsset(String? mascot) {
  switch (mascot) {
    case 'warning_sign':
      return 'assets/images/給 Sender的 - Warning .webp';
    case 'danger':
      return 'assets/images/給Sender的-Restricted .webp';
    case 'heart':
      return 'assets/images/otter_mascot_1.webp';
    default:
      return '';
  }
}

/// 寄件方冷卻狀態（restricted 60s ／ blocked 1800s）。
///
/// 寄件方在冷卻期間應看到輸入區顯示「冷卻中」與倒數，且不能送出。
class SenderCooldownController extends ChangeNotifier {
  Timer? _timer;
  DateTime? _cooldownUntil;
  int _remainingSeconds = 0;

  bool get isCooling => _remainingSeconds > 0;
  int get remainingSeconds => _remainingSeconds;

  String get label {
    final s = _remainingSeconds;
    final mm = (s ~/ 60).toString().padLeft(2, '0');
    final ss = (s % 60).toString().padLeft(2, '0');
    return '冷卻中 $mm:$ss';
  }

  @visibleForTesting
  static int secondsRemainingBetween(DateTime until, DateTime now) {
    final millisecondsLeft = until.difference(now).inMilliseconds;
    return millisecondsLeft <= 0 ? 0 : (millisecondsLeft + 999) ~/ 1000;
  }

  void start(int seconds) {
    _timer?.cancel();
    if (seconds <= 0) {
      _cooldownUntil = null;
      _remainingSeconds = 0;
      notifyListeners();
      return;
    }
    _cooldownUntil = DateTime.now().add(Duration(seconds: seconds));
    _remainingSeconds = seconds;
    notifyListeners();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final until = _cooldownUntil;
      if (until == null) {
        stop();
        return;
      }
      final left = secondsRemainingBetween(until, DateTime.now());
      if (left <= 0) {
        stop();
      } else {
        _remainingSeconds = left;
        notifyListeners();
      }
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _cooldownUntil = null;
    _remainingSeconds = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// 收件方安全資訊卡（對話流內）。
///
/// 依指令旗標在兩段式（有回饋按鈕）與單段式（直接顯示行動）之間切換，
/// 完全由後端 directive 驅動，不寫死文案。
class ReceiverSafetyCard extends StatefulWidget {
  final InterventionDirective directive;
  final FutureOr<void> Function(String feedback)? onSubmitFeedback;
  final FutureOr<void> Function(String text)? onSubmitReport;
  final FutureOr<void> Function(InterventionActionOption option)? onAction;
  final VoidCallback? onDismiss;

  const ReceiverSafetyCard({
    super.key,
    required this.directive,
    this.onSubmitFeedback,
    this.onSubmitReport,
    this.onAction,
    this.onDismiss,
  });

  @override
  State<ReceiverSafetyCard> createState() => _ReceiverSafetyCardState();
}

class _ReceiverSafetyCardState extends State<ReceiverSafetyCard> {
  late bool _expanded;
  bool _submittingFeedback = false;
  bool _submittingReport = false;
  bool _reportSubmitted = false;
  bool _feedbackSubmitted = false;
  String _feedbackChoice = '';
  final TextEditingController _reportController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // 有回饋按鈕採兩段式，否則（含所有已豁免）行動直接顯示。
    _expanded = !widget.directive.showFeedbackButtons;
  }

  @override
  void dispose() {
    _reportController.dispose();
    super.dispose();
  }

  Future<void> _submit(String choice) async {
    final handler = widget.onSubmitFeedback;
    if (handler == null || _submittingFeedback) return;
    setState(() {
      _feedbackChoice = choice;
      _submittingFeedback = true;
      _feedbackSubmitted = true;
      _expanded = choice == 'uncomfortable';
    });
    try {
      await handler(choice);
    } catch (_) {
      if (mounted) {
        setState(() {
          _feedbackChoice = '';
          _feedbackSubmitted = false;
          _expanded = !widget.directive.showFeedbackButtons;
        });
      }
    } finally {
      if (mounted) setState(() => _submittingFeedback = false);
    }
  }

  Future<void> _submitReport() async {
    final handler = widget.onSubmitReport;
    final text = _reportController.text.trim();
    if (handler == null || _submittingReport || text.isEmpty) return;
    setState(() => _submittingReport = true);
    try {
      await handler(text);
      _reportController.clear();
      final hasActionButtons = widget.directive.showOptions &&
          widget.directive.actionOptions.isNotEmpty;
      if (hasActionButtons) {
        if (mounted) setState(() => _reportSubmitted = true);
      } else {
        widget.onDismiss?.call();
      }
    } catch (_) {
      // 錯誤提示由 caller 顯示；這裡只負責保留卡片與已輸入的文字讓使用者重試。
    } finally {
      if (mounted) setState(() => _submittingReport = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.directive;
    if (d.suppressed) return const SizedBox.shrink();

    final mascotAsset = interventionMascotAsset(d.mascot);
    final titleText = d.title ?? d.body ?? '';
    final bodyText = d.title != null && d.body != null ? d.body! : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: GlassCard(
        radius: 16,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (mascotAsset.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, top: 2),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset(
                        mascotAsset,
                        width: 36,
                        height: 36,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) => Icon(
                          Icons.shield_outlined,
                          size: 24,
                          color: DreamyColors.brand(context),
                        ),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 8, top: 2),
                    child: Icon(
                      Icons.shield_outlined,
                      size: 22,
                      color: DreamyColors.brand(context),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (titleText.isNotEmpty)
                        Text(
                          titleText,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      if (bodyText != null && bodyText.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            bodyText,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ),
                if (!d.showFeedbackButtons && widget.onDismiss != null)
                  IconButton(
                    tooltip: '關閉提示',
                    onPressed: widget.onDismiss,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    color: DreamyColors.textSubColor(context),
                  ),
              ],
            ),
            if (d.showFeedbackButtons && !_feedbackSubmitted) ...[
              const SizedBox(height: 8),
              Text(
                '這則訊息讓你不舒服嗎？',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Row(
                children: [
                  _ChoiceChip(
                    label: '沒問題',
                    selected: _feedbackChoice == 'comfortable',
                    onTap: _submittingFeedback
                        ? null
                        : () => _submit('comfortable'),
                  ),
                  const SizedBox(width: 8),
                  _ChoiceChip(
                    label: '有問題',
                    selected: _feedbackChoice == 'uncomfortable',
                    onTap: _submittingFeedback
                        ? null
                        : () => _submit('uncomfortable'),
                  ),
                ],
              ),
            ],
            if (_feedbackSubmitted) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 18,
                    color: DreamyColors.brand(context),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _submittingFeedback
                          ? '已選擇${_feedbackChoice == 'comfortable' ? '「沒問題」' : '「有問題」'}，正在送出'
                          : '已收到你的回覆',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: DreamyColors.textSubColor(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (!_submittingFeedback && widget.onDismiss != null)
                    IconButton(
                      tooltip: '關閉提示',
                      onPressed: widget.onDismiss,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      color: DreamyColors.textSubColor(context),
                    ),
                ],
              ),
            ],
            if (_expanded) ...[
              const SizedBox(height: 6),
              if (d.showOptions &&
                  d.actionOptions.isNotEmpty &&
                  widget.onAction != null) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final option in d.actionOptions)
                      _ActionChip(
                        label: option.label,
                        onTap: () {
                          widget.onAction!(option);
                        },
                      ),
                  ],
                ),
              ],
              if (d.allowReportText) ...[
                const SizedBox(height: 8),
                if (_reportSubmitted) ...[
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 18,
                        color: DreamyColors.brand(context),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '已送出',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: DreamyColors.textSubColor(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  Text(
                    '想補充說明嗎？（選填）',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SystemInputField(
                          controller: _reportController,
                          enabled: !_submittingReport,
                          minLines: 1,
                          maxLines: 3,
                          maxLength: 2000,
                          hint: '例如：他一直問我住哪…',
                        ),
                      ),
                      const SizedBox(width: 6),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: GlowButton(
                          onPressed: _submittingReport ? null : _submitReport,
                          height: 34,
                          radius: 16,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: _submittingReport
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text(
                                  '送出',
                                  style: TextStyle(fontSize: AppFontSize.medium),
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// A receiver safety card that stays visible until the user closes it.
/// A genuinely new intervention can replace the current card by changing its id.
class TransientReceiverSafetyCard extends StatefulWidget {
  final String interventionId;
  final InterventionDirective directive;
  final VoidCallback onDismiss;
  final FutureOr<void> Function(String feedback)? onSubmitFeedback;
  final FutureOr<void> Function(String text)? onSubmitReport;
  final FutureOr<void> Function(InterventionActionOption option)? onAction;

  const TransientReceiverSafetyCard({
    super.key,
    required this.interventionId,
    required this.directive,
    required this.onDismiss,
    this.onSubmitFeedback,
    this.onSubmitReport,
    this.onAction,
  });

  @override
  State<TransientReceiverSafetyCard> createState() =>
      _TransientReceiverSafetyCardState();
}

class _TransientReceiverSafetyCardState
    extends State<TransientReceiverSafetyCard> {
  Future<void> _submitFeedback(String feedback) async {
    final handler = widget.onSubmitFeedback;
    if (handler == null) return;
    await handler(feedback);
  }

  @override
  Widget build(BuildContext context) {
    return ReceiverSafetyCard(
      key: ValueKey<String>('receiver-card-${widget.interventionId}'),
      directive: widget.directive,
      onSubmitFeedback: widget.onSubmitFeedback == null
          ? null
          : _submitFeedback,
      onSubmitReport: widget.onSubmitReport,
      onAction: widget.onAction,
      onDismiss: widget.onDismiss,
    );
  }
}

/// 寄件方反思 banner（warning 正常／所有已豁免級共用）。
///
/// 一行高，位於輸入欄上方且不擋輸入；已豁免提示可由呼叫端提供關閉按鈕。
class SenderReflectionBanner extends StatelessWidget {
  final InterventionDirective directive;
  final VoidCallback? onDismiss;

  const SenderReflectionBanner({
    super.key,
    required this.directive,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    if (directive.suppressed) return const SizedBox.shrink();
    final text = directive.body ?? directive.title ?? '';
    if (text.isEmpty) return const SizedBox.shrink();
    final mascotAsset = interventionMascotAsset(directive.mascot);
    final showMascot = mascotAsset.isNotEmpty && !directive.sanctionExempted;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: DreamyColors.brand(context).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: DreamyColors.brand(context).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          if (showMascot)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Image.asset(
                mascotAsset,
                width: 28,
                height: 28,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) =>
                    const SizedBox.shrink(),
              ),
            ),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: AppFontSize.medium,
                color: DreamyColors.textPrimaryColor(context),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              tooltip: '關閉提示',
              onPressed: onDismiss,
              icon: const Icon(Icons.close_rounded),
              iconSize: 18,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              color: DreamyColors.textSubColor(context),
            ),
        ],
      ),
    );
  }
}

/// 寄件方跳窗（restricted／blocked 正常施加）。
///
/// 必須處理才能繼續；blocked 級刻意不放吉祥物。
/// 冷卻倒數由聊天室底部輸入區依 `/state` 統一管理，modal 本身不鎖按鈕。
class SenderInterventionModal extends StatefulWidget {
  final InterventionDirective directive;
  final Future<void> Function(String appealText)? onSubmitAppeal;

  const SenderInterventionModal({
    super.key,
    required this.directive,
    this.onSubmitAppeal,
  });

  @override
  State<SenderInterventionModal> createState() =>
      _SenderInterventionModalState();
}

class _SenderInterventionModalState extends State<SenderInterventionModal> {
  final TextEditingController _appealController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _appealController.dispose();
    super.dispose();
  }

  bool get _canConfirm => !_submitting;

  Future<void> _confirm() async {
    if (!_canConfirm) return;
    final text = _appealController.text.trim();
    final handler = widget.onSubmitAppeal;
    if (handler == null || text.isEmpty) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    setState(() => _submitting = true);
    try {
      await handler(text);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.directive;
    final mascotAsset = interventionMascotAsset(d.mascot);
    // 寄件方 blocked 與豁免級不放圖（豁免本來就不會是 modal）。
    final showMascot = mascotAsset.isNotEmpty && d.mascot != null;
    return AlertDialog(
      backgroundColor: DreamyColors.surface(context),
      title: Text(d.title ?? ''),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showMascot)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: double.infinity,
                    height: 140,
                    child: Image.asset(
                      mascotAsset,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            if ((d.body ?? '').isNotEmpty)
              Text(d.body!, style: Theme.of(context).textTheme.bodyMedium),
            if (d.allowReportText) ...[
              const SizedBox(height: 12),
              Text(
                '如果覺得是誤判，可以說明情況。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: DreamyColors.textSubColor(context),
                ),
              ),
              const SizedBox(height: 6),
              SystemInputField(
                controller: _appealController,
                enabled: !_submitting,
                minLines: 2,
                maxLines: 4,
                maxLength: 2000,
                hint: '例如：我們認識很久了，這只是我們平常的說話方式…',
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _canConfirm ? () => Navigator.of(context).pop() : null,
          child: const Text('確認'),
        ),
        if (d.allowReportText)
          ElevatedButton(
            onPressed: _canConfirm ? _confirm : null,
            child: _submitting
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('送出說明'),
          ),
      ],
    );
  }
}

/// 收件方環境圖示（observation）。
///
/// 極小、在聊天室角落、無互動元件、不擋操作。
class AmbientSafetyIcon extends StatelessWidget {
  final InterventionDirective directive;

  const AmbientSafetyIcon({super.key, required this.directive});

  @override
  Widget build(BuildContext context) {
    if (directive.suppressed) return const SizedBox.shrink();
    final text = directive.body ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.shield_outlined,
            size: 14,
            color: DreamyColors.textSubColor(context),
          ),
          if (text.isNotEmpty) ...[
            const SizedBox(width: 4),
            Text(
              text,
              style: TextStyle(
                fontSize: AppFontSize.small,
                color: DreamyColors.textSubColor(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const _ChoiceChip({required this.label, required this.selected, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? DreamyColors.brand(context).withValues(alpha: 0.18)
              : DreamyColors.surface2(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? DreamyColors.brand(context)
                : DreamyColors.border(context).withValues(alpha: 0.5),
            width: selected ? 1.2 : 0.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 16,
              color: selected
                  ? DreamyColors.brand(context)
                  : DreamyColors.textSubColor(context),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: AppFontSize.medium,
                color: DreamyColors.textPrimaryColor(context),
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _ActionChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: DreamyColors.surface2(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: DreamyColors.border(context).withValues(alpha: 0.5),
            width: 0.5,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppFontSize.medium,
            color: DreamyColors.textPrimaryColor(context),
          ),
        ),
      ),
    );
  }
}
