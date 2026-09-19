import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/app_typography.dart';
import 'custom_widgets/dreamy_colors.dart';

/// Only used alongside visible posts. Empty/error states retain their retry UI.
class PostRefreshNotice extends StatefulWidget {
  const PostRefreshNotice({super.key, required this.onRetry});

  final VoidCallback? onRetry;

  @override
  State<PostRefreshNotice> createState() => _PostRefreshNoticeState();
}

class _PostRefreshNoticeState extends State<PostRefreshNotice> {
  Timer? _dismissTimer;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _dismissTimer = Timer(const Duration(seconds: 6), _dismiss);
  }

  void _dismiss() {
    _dismissTimer?.cancel();
    if (mounted && _visible) setState(() => _visible = false);
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 16, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.cloud_off_outlined,
            size: 17,
            color: DreamyColors.textSubColor(context),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '暫時無法更新，先顯示已載入的動態。',
              style: TextStyle(
                color: DreamyColors.textSubColor(context),
                fontSize: AppFontSize.small,
              ),
            ),
          ),
          TextButton(onPressed: widget.onRetry, child: const Text('重試')),
          IconButton(
            tooltip: '關閉提示',
            onPressed: _dismiss,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: const EdgeInsets.all(6),
            icon: Icon(
              Icons.close_rounded,
              size: 17,
              color: DreamyColors.textSubColor(context),
            ),
          ),
        ],
      ),
    );
  }
}
