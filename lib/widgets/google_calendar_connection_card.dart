import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_session.dart';
import '../services/google_calendar_api_service.dart';
import '../services/google_calendar_connection_controller.dart';
import '../theme/app_typography.dart';
import 'custom_widgets.dart';

typedef GoogleCalendarAuthorizationLauncher = Future<bool> Function(Uri uri);

class GoogleCalendarConnectionCard extends StatefulWidget {
  const GoogleCalendarConnectionCard({
    super.key,
    required this.userId,
    this.standalone = true,
    this.controller,
    this.onSync,
    this.authorizationLauncher,
  });

  final String userId;
  final bool standalone;
  final GoogleCalendarConnectionController? controller;
  final Future<void> Function()? onSync;
  final GoogleCalendarAuthorizationLauncher? authorizationLauncher;

  @override
  State<GoogleCalendarConnectionCard> createState() =>
      _GoogleCalendarConnectionCardState();
}

class _GoogleCalendarConnectionCardState
    extends State<GoogleCalendarConnectionCard>
    with WidgetsBindingObserver {
  late GoogleCalendarConnectionController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppSession.instance.addListener(_changed);
    _attachController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStatus());
  }

  @override
  void didUpdateWidget(GoogleCalendarConnectionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _controller.removeListener(_changed);
      _attachController();
    }
    if (oldWidget.userId != widget.userId) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadStatus());
    }
  }

  void _attachController() {
    _controller =
        widget.controller ?? GoogleCalendarConnectionController.instance;
    _controller.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _loadStatus({bool force = false, bool sync = false}) async {
    if (!mounted || widget.userId.isEmpty) return;
    await _controller.ensureLoaded(widget.userId, force: force);
    if (!mounted) return;
    if (sync && _controller.connected) await widget.onSync?.call();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _controller.awaitingAuthorization) {
      unawaited(_loadStatus(force: true, sync: true));
    }
  }

  Future<bool> _launch(Uri uri) {
    final custom = widget.authorizationLauncher;
    if (custom != null) return custom(uri);
    return launchUrl(
      uri,
      mode: kIsWeb
          ? LaunchMode.platformDefault
          : LaunchMode.externalApplication,
    );
  }

  Future<void> _connect() async {
    try {
      final uri = await _controller.beginAuthorization(widget.userId);
      final launched = await _launch(uri);
      if (!launched) {
        _controller.authorizationLaunchFailed(widget.userId);
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('完成 Google 授權後，請回到 APP 檢查連線。')),
      );
    } on GoogleCalendarApiException catch (error) {
      _showError(error.displayMessage);
    } catch (_) {
      _showError('無法開啟 Google 授權頁面。');
    }
  }

  Future<void> _refresh() async {
    await _loadStatus(force: true, sync: true);
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Google 日曆斷開連線？'),
        content: const Text(
          '斷開後 APP 將刪除儲存的 Google 授權憑證，不再讀取你的行程。Google 日曆內的資料不會被修改。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('斷開'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _controller.disconnect(widget.userId);
      await widget.onSync?.call();
    } on GoogleCalendarApiException catch (error) {
      _showError(error.displayMessage);
    } catch (_) {
      _showError('無法斷開 Google 日曆，請稍後再試。');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppSession.instance.removeListener(_changed);
    _controller.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = _buildContent(context);
    if (!widget.standalone) return content;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      radius: 14,
      child: content,
    );
  }

  Widget _buildContent(BuildContext context) {
    final online = _controller.onlineFor(widget.userId);
    final status = widget.userId.isEmpty
        ? const GoogleCalendarConnectionStatus.disconnected()
        : _controller.status;
    final connected = status.state == GoogleCalendarConnectionState.connected;
    final reauth = status.state == GoogleCalendarConnectionState.reauthRequired;
    final unavailable =
        status.state == GoogleCalendarConnectionState.unavailable;
    final title = switch (status.state) {
      GoogleCalendarConnectionState.connected => 'Google 日曆已連接',
      GoogleCalendarConnectionState.reauthRequired => '需要重新授權 Google 日曆',
      GoogleCalendarConnectionState.unavailable => 'Google 日曆尚未開放',
      GoogleCalendarConnectionState.disconnected => '連接 Google 日曆',
    };
    final subtitle = !online
        ? '目前離線，恢復連線後才能檢查或授權。'
        : connected
        ? '只讀取主要日曆；APP 無法新增、修改或刪除 Google 行程。'
        : reauth
        ? '授權已失效，重新連接後才能繼續顯示行程。'
        : unavailable
        ? '伺服器尚未完成 Google OAuth 設定。'
        : '授權範圍僅限你擁有的 Google 日曆行程唯讀權限。';
    final error = _controller.errorMessage;

    return Padding(
      padding: widget.standalone
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: connected
                      ? const Color(0xFF34A853).withValues(alpha: 0.13)
                      : DreamyColors.brand(context).withValues(alpha: 0.12),
                ),
                child: Icon(
                  connected
                      ? Icons.event_available_outlined
                      : Icons.calendar_month_outlined,
                  size: 20,
                  color: connected
                      ? const Color(0xFF2E8B49)
                      : DreamyColors.brand(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: AppFontSize.medium,
                        fontWeight: FontWeight.w600,
                        color: DreamyColors.textPrimaryColor(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        height: 1.35,
                        fontSize: AppFontSize.small,
                        color: DreamyColors.textSubColor(context),
                      ),
                    ),
                    if (connected && status.lastSyncedAt != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        '上次同步：${_timeLabel(status.lastSyncedAt!.toLocal())}',
                        style: TextStyle(
                          fontSize: AppFontSize.small,
                          color: DreamyColors.textSubColor(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(
              error,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: AppFontSize.small,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: _controller.busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.end,
                    children: [
                      if (connected)
                        TextButton(
                          onPressed: online ? _disconnect : null,
                          child: const Text('斷開'),
                        ),
                      if (connected || _controller.awaitingAuthorization)
                        OutlinedButton.icon(
                          onPressed: online ? _refresh : null,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: Text(
                            connected
                                ? (widget.onSync == null ? '檢查狀態' : '同步')
                                : '檢查連線',
                          ),
                        )
                      else if (!unavailable)
                        FilledButton.icon(
                          onPressed: online ? _connect : null,
                          icon: const Icon(Icons.login_rounded, size: 17),
                          label: Text(reauth ? '重新授權' : '連接'),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  static String _timeLabel(DateTime value) {
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${value.month}/${value.day} ${twoDigits(value.hour)}:${twoDigits(value.minute)}';
  }
}
