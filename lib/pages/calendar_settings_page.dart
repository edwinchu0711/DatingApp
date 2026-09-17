import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/calendar_repository.dart';
import '../theme/app_typography.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/google_calendar_connection_card.dart';

class CalendarSettingsPage extends StatefulWidget {
  const CalendarSettingsPage({super.key, required this.userId, this.api});

  final String userId;
  final AyueV3ApiService? api;

  @override
  State<CalendarSettingsPage> createState() => _CalendarSettingsPageState();
}

class _CalendarSettingsPageState extends State<CalendarSettingsPage> {
  late final CalendarRepository _calendarRepository = widget.api == null
      ? CalendarRepository.instance
      : CalendarRepository(api: widget.api, persistCache: false);
  bool _loading = true;
  bool _saving = false;
  bool _ayueCalendarAccess = true;

  bool get _canChange => !_loading && !_saving && !AppSession.instance.readOnly;

  @override
  void initState() {
    super.initState();
    AppSession.instance.addListener(_sessionChanged);
    _load();
  }

  void _sessionChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (AppSession.instance.readOnly) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final enabled = await _calendarRepository.loadAccess(widget.userId);
      if (!mounted) return;
      setState(() => _ayueCalendarAccess = enabled);
    } catch (error) {
      if (mounted) _showError('無法讀取行事曆設定：$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setAyueCalendarAccess(bool enabled) async {
    if (!_canChange) return;
    final previous = _ayueCalendarAccess;
    setState(() {
      _ayueCalendarAccess = enabled;
      _saving = true;
    });
    try {
      final saved = await _calendarRepository.updateAccess(
        userId: widget.userId,
        enabled: enabled,
      );
      if (!mounted) return;
      setState(() => _ayueCalendarAccess = saved);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(saved ? '已允許阿月讀取行事曆。' : '阿月已無法讀取你的行事曆。')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _ayueCalendarAccess = previous);
      _showError('無法更新行事曆設定：$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    AppSession.instance.removeListener(_sessionChanged);
    if (widget.api != null) _calendarRepository.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('行事曆設定')),
      body: DreamyBackground(
        child: SafeArea(
          top: false,
          child: ListView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              GlassCard(
                radius: 18,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: SwitchListTile(
                  key: const Key('calendar_settings_ayue_access'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '允許阿月讀取行事曆',
                    style: TextStyle(
                      color: DreamyColors.textPrimaryColor(context),
                      fontSize: AppFontSize.medium,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '開啟後，原本能查詢行事曆的阿月功能，也可讀取已連接的 Google 行程。',
                    style: TextStyle(
                      color: DreamyColors.textSubColor(context),
                      fontSize: AppFontSize.small,
                      height: 1.35,
                    ),
                  ),
                  value: _ayueCalendarAccess,
                  onChanged: _canChange ? _setAyueCalendarAccess : null,
                  secondary: _saving || _loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.smart_toy_outlined),
                ),
              ),
              const SizedBox(height: 14),
              GoogleCalendarConnectionCard(userId: widget.userId),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'Google 行程依然是唯讀；阿月不會新增、修改或刪除 Google 日曆內容。',
                  style: TextStyle(
                    color: DreamyColors.textSubColor(context),
                    fontSize: AppFontSize.small,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
