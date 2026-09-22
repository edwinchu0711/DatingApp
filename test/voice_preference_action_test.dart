import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dating_app/services/app_voice/app_voice_action_executor.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';

class MemoryApi extends AyueV3ApiService {
  final List<String> disabled = [];
  bool ambiguous = false;
  @override
  Future<List<AyueProfileMemory>> getProfileMemories(String userId) async => [
    const AyueProfileMemory(
      key: 'private-key-one',
      label: '安靜',
      stance: 'like',
      category: 'interest',
    ),
    if (ambiguous)
      const AyueProfileMemory(
        key: 'private-key-two',
        label: '安靜',
        stance: 'require',
        category: 'interest',
      ),
  ];
  @override
  Future<void> disableProfileMemory({
    required String userId,
    required String key,
  }) async {
    expect(userId, 'preference-owner');
    disabled.add(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'preference removal requires confirmation and unique current owner memory',
    () async {
      SharedPreferences.setMockInitialValues({});
      final previous = AppSession.instance.user;
      AppSession.instance.user = {r'$id': 'preference-owner'};
      addTearDown(() => AppSession.instance.user = previous);
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('memory_read', true);
      await preferences.setPermission('memory_write', true);
      final api = MemoryApi();
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        preferences: preferences,
        ayueV3: api,
      );
      AppVoiceAction action(bool confirmed) => AppVoiceAction(
        actionId: 'forget-one',
        intent: 'memory.disable',
        arguments: const {'label': '安靜'},
        confirmed: confirmed,
        scope: 'global',
        baseRevision: 0,
      );
      expect((await executor.execute(action(false))).success, isFalse);
      expect(api.disabled, isEmpty);
      api.ambiguous = true;
      expect(
        (await executor.execute(action(true))).errorCode,
        'ambiguous_target',
      );
      expect(api.disabled, isEmpty);
      api.ambiguous = false;
      expect((await executor.execute(action(true))).success, isTrue);
      expect(api.disabled, ['private-key-one']);
      await preferences.setPermission('memory_write', false);
      expect(
        (await executor.execute(action(true))).errorCode,
        'permission_denied',
      );
      expect(api.disabled, hasLength(1));
    },
  );
}
