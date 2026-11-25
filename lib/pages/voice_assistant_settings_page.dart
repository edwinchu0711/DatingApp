import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/app_voice/app_voice_preferences.dart';
import '../services/app_voice/app_voice_platform.dart';
import '../services/device_location_service.dart';
import '../services/push_notification_service.dart';
import '../theme/app_theme.dart';
import '../theme/app_typography.dart';
import '../widgets/custom_widgets.dart';

class VoiceAssistantSettingsPage extends StatefulWidget {
  final bool proactiveCareEnabled;
  final AppVoicePreferences? preferences;

  const VoiceAssistantSettingsPage({
    super.key,
    required this.proactiveCareEnabled,
    this.preferences,
  });

  @override
  State<VoiceAssistantSettingsPage> createState() =>
      _VoiceAssistantSettingsPageState();
}

class _VoiceAssistantSettingsPageState
    extends State<VoiceAssistantSettingsPage> {
  late final AppVoicePreferences _preferences;
  final DeviceLocationService _location = DeviceLocationService.instance;
  final PushNotificationService _push = PushNotificationService.instance;

  @override
  void initState() {
    super.initState();
    _preferences = widget.preferences ?? AppVoicePreferences.instance;
    _preferences.addListener(_refresh);
    _location.addListener(_refresh);
    _push.addListener(_refresh);
    _preferences.load();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _preferences.removeListener(_refresh);
    _location.removeListener(_refresh);
    _push.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!appVoicePlatformSupported()) {
      return Scaffold(
        appBar: AppBar(title: const Text('阿月語音助理')),
        body: const Center(child: Text('阿月語音助理僅支援 Android 與 iOS App。')),
      );
    }
    final theme = Provider.of<ThemeProvider>(context);
    final materialTheme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('阿月語音助理')),
      body: DreamyBackground(
        child: SafeArea(
          top: false,
          child: ListTileTheme(
            data: ListTileThemeData(
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              minLeadingWidth: 28,
              iconColor: materialTheme.colorScheme.onSurfaceVariant,
              titleTextStyle: TextStyle(
                color: materialTheme.colorScheme.onSurface,
                fontSize: AppFontSize.medium,
                fontWeight: FontWeight.w600,
              ),
              subtitleTextStyle: TextStyle(
                color: materialTheme.colorScheme.onSurfaceVariant,
                fontSize: AppFontSize.small,
              ),
              leadingAndTrailingTextStyle: TextStyle(
                color: materialTheme.colorScheme.onSurfaceVariant,
                fontSize: AppFontSize.small,
              ),
            ),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                _section(
                  context,
                  title: '功能',
                  children: [
                    SwitchListTile.adaptive(
                      key: const Key('voice_assistant_enabled_switch'),
                      secondary: const Icon(Icons.record_voice_over_rounded),
                      title: const Text('開啟阿月語音助理'),
                      subtitle: Text(
                        _preferences.assistantEnabled
                            ? '顯示可拖曳的阿月吉祥物'
                            : '隱藏吉祥物並停止語音服務',
                      ),
                      value: _preferences.assistantEnabled,
                      onChanged: _preferences.setAssistantEnabled,
                    ),
                    if (appVoiceWakeWordSupported()) ...[
                      SwitchListTile.adaptive(
                        key: const Key('voice_assistant_wake_word_switch'),
                        secondary: const Icon(Icons.hearing_rounded),
                        title: const Text('「嘿！阿月！」喊醒'),
                        subtitle: Text(_wakeStatusText()),
                        value:
                            _preferences.assistantEnabled &&
                            _preferences.wakeWordEnabled,
                        onChanged: !_preferences.assistantEnabled
                            ? null
                            : _preferences.setWakeWordEnabled,
                      ),
                      if (_preferences.assistantEnabled &&
                          _preferences.wakeWordEnabled)
                        ListTile(
                          leading: const Icon(Icons.troubleshoot_rounded),
                          title: const Text('喊醒測試'),
                          subtitle: Text(
                            _preferences.lastWakeWordHeard.isEmpty
                                ? '說「嘿！阿月！」，這裡會顯示手機辨識結果'
                                : '最近聽到：${_preferences.lastWakeWordHeard}',
                          ),
                          trailing: TextButton(
                            onPressed: _restartWakeWord,
                            child: const Text('重新啟動'),
                          ),
                        ),
                    ],
                  ],
                ),
                _section(
                  context,
                  title: '可使用的功能權限',
                  subtitle: '分類點開後可逐項調整；原有權限全部保留。',
                  children: [
                    for (final group in _permissionGroups.entries)
                      ExpansionTile(
                        key: Key('voice_permission_group_${group.key}'),
                        maintainState: true,
                        initiallyExpanded: group.key == 'core',
                        leading: Icon(group.value.$1),
                        title: Text(group.value.$2),
                        subtitle: Text(
                          '${group.value.$3.where(_preferences.allows).length}/${group.value.$3.length} 項已開啟',
                        ),
                        children: [
                          for (final permissionKey in group.value.$3)
                            SwitchListTile.adaptive(
                              key: Key('voice_permission_$permissionKey'),
                              title: Text(_permissionLabels[permissionKey]!.$1),
                              subtitle: Text(
                                _permissionLabels[permissionKey]!.$2,
                              ),
                              value: _preferences.allows(permissionKey),
                              onChanged: (value) => _preferences.setPermission(
                                permissionKey,
                                value,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
                _section(
                  context,
                  title: '阿月可讀取的目前狀態',
                  subtitle: '這些只是狀態摘要，不包含密碼或私人訊息內容。',
                  children: [
                    _statusTile(
                      Icons.location_on_outlined,
                      '定位',
                      _location.state.enabled ? '已開啟' : '已關閉',
                    ),
                    _statusTile(
                      Icons.notifications_outlined,
                      '訊息通知',
                      _push.preferences.globalEnabled ? '已開啟' : '已關閉',
                    ),
                    _statusTile(
                      Icons.favorite_outline_rounded,
                      '阿月主動關心',
                      widget.proactiveCareEnabled ? '已開啟' : '已關閉',
                    ),
                    _statusTile(
                      Icons.blur_on_outlined,
                      '流體玻璃',
                      theme.enableLiquidGlass ? '已開啟' : '已關閉',
                    ),
                    _statusTile(
                      Icons.dark_mode_outlined,
                      '深色模式',
                      theme.otterDarkMode ? '已開啟' : '已關閉',
                    ),
                  ],
                ),
                _section(
                  context,
                  title: '聲音與語言',
                  subtitle: '聲音與語言會在下次開啟對話時生效；擴音會在下一次回覆套用。',
                  children: [
                    SwitchListTile.adaptive(
                      key: const Key('voice_assistant_speakerphone_switch'),
                      secondary: const Icon(Icons.volume_up_rounded),
                      title: const Text('使用手機擴音'),
                      subtitle: Text(
                        _preferences.speakerphoneEnabled
                            ? '保留通話模式，從手機擴音喇叭播放'
                            : '保留通話模式，交由系統選擇聽筒或外接裝置',
                      ),
                      value: _preferences.speakerphoneEnabled,
                      onChanged: _preferences.setSpeakerphoneEnabled,
                    ),
                    _dropdown(
                      key: const Key('voice_assistant_speed'),
                      icon: Icons.speed_rounded,
                      title: '說話速度',
                      value: _preferences.speechSpeed,
                      labels: const <String, String>{
                        'slow': '較慢',
                        'normal': '正常',
                        'fast': '稍快',
                      },
                      onChanged: _preferences.setSpeechSpeed,
                    ),
                    _dropdown(
                      key: const Key('voice_assistant_voice'),
                      icon: Icons.spatial_audio_off_rounded,
                      title: '說話聲音',
                      value: _preferences.voiceName,
                      labels: const <String, String>{
                        'Zephyr': 'Zephyr（明亮）',
                        'Puck': 'Puck（活潑）',
                        'Charon': 'Charon（知性）',
                        'Kore': 'Kore（堅定）',
                        'Fenrir': 'Fenrir（熱情）',
                        'Leda': 'Leda（年輕）',
                        'Orus': 'Orus（沉穩）',
                        'Aoede': 'Aoede（輕快）',
                        'Callirrhoe': 'Callirrhoe（隨和）',
                        'Autonoe': 'Autonoe（明亮）',
                        'Enceladus': 'Enceladus（氣聲）',
                        'Iapetus': 'Iapetus（清晰）',
                        'Umbriel': 'Umbriel（輕鬆）',
                        'Algieba': 'Algieba（柔順）',
                        'Despina': 'Despina（平滑）',
                        'Erinome': 'Erinome（清亮）',
                        'Algenib': 'Algenib（沙啞）',
                        'Rasalgethi': 'Rasalgethi（知性）',
                        'Laomedeia': 'Laomedeia（輕快）',
                        'Achernar': 'Achernar（柔和）',
                        'Alnilam': 'Alnilam（堅定）',
                        'Schedar': 'Schedar（平穩）',
                        'Gacrux': 'Gacrux（成熟）',
                        'Pulcherrima': 'Pulcherrima（直接）',
                        'Achird': 'Achird（親切）',
                        'Zubenelgenubi': 'Zubenelgenubi（隨性）',
                        'Vindemiatrix': 'Vindemiatrix（溫柔）',
                        'Sadachbia': 'Sadachbia（活潑）',
                        'Sadaltager': 'Sadaltager（博學）',
                        'Sulafat': 'Sulafat（溫暖）',
                      },
                      onChanged: _preferences.setVoiceName,
                    ),
                    _dropdown(
                      key: const Key('voice_assistant_language'),
                      icon: Icons.language_rounded,
                      title: '回覆語言',
                      value: _preferences.responseLanguage,
                      labels: const <String, String>{
                        'zh-TW': '台灣繁體中文',
                        'zh-CN': '簡體中文',
                        'en-US': 'English',
                      },
                      onChanged: _preferences.setResponseLanguage,
                    ),
                    _dropdown(
                      key: const Key('voice_assistant_input_language'),
                      icon: Icons.hearing_rounded,
                      title: '辨識語言偏好',
                      value: _preferences.inputLanguage,
                      labels: const {
                        'zh-en': '中文＋English',
                        'zh-TW': '中文優先（繁體顯示）',
                        'en-US': 'English 優先',
                      },
                      onChanged: _preferences.setInputLanguage,
                    ),
                    const ListTile(
                      leading: Icon(Icons.info_outline_rounded),
                      title: Text('辨識語言與回覆語言可分開設定'),
                      subtitle: Text(
                        '中文轉錄顯示繁體，英文保留原文。辨識偏好可減少誤判，但不是語言封鎖；更改後請重新開啟語音。',
                      ),
                    ),
                  ],
                ),
                _section(
                  context,
                  title: '操作呈現',
                  subtitle: '決定阿月操作 App 時，要顯示操作過程或維持原本的快速執行。',
                  children: [
                    _dropdown(
                      key: const Key('voice_assistant_interaction_mode'),
                      icon: Icons.touch_app_rounded,
                      title: '操作模式',
                      value: _preferences.interactionMode.name,
                      labels: const <String, String>{
                        'animated': '動畫操作',
                        'direct': '直接操作',
                      },
                      onChanged: (value) => _preferences.setInteractionMode(
                        AppVoiceInteractionMode.values.firstWhere(
                          (mode) => mode.name == value,
                          orElse: () => AppVoiceInteractionMode.animated,
                        ),
                      ),
                    ),
                    const ListTile(
                      leading: Icon(Icons.info_outline_rounded),
                      title: Text('動畫只顯示 App 內可控制的操作'),
                      subtitle: Text(
                        '相簿、權限設定與其他 Android 系統畫面會先顯示入口點擊，再交由系統開啟。',
                      ),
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

  Widget _section(
    BuildContext context, {
    required String title,
    String? subtitle,
    required List<Widget> children,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontSize: AppFontSize.medium,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }

  Widget _statusTile(IconData icon, String title, String status) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: Text(status),
    );
  }

  String _wakeStatusText() {
    if (!_preferences.assistantEnabled) return '請先開啟阿月語音助理';
    if (!_preferences.wakeWordEnabled) return '由手機前景辨識，不使用 Gemini 額度';
    return switch (_preferences.wakeWordStatus) {
      'starting' => '正在啟動手機語音辨識…',
      'listening' => '前景喊醒正在監聽',
      'matched' => '已聽到喊醒詞，正在開啟阿月',
      'permission_required' => '沒有麥克風權限，請到系統設定允許',
      'recognizer_unavailable' => '手機沒有可用的系統語音辨識服務',
      'mic_busy' => '麥克風正在被其他功能使用',
      'recovering' => '辨識暫時中斷，正在自動恢復…',
      _ => '只在 App 前景監聽；離開 App 就停止',
    };
  }

  Future<void> _restartWakeWord() async {
    await _preferences.setWakeWordEnabled(false);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await _preferences.setWakeWordEnabled(true);
  }

  Widget _dropdown({
    required Key key,
    required IconData icon,
    required String title,
    required String value,
    required Map<String, String> labels,
    required ValueChanged<String> onChanged,
  }) {
    final dropdownWidth = (MediaQuery.sizeOf(context).width * 0.47)
        .clamp(158.0, 190.0)
        .toDouble();
    return ListTile(
      key: key,
      leading: Icon(icon),
      title: Text(title),
      trailing: SizedBox(
        width: dropdownWidth,
        child: OtterDropdownField<String>(
          value: value,
          inline: true,
          isExpanded: true,
          items: labels.entries
              .map(
                (entry) => DropdownMenuItem<String>(
                  value: entry.key,
                  child: Text(
                    entry.value,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (next) {
            if (next != null) onChanged(next);
          },
        ),
      ),
    );
  }
}

const Map<String, (String, String)> _permissionLabels = {
  'navigation': ('頁面導航', '以動畫開啟聊天、配對、個人、設定與阿月子頁'),
  'screen_read': ('讀取目前畫面', '知道目前頁面與可執行操作，不讀取密碼'),
  'profile': ('個人資料', '開啟編輯頁、填入與儲存個資草稿'),
  'settings': ('App 設定', '調整定位、通知、主動關心與外觀'),
  'post_draft': ('貼文草稿', '開啟發文頁並填入文字，不自動發布'),
  'post_publish': ('發布貼文', '只在完整語音確認後呼叫原發布流程'),
  'gallery': ('相簿最近照片', '可選最近 1–5 張，或指定最新排序第 1–20 張；不辨識照片內容'),
  'match_read': ('查看配對狀態', '查看搜尋進度、牽線卡與已接受對象'),
  'match_actions': ('操作配對', '開始、取消搜尋或回覆牽線前仍需完整確認'),
  'match_ayue': ('配對阿月', '在原本公開阿月對話繼續詢問配對功能'),
  'public_ayue': ('公開阿月工具', '使用配對、本人資料、Web 與公開地點工具'),
  'private_ayue': ('阿月悄悄話', '針對一位已接受對象分析共同關係脈絡'),
  'chat_list': ('聊天室清單', '查看本人聊天室、聯絡人與未讀數'),
  'chat_content': ('搜尋聊天內容', '搜尋本人可見的真人、公開阿月與悄悄話紀錄'),
  'chat_send': ('傳送聊天訊息', '只在完整口令確認後傳送已顯示的訊息草稿'),
  'safety_actions': ('封鎖與解除封鎖', '只在確認後變更封鎖狀態，封鎖名單仍可直接查看'),
  'calendar_read': ('行事曆與約會邀請', '查看本人行程、待回覆約會邀請與共同安排'),
  'calendar_write': ('修改行程與共同約會', '填共同表單、接受邀請、確認本人安排；變更前仍需口頭確認'),
  'web_search': ('Web 公開搜尋', '透過公開阿月查詢最新資料並顯示來源'),
  'places': ('地點與距離', '搜尋附近店家、營業資訊、評分與距離'),
  'location_precise': ('目前精確位置', '只在前景地點查詢時使用，不交給任意網站'),
  'memory_read': ('讀取阿月記憶', '查詢本人偏好、個性與近期情境'),
  'memory_write': ('新增阿月記憶', '保存明確確認的本人偏好，影響後續配對與建議'),
  'status_read': ('讀取功能狀態', '讓阿月知道自己的權限與 App 開關狀態'),
};

const Map<String, (IconData, String, List<String>)> _permissionGroups = {
  'core': (
    Icons.tune_rounded,
    '基本操作',
    <String>['navigation', 'screen_read', 'profile', 'settings'],
  ),
  'posts': (
    Icons.photo_library_outlined,
    '貼文與相簿',
    <String>['post_draft', 'gallery', 'post_publish'],
  ),
  'matching': (
    Icons.favorite_outline_rounded,
    '配對與阿月',
    <String>[
      'match_read',
      'match_actions',
      'match_ayue',
      'public_ayue',
      'private_ayue',
    ],
  ),
  'chat': (
    Icons.forum_outlined,
    '聊天與傳送',
    <String>['chat_list', 'chat_content', 'chat_send', 'safety_actions'],
  ),
  'calendar_search': (
    Icons.travel_explore_rounded,
    '行事曆、搜尋與位置',
    <String>[
      'calendar_read',
      'calendar_write',
      'web_search',
      'places',
      'location_precise',
    ],
  ),
  'memory_status': (
    Icons.psychology_alt_outlined,
    '記憶與功能狀態',
    <String>['memory_read', 'memory_write', 'status_read'],
  ),
};
