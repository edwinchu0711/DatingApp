import 'dart:convert';
import 'package:flutter/material.dart';
import '../app_session.dart';
import 'app_voice_interaction.dart';
import 'app_voice_models.dart';
import 'app_voice_scope.dart';

typedef AppVoiceSurfaceActionHandler =
    Future<AppVoiceActionResult> Function(
      AppVoiceAction action,
      AppVoiceTarget? target,
    );

/// A route-owned, bounded snapshot. Polling unchanged data preserves references.
class AppVoiceSurface extends StatefulWidget {
  const AppVoiceSurface({
    super.key,
    required this.ownerId,
    required this.scope,
    required this.targets,
    required this.actions,
    required this.child,
    this.ready = true,
    this.autoSelectSingle = false,
    this.screenContent = const <String, dynamic>{},
    this.onVoiceAction,
  });
  final String ownerId, scope;
  final List<AppVoiceTarget> targets;
  final List<String> actions;
  final bool ready, autoSelectSingle;
  final Map<String, dynamic> screenContent;
  final AppVoiceSurfaceActionHandler? onVoiceAction;
  final Widget child;
  @override
  State<AppVoiceSurface> createState() => _AppVoiceSurfaceState();
}

class _AppVoiceSurfaceState extends State<AppVoiceSurface>
    implements AppVoiceTargetScope {
  static int _sequence = 0;
  late final String _surface = 'surface-${++_sequence}';
  late final int _epoch = AppSession.instance.epoch;
  int _revision = 0;
  String _signature = '';
  List<AppVoiceTarget> _targets = [];
  String? _selectedKey;
  ModalRoute<dynamic>? _route;
  bool _tickerModeEnabled = true;

  @override
  bool get isCurrent =>
      mounted &&
      _route?.isCurrent == true &&
      _tickerModeEnabled &&
      AppSession.instance.epoch == _epoch &&
      AppSession.instance.userId == widget.ownerId;

  void _refreshSnapshot() {
    final signature = jsonEncode([
      widget.ownerId,
      widget.scope,
      widget.ready,
      widget.actions,
      widget.screenContent,
      for (final item in widget.targets.take(20))
        [item.key, item.localId, item.namespace, item.revision, item.toJson()],
    ]);
    if (signature == _signature) return;
    _signature = signature;
    _revision++;
    _targets = [
      for (final (index, item) in widget.targets.take(20).indexed)
        item.withRef('$_surface-$_revision-${index + 1}'),
    ];
    if (!_targets.any((item) => item.key == _selectedKey)) _selectedKey = null;
    if (_targets.length == 1 && widget.autoSelectSingle) {
      _selectedKey = _targets.single.key;
    }
  }

  void _changed() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppVoiceScopeRegistry.instance.navigationChanged();
    });
  }

  @override
  void initState() {
    super.initState();
    _refreshSnapshot();
    AppVoiceScopeRegistry.instance.register(this);
    AppSession.instance.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant AppVoiceSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = _revision;
    _refreshSnapshot();
    if (previous != _revision) _changed();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _tickerModeEnabled = TickerMode.valuesOf(context).enabled;
    _changed();
  }

  @override
  void dispose() {
    AppSession.instance.removeListener(_changed);
    AppVoiceScopeRegistry.instance.unregister(this);
    super.dispose();
  }

  @override
  AppVoicePageContext get voiceContext => AppVoicePageContext(
    scope: widget.scope,
    revision: _revision,
    featureStatus: <String, dynamic>{
      'surface_action_handler': widget.onVoiceAction != null,
    },
    screen: {
      'surface_id': _surface,
      'ready': widget.ready && isCurrent,
      'items': [for (final item in _targets) item.toJson()],
      'selected_ref':
          _targets.where((e) => e.key == _selectedKey).firstOrNull?.ref ?? '',
      'available_actions': widget.actions,
      'truncated': widget.targets.length > _targets.length,
      if (widget.screenContent.isNotEmpty) 'content': widget.screenContent,
    },
  );
  @override
  AppVoiceTarget? resolveTarget(String ref) => !isCurrent || !widget.ready
      ? null
      : _targets.where((item) => item.ref == ref).firstOrNull;

  void select(String key) {
    if (!isCurrent || !widget.ready || !_targets.any((e) => e.key == key)) {
      return;
    }
    setState(() => _selectedKey = key);
    _changed();
  }

  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) async {
    if (action.baseRevision != _revision || action.scope != widget.scope) {
      return const AppVoiceActionResult.failure(
        '畫面項目已更新，請重新選擇。',
        errorCode: 'stale_target',
      );
    }
    final ref = '${action.arguments['target_ref'] ?? ''}';
    final item = ref.isEmpty ? null : resolveTarget(ref);
    if (ref.isNotEmpty && item == null) {
      return const AppVoiceActionResult.failure(
        '畫面項目已更新，請重新選擇。',
        errorCode: 'stale_target',
      );
    }
    if (action.intent != 'ui.target.select') {
      if (!widget.actions.contains(action.intent) ||
          (item != null && !item.actions.contains(action.intent))) {
        return const AppVoiceActionResult.failure(
          '目前畫面不支援這個操作。',
          errorCode: 'unsupported',
        );
      }
      final handler = widget.onVoiceAction;
      if (handler == null) {
        return const AppVoiceActionResult.failure(
          '目前畫面不支援這個操作。',
          errorCode: 'unsupported',
        );
      }
      return handler(action, item);
    }
    if (item == null) {
      return const AppVoiceActionResult.failure(
        '請先指定目前畫面的項目。',
        errorCode: 'ambiguous_target',
      );
    }
    select(item.key);
    return AppVoiceActionResult.success(
      '已選取${item.label}。',
      data: {'selected': item.toJson()},
    );
  }

  @override
  Widget build(BuildContext context) => _SurfaceSelection(
    selectedKey: _selectedKey,
    targetRefs: <String, String>{
      for (final target in _targets) target.key: target.ref,
    },
    select: select,
    child: widget.child,
  );
}

class _SurfaceSelection extends InheritedWidget {
  const _SurfaceSelection({
    required this.selectedKey,
    required this.targetRefs,
    required this.select,
    required super.child,
  });
  final String? selectedKey;
  final Map<String, String> targetRefs;
  final ValueChanged<String> select;
  @override
  bool updateShouldNotify(_SurfaceSelection oldWidget) =>
      selectedKey != oldWidget.selectedKey ||
      targetRefs != oldWidget.targetRefs;
}

/// Selection is shared by touch and voice; nested action buttons keep their callbacks.
class AppVoiceTargetMarker extends StatelessWidget {
  const AppVoiceTargetMarker({
    super.key,
    required this.targetKey,
    required this.child,
  });
  final String targetKey;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final selection = context
        .dependOnInheritedWidgetOfExactType<_SurfaceSelection>();
    final selected = selection?.selectedKey == targetKey;
    final ref = selection?.targetRefs[targetKey] ?? '';
    return AppVoiceInteractionAnchor(
      anchorIds: <String>[if (ref.isNotEmpty) ref, 'voice.target.$targetKey'],
      child: Semantics(
        selected: selected,
        child: GestureDetector(
          onTap: () => selection?.select(targetKey),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : Colors.transparent,
                width: 2,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Registers a target's visual position without changing its tap behavior or
/// selected decoration. Useful for text fields and nested buttons.
class AppVoiceTargetAnchor extends StatelessWidget {
  const AppVoiceTargetAnchor({
    super.key,
    required this.targetKey,
    required this.child,
    this.additionalAnchorIds = const <String>[],
    this.textController,
  });

  final String targetKey;
  final Widget child;
  final List<String> additionalAnchorIds;
  final TextEditingController? textController;

  @override
  Widget build(BuildContext context) {
    final selection = context
        .dependOnInheritedWidgetOfExactType<_SurfaceSelection>();
    final ref = selection?.targetRefs[targetKey] ?? '';
    return AppVoiceInteractionAnchor(
      anchorIds: <String>[
        if (ref.isNotEmpty) ref,
        'voice.target.$targetKey',
        ...additionalAnchorIds,
      ],
      textController: textController,
      child: child,
    );
  }
}
