// Offline UI demo only: flutter run -d chrome -t test/support/preference_lifecycle_demo.dart
// Not a release entrypoint, real registration, Graph proof or embedding test.
import 'package:flutter/material.dart';
import 'package:http/testing.dart';
import 'package:dating_app/pages/preference_lifecycle_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/preference_lifecycle_models.dart';
import 'memory_cache_store.dart';

void main() {
  if (const bool.fromEnvironment('dart.vm.product')) {
    throw UnsupportedError('Offline demo is not a release entrypoint');
  }
  WidgetsFlutterBinding.ensureInitialized();
  AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
  AppSession.instance.user = {r'$id': 'offline-demo-owner'};
  AppSession.instance.mode = SessionMode.online;
  AppSession.instance.epoch++;
  AppCache.instance.allow('offline-demo-owner');
  runApp(const _Demo());
}

class _Demo extends StatefulWidget {
  const _Demo();
  @override
  State<_Demo> createState() => _DemoState();
}

class _DemoState extends State<_Demo> {
  String _scenario = 'legacy';
  late _OfflineServer _server = _OfflineServer(_scenario);
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Preference Lifecycle v2 — Offline Test',
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'NotoSansTC',
      colorSchemeSeed: Colors.teal,
    ),
    home: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Material(
              color: Colors.amber.shade100,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    const Text('離線 UI 測試版本 · 不連後端、不 migration、不產 embeddings'),
                    const Text('所有資料均為合成 fixture；真實 A–F E2E 尚未執行。'),
                    DropdownButton<String>(
                      value: _scenario,
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(
                          value: 'legacy',
                          child: Text('Legacy：本人確認完整集合'),
                        ),
                        DropdownMenuItem(
                          value: 'empty',
                          child: Text('EMPTY：直接新增第一筆'),
                        ),
                        DropdownMenuItem(
                          value: 'ready',
                          child: Text('v2：修改／刪除與 pending 提示'),
                        ),
                        DropdownMenuItem(
                          value: 'off',
                          child: Text('Bootstrap OFF：只讀確認來源'),
                        ),
                        DropdownMenuItem(
                          value: 'old',
                          child: Text('舊 source 缺 key：操作唯讀'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() {
                            _server.dispose();
                            _scenario = value;
                            _server = _OfflineServer(value);
                          });
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: PreferenceLifecyclePage(
                key: ValueKey(_scenario),
                userId: 'offline-demo-owner',
                api: _server,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  @override
  void dispose() {
    _server.dispose();
    super.dispose();
  }
}

/// Simulated server authority: references below are fixture IDs, NOT Concept
/// canonicalization. Even an unexpected inherited API method cannot use network.
class _OfflineServer extends AyueV3ApiService {
  final String scenario;
  int revision = 1, serial = 0;
  late List<PreferenceSourceItem> items = scenario == 'empty'
      ? []
      : [
          PreferenceSourceItem(
            key: 'fixture-issued-positive',
            text: '看籃球比賽，偏好安靜的小型聚會',
            polarity: 'PREFERS',
            identityStatus: legacy ? 'legacy_unconfirmed' : 'verified_v2',
          ),
          PreferenceSourceItem(
            key: 'fixture-issued-negative',
            text: '避免煙味很重的場所',
            polarity: 'AVOIDS',
            identityStatus: legacy ? 'legacy_unconfirmed' : 'verified_v2',
          ),
        ];
  PreferencePreview? prepared;
  bool get legacy => scenario == 'legacy' || scenario == 'off';
  _OfflineServer(this.scenario)
    : super(
        client: MockClient(
          (_) async => throw StateError('Offline demo forbids network'),
        ),
        agentJwtProvider: () async =>
            throw StateError('Offline demo never loads real JWT'),
      );
  @override
  Future<PreferenceSource> getPreferenceSource(String userId) async =>
      PreferenceSource(
        items: scenario == 'old'
            ? [
                for (final item in items)
                  PreferenceSourceItem(
                    text: item.text,
                    polarity: item.polarity,
                    identityStatus: item.identityStatus,
                  ),
              ]
            : List.of(items),
        prefers: [
          for (final item in items)
            if (item.polarity == 'PREFERS') item.text,
        ],
        avoids: [
          for (final item in items)
            if (item.polarity == 'AVOIDS') item.text,
        ],
        receipt: 'fixture-source-$revision',
        revision: revision,
        confirmationRequired: items.any((e) => !e.verified),
        bootstrapEnabled: scenario != 'off',
      );
  @override
  Future<PreferencePreview> previewPreferences({
    required String userId,
    required PreferenceSource source,
    required List<String> prefers,
    required List<String> avoids,
  }) async {
    if (source.revision != revision) {
      throw const AyueV3ApiException('', code: 'stale_source', statusCode: 409);
    }
    return prepared = PreferencePreview(
      receipt: 'fixture-preview-$revision',
      operationId: 'fixture-operation-$revision',
      snapshotHash: 'fixture-snapshot',
      planHash: 'fixture-plan',
      revision: revision,
      expiresAt: DateTime.now().add(const Duration(minutes: 10)),
      prefers: List.of(prefers),
      avoids: List.of(avoids),
      retiredAssociations: items.where((e) => !e.verified).length,
    );
  }

  @override
  Future<PreferenceOperation> commitPreferences({
    required String userId,
    required PreferencePreview preview,
    required PreferenceConsent consent,
  }) async {
    if (!consent.complete || preview != prepared) {
      throw const AyueV3ApiException('', code: 'confirmation_required');
    }
    items = [
      for (final text in preview.prefers) _item(text, 'PREFERS'),
      for (final text in preview.avoids) _item(text, 'AVOIDS'),
    ];
    revision++;
    return PreferenceOperation(preview.operationId, 'committed');
  }

  PreferenceSourceItem _item(String text, String polarity) =>
      PreferenceSourceItem(
        key: 'fixture-server-reference-${serial++}',
        text: text,
        polarity: polarity,
        identityStatus: 'verified_v2',
      );
  @override
  Future<AyueProfileMemory> addProfileMemory({
    required String userId,
    required String label,
    required String stance,
    required String requestId,
  }) async {
    final item = _item(
      label,
      {'avoid', 'dislike'}.contains(stance) ? 'AVOIDS' : 'PREFERS',
    );
    items.add(item);
    revision++;
    return AyueProfileMemory(
      key: item.key!,
      label: label,
      stance: stance,
      category: 'preference',
      identityStatus: 'verified_v2',
      embeddingStatus: 'pending',
    );
  }

  @override
  Future<void> correctProfileMemory({
    required String userId,
    required String key,
    required String value,
  }) async {
    final index = items.indexWhere((e) => e.key == key);
    if (index < 0) {
      throw const AyueV3ApiException('', code: 'stale_source', statusCode: 409);
    }
    items[index] = _item(value, items[index].polarity);
    revision++;
  }

  @override
  Future<void> disableProfileMemory({
    required String userId,
    required String key,
  }) async {
    items.removeWhere((e) => e.key == key);
    revision++;
  }
}
