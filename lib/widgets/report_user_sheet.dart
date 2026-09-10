import 'package:dating_app/theme/app_typography.dart';
import 'package:flutter/material.dart';

import 'custom_widgets.dart';

const Map<String, String> kUserReportReasonLabels = <String, String>{
  'sexual_boundary': '性／身體界線',
  'coercion': '脅迫或強迫',
  'manipulation': '操控或欺騙',
  'harassment': '騷擾',
  'emotional_pressure': '情緒壓力',
  'other': '其他',
};

class UserReportDraft {
  final String reasonCategory;
  final String? detailText;

  const UserReportDraft({required this.reasonCategory, this.detailText});
}

Future<UserReportDraft?> showUserReportSheet(BuildContext context) {
  return showDialog<UserReportDraft>(
    context: context,
    barrierDismissible: true,
    builder: (_) => const UserReportSheet(),
  );
}

class UserReportSheet extends StatefulWidget {
  const UserReportSheet({super.key});

  @override
  State<UserReportSheet> createState() => _UserReportSheetState();
}

class _UserReportSheetState extends State<UserReportSheet> {
  final TextEditingController _detailController = TextEditingController();
  String? _selectedCategory;

  @override
  void dispose() {
    _detailController.dispose();
    super.dispose();
  }

  void _submit() {
    final category = _selectedCategory;
    if (category == null) return;
    final detail = _detailController.text.trim();
    Navigator.of(context).pop(
      UserReportDraft(
        reasonCategory: category,
        detailText: detail.isEmpty ? null : detail,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final availableHeight = MediaQuery.sizeOf(context).height * 0.86;
    return Dialog(
      key: const ValueKey<String>('user-report-dialog'),
      insetPadding: EdgeInsets.fromLTRB(20, 24, 20, 24 + keyboardInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 520, maxHeight: availableHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '檢舉使用者',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '關閉',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '請選擇最符合的原因。送出檢舉不會自動封鎖對方。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: DreamyColors.textSubColor(context),
                  ),
                ),
                const SizedBox(height: 14),
                RadioGroup<String>(
                  groupValue: _selectedCategory,
                  onChanged: (value) =>
                      setState(() => _selectedCategory = value),
                  child: Column(
                    children: [
                      for (final entry in kUserReportReasonLabels.entries)
                        RadioListTile<String>(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(entry.value),
                          value: entry.key,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                SystemInputField(
                  controller: _detailController,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 2000,
                  label: '補充說明（選填）',
                  hint: '請勿填寫密碼、地址等敏感資料',
                  fontSize: AppFontSize.medium,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _selectedCategory == null ? null : _submit,
                    child: const Text('送出檢舉'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
