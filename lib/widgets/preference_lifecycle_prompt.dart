import 'dart:async';
import 'package:flutter/material.dart';
import '../pages/ayue_memory_page.dart';
import '../services/app_session.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/memory_cache_events.dart';
import '../services/memory_cache_repository.dart';
import '../services/preference_lifecycle_errors.dart';

/// First-use notice, never a requester eligibility/migration gate.
class PreferenceLifecyclePrompt extends StatefulWidget {
  final String userId;
  final Widget child;
  final AyueV3ApiService? api;
  const PreferenceLifecyclePrompt({
    super.key,
    required this.userId,
    required this.child,
    this.api,
  });
  @override
  State<PreferenceLifecyclePrompt> createState() =>
      _PreferenceLifecyclePromptState();
}

class _PreferenceLifecyclePromptState extends State<PreferenceLifecyclePrompt> {
  late final AyueV3ApiService _api;
  late final MemoryCacheScope _scope;
  bool _required = false, _dismissed = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _api = widget.api ?? AyueV3ApiService();
    _scope = MemoryCacheScope.capture(widget.userId);
    unawaited(_check());
  }

  Future<void> _check({bool forceRefresh = true}) async {
    try {
      if (AppSession.instance.readOnly) return;
      final source = await MemoryCacheRepository.instance.loadPreferenceSource(
        widget.userId,
        forceRefresh: forceRefresh,
        fetch: () => _api.getPreferenceSource(widget.userId),
      );
      if (!mounted || !_scope.current) return;
      setState(() {
        _required = source.confirmationRequired;
        _error = null;
      });
    } catch (e) {
      if (mounted && _scope.current) {
        setState(() => _error = preferenceErrorMessage(e));
      }
    }
  }

  Future<void> _open() async {
    if (!_scope.current) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AyueMemoryPage(userId: widget.userId, api: _api),
      ),
    );
    if (mounted && _scope.current) await _check(forceRefresh: false);
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      if (!_dismissed && _scope.current && (_required || _error != null))
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: SafeArea(
            child: Material(
              elevation: 8,
              borderRadius: BorderRadius.circular(16),
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error ?? '請確認目前記錄的喜歡與不喜歡是否完整。未經你確認，不會更新舊記錄，也不阻擋你搜尋。'),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: _open,
                          child: const Text('檢視完整偏好'),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _dismissed = true),
                          child: const Text('稍後再說'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
  @override
  void dispose() {
    if (widget.api == null) _api.dispose();
    super.dispose();
  }
}
