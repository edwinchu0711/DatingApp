import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_voice/ayue_voice_script_preferences.dart';
import '../theme/app_typography.dart';
import '../widgets/custom_widgets.dart';

class AyueVoiceScriptPage extends StatefulWidget {
  const AyueVoiceScriptPage({super.key});

  @override
  State<AyueVoiceScriptPage> createState() => _AyueVoiceScriptPageState();
}

class _LineDraft {
  static int _uidCounter = 0;

  final String uid;
  final TextEditingController text;
  final TextEditingController query;
  final TextEditingController afterMatch;
  AyueVoiceScriptLineAction action;

  _LineDraft({
    required this.text,
    required this.query,
    required this.afterMatch,
    this.action = AyueVoiceScriptLineAction.none,
  }) : uid = 'line-${_uidCounter++}';
  // 依建構順序產生唯一識別，排序重組時保持穩定。
  void dispose() {
    text.dispose();
    query.dispose();
    afterMatch.dispose();
  }
}

class _AyueVoiceScriptPageState extends State<AyueVoiceScriptPage> {
  bool _enabled = false;
  bool _loaded = false;
  final List<_LineDraft> _drafts = <_LineDraft>[];
  late final TextEditingController _fakeReason;
  late final TextEditingController _ayueReply;

  @override
  void initState() {
    super.initState();
    _fakeReason = TextEditingController();
    _ayueReply = TextEditingController();
    _restore();
  }

  @override
  void dispose() {
    for (final draft in _drafts) {
      draft.dispose();
    }
    _fakeReason.dispose();
    _ayueReply.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final preferences = AyueVoiceScriptPreferences.instance;
    await preferences.load();
    _enabled = preferences.enabled;
    _fakeReason.text = preferences.fakeReason;
    _ayueReply.text = preferences.ayueReply;
    _drafts
      ..clear()
      ..addAll(<_LineDraft>[
        for (final line in preferences.lines)
          _LineDraft(
            text: TextEditingController(text: line.text),
            query: TextEditingController(text: line.matchQuery),
            afterMatch: TextEditingController(text: line.afterMatchLine),
            action: line.action,
          ),
      ]);
    if (mounted) {
      setState(() => _loaded = true);
    }
  }

  Future<void> _save() async {
    final preferences = AyueVoiceScriptPreferences.instance;
    await preferences.setFakeReason(_fakeReason.text);
    await preferences.setAyueReply(_ayueReply.text);
    await preferences.setLines(<AyueVoiceScriptLine>[
      for (final draft in _drafts)
        AyueVoiceScriptLine(
          text: draft.text.text,
          action: draft.action,
          matchQuery: draft.query.text,
          afterMatchLine: draft.afterMatch.text,
        ),
    ]);
    await preferences.setEnabled(_enabled);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('阿月語音腳本已儲存。'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  void _addLine() {
    if (_drafts.length >= AyueVoiceScriptPreferences.maxLines) return;
    setState(() {
      _drafts.add(
        _LineDraft(
          text: TextEditingController(),
          query: TextEditingController(
            text: defaultAyueVoiceScriptMatchQuery,
          ),
          afterMatch: TextEditingController(),
        ),
      );
    });
  }

  void _removeLine(int index) {
    if (index < 0 || index >= _drafts.length) return;
    setState(() => _drafts.removeAt(index).dispose());
  }

  List<AyueVoiceScriptLine> get _draftLines => <AyueVoiceScriptLine>[
    for (final draft in _drafts)
      AyueVoiceScriptLine(
        text: draft.text.text,
        action: draft.action,
        matchQuery: draft.query.text,
        afterMatchLine: draft.afterMatch.text,
      ),
  ];

  String get _exportPayload {
    final payload = <String, dynamic>{
      'format': 'ayue_voice_script',
      'version': 1,
      'enabled': _enabled,
      'lines': <Map<String, dynamic>>[
        for (final line in _draftLines) line.toJson(),
      ],
      'fake_reason': _fakeReason.text,
      'ayue_reply': _ayueReply.text,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<void> _export() async {
    final raw = _draftLines
        .map((line) => line.text.trim())
        .where((text) => text.isNotEmpty)
        .length;
    if (raw == 0) {
      _toast('沒有可匯出的台詞，先新增一句吧。');
      return;
    }
    await Clipboard.setData(ClipboardData(text: _exportPayload));
    _toast('已把劇本複製到剪貼簿，可貼到其他裝置匯入。');
  }

  Future<void> _import() async {
    final clipboard = await Clipboard.getData('text/plain');
    final raw = clipboard?.text?.trim() ?? '';
    if (raw.isEmpty) {
      _toast('剪貼簿沒有內容，先在來源裝置按「匯出」。');
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException();
      }
      if (decoded['format']?.toString() != 'ayue_voice_script') {
        throw const FormatException();
      }
      final storedLines = decoded['lines'];
      final lines = (storedLines is List
              ? storedLines
              : const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(AyueVoiceScriptLine.fromJson)
          .where((line) => line.text.trim().isNotEmpty)
          .toList(growable: false);
      final reason = (decoded['fake_reason']?.toString() ?? '').trim();
      final reply = (decoded['ayue_reply']?.toString() ?? '').trim();
      await _disposeDrafts();
      setState(() {
        _enabled = decoded['enabled'] == true;
        _drafts
          ..clear()
          ..addAll(<_LineDraft>[
            for (final line in lines)
              _LineDraft(
                text: TextEditingController(text: line.text),
                query: TextEditingController(text: line.matchQuery),
                afterMatch: TextEditingController(
                  text: line.afterMatchLine,
                ),
                action: line.action,
              ),
          ]);
        if (reason.isNotEmpty) _fakeReason.text = reason;
        if (reply.isNotEmpty) _ayueReply.text = reply;
      });
      await _save();
      _toast('已匯入並儲存腳本（${_drafts.length} 句）。');
    } catch (_) {
      _toast('匯入失敗：這不是有效的阿月語音腳本內容。');
    }
  }

  Future<void> _disposeDrafts() async {
    for (final draft in _drafts) {
      draft.dispose();
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('阿月語音腳本')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
              children: [
                _sectionSwitch(context),
                const SizedBox(height: 12),
                _sectionLines(context),
                const SizedBox(height: 12),
                _sectionFakePerson(context),
                const SizedBox(height: 12),
                _sectionPreview(context),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 40),
                          foregroundColor: DreamyColors.brand(context),
                          side: BorderSide(
                            color: DreamyColors.brand(context),
                          ),
                        ),
                        onPressed: _export,
                        icon: const Icon(Icons.ios_share_rounded, size: 16),
                        label: const Text('匯出'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 40),
                          foregroundColor: DreamyColors.brand(context),
                          side: BorderSide(
                            color: DreamyColors.brand(context),
                          ),
                        ),
                        onPressed: _import,
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: const Text('匯入'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: DreamyColors.brand(context),
                      textStyle: const TextStyle(fontSize: AppFontSize.medium),
                    ),
                    onPressed: _save,
                    child: const Text('儲存'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '只在 Android 上生效；本設定只會留在這台裝置。',
                  textAlign: TextAlign.center,
                  style: _subtleStyle(context),
                ),
              ],
            ),
    );
  }

  Widget _sectionSwitch(BuildContext context) {
    return _section(
      context,
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: _enabled,
        activeThumbColor: DreamyColors.brand(context),
        title: Text('啟用語音腳本', style: _titleStyle(context)),
        subtitle: Text(
          '開啟後，下次的阿月語音會照劇本演出；演完會自動關閉語音。',
          style: _subtleStyle(context),
        ),
        onChanged: (value) => setState(() => _enabled = value),
      ),
    );
  }

  Widget _sectionLines(BuildContext context) {
    return _section(
      context,
      title: '劇本句子（念完一句，等下一次互動才繼續）',
      child: Column(
        children: [
          ReorderableListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            proxyDecorator: _proxyDecorator,
            itemCount: _drafts.length,
            // ignore: deprecated_member_use
            onReorder: (oldIndex, newIndex) => setState(() {
              if (newIndex > oldIndex) newIndex -= 1;
              final item = _drafts.removeAt(oldIndex);
              _drafts.insert(newIndex, item);
            }),
            itemBuilder: (context, index) {
              final draft = _drafts[index];
              return Padding(
                key: ValueKey<String>(draft.uid),
                padding: const EdgeInsets.only(bottom: 8),
                child: _lineEditor(context, draft, index),
              );
            },
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 36),
              backgroundColor: DreamyColors.brand(context).withValues(alpha: 0.12),
              side: BorderSide(color: DreamyColors.brand(context)),
              foregroundColor: DreamyColors.brand(context),
              textStyle: const TextStyle(fontSize: AppFontSize.small),
            ),
            onPressed: _drafts.length >= AyueVoiceScriptPreferences.maxLines
                ? null
                : _addLine,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: Text(
              '新增一句（最多 ${AyueVoiceScriptPreferences.maxLines} 句）',
            ),
          ),
        ],
      ),
    );
  }

  Widget _lineEditor(
    BuildContext context,
    _LineDraft draft,
    int index,
  ) {
    final border = DreamyColors.textPrimaryColor(context).withValues(alpha: 0.10);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ReorderableDragStartListener(
                key: ValueKey<String>('${draft.uid}-drag'),
                index: index,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 2),
                  child: Icon(Icons.drag_indicator, size: 18),
                ),
              ),
              Text('第 ${index + 1} 句', style: _titleStyle(context)),
              const Spacer(),
              IconButton(
                tooltip: '刪除',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: () => _removeLine(index),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
              ),
            ],
          ),
          AnimatedInputField(
            controller: draft.text,
            label: '台詞',
            prefixIcon: Icons.record_voice_over_outlined,
            maxLines: 2,
            maxLength: AyueVoiceScriptPreferences.maxLineCharacters,
            counterText: '',
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.theater_comedy_outlined, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: DropdownButton<AyueVoiceScriptLineAction>(
                  value: draft.action,
                  isDense: true,
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  style: TextStyle(
                    fontSize: AppFontSize.small,
                    color: DreamyColors.textPrimaryColor(context),
                  ),
                  items: const <DropdownMenuItem<AyueVoiceScriptLineAction>>[
                    DropdownMenuItem(
                      value: AyueVoiceScriptLineAction.none,
                      child: Text('念完後不做事'),
                    ),
                    DropdownMenuItem(
                      value: AyueVoiceScriptLineAction.matchmaker,
                      child: Text('念完後：叫配對阿月推薦假人'),
                    ),
                  ],
                  onChanged: (value) => setState(
                    () => draft.action =
                        value ?? AyueVoiceScriptLineAction.none,
                  ),
                ),
              ),
            ],
          ),
          if (draft.action == AyueVoiceScriptLineAction.matchmaker) ...[
            const SizedBox(height: 8),
            AnimatedInputField(
              controller: draft.query,
              label: '配對要送出的文字',
              prefixIcon: Icons.edit_note_rounded,
              maxLines: 2,
              maxLength: AyueVoiceScriptPreferences.maxTextCharacters,
              counterText: '',
            ),
            const SizedBox(height: 8),
            AnimatedInputField(
              controller: draft.afterMatch,
              label: '配對完成後自動說（可留空）',
              hint: '例如：找到了！我介紹一下這個人。',
              prefixIcon: Icons.speaker_notes_outlined,
              maxLines: 2,
              maxLength: AyueVoiceScriptPreferences.maxTextCharacters,
              counterText: '',
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionFakePerson(BuildContext context) {
    return _section(
      context,
      title: '假人設定（配對阿月推薦的對象）',
      child: Column(
        children: [
          AnimatedInputField(
            controller: _fakeReason,
            label: '假人的推薦理由',
            hint: defaultAyueVoiceScriptFakeReason,
            prefixIcon: Icons.person_search_rounded,
            maxLines: 2,
            maxLength: AyueVoiceScriptPreferences.maxTextCharacters,
            counterText: '',
          ),
          const SizedBox(height: 8),
          AnimatedInputField(
            controller: _ayueReply,
            label: '阿月配對時的回覆文字',
            prefixIcon: Icons.chat_bubble_outline_rounded,
            maxLines: 1,
            maxLength: AyueVoiceScriptPreferences.maxTextCharacters,
            counterText: '',
          ),
        ],
      ),
    );
  }

  Widget _sectionPreview(BuildContext context) {
    return _section(
      context,
      title: '預覽順序',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_drafts.isEmpty)
            Text('還沒有句子，先新增一句吧。', style: _subtleStyle(context)),
          for (var index = 0; index < _drafts.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${index + 1}. '
                '${_drafts[index].text.text.trim().isEmpty ? '（尚未輸入）' : _drafts[index].text.text.trim()}'
                '${_drafts[index].action == AyueVoiceScriptLineAction.matchmaker ? '  → 配對阿月' : ''}',
                style: _subtleStyle(context),
              ),
            ),
          if (_drafts.isNotEmpty)
            Text(
              '演完最後一句後，阿月會等你下一次說話；聽到後就自動關閉語音。',
              style: _subtleStyle(context),
            ),
        ],
      ),
    );
  }

  Widget _proxyDecorator(Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        return Material(
          elevation: animation.value > 0 ? 6 : 0,
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(12),
          child: child,
        );
      },
    );
  }

  Widget _section(
    BuildContext context, {
    String? title,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: DreamyColors.textPrimaryColor(context).withValues(alpha: 0.10),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title, style: _titleStyle(context)),
            const SizedBox(height: 8),
          ],
          child,
        ],
      ),
    );
  }

  TextStyle _titleStyle(BuildContext context) => Theme.of(
        context,
      ).textTheme.titleSmall ?? const TextStyle();

  TextStyle _subtleStyle(BuildContext context) => Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(
        color: DreamyColors.textSubColor(context),
      ) ?? const TextStyle();
}