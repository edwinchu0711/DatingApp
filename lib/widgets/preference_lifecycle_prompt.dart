import 'dart:async';
import 'package:flutter/material.dart';
import '../pages/preference_lifecycle_page.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/memory_cache_events.dart';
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

  Future<void> _check() async {
    try {
      final source = await _api.getPreferenceSource(widget.userId);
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
        builder: (_) =>
            PreferenceLifecyclePage(userId: widget.userId, api: _api),
      ),
    );
    if (mounted && _scope.current) await _check();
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
                    Text(_error ?? '目前記錄的偏好需要本人確認完整集合。不會自動遷移，也不阻擋你搜尋。'),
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
