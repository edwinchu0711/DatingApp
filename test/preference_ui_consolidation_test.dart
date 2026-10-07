import 'dart:async';
import 'dart:ui' as ui;

import 'package:dating_app/pages/ayue_memory_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/memory_cache_events.dart';
import 'package:dating_app/services/memory_cache_repository.dart';
import 'package:dating_app/services/preference_lifecycle_models.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/preference_lifecycle_prompt.dart';
import 'package:dating_app/widgets/preference_management_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';

const _owner = 'consolidation-owner';

/// Simulated server authority. These references are fixture values, not client
/// canonicalization; every simulated mutation rotates the entire source revision.
class _Api extends AyueV3ApiService {
  int revision = 1, reads = 0, relationshipReads = 0;
  bool legacy = false, bootstrap = false;
  Object? readError, actionError;
  Completer<PreferenceSource>? nextRead;
  final writes = <Map<String, dynamic>>[];
  final relationshipWrites = <Map<String, dynamic>>[];
  final entries = <(String, String)>[
    ('安靜地看電影', 'PREFERS'),
    ('煙味很重的場合', 'AVOIDS'),
  ];
  Map<String, dynamic>? relationship = {
    'memory_id': 'relationship-one',
    'other_user_id': 'friend',
    'other_display_name': '朋友',
    'topic': '相處方式',
    'statement': '希望慢慢熟悉彼此',
    'schema_version': 1,
    'version': 1,
    'facets': <Map<String, dynamic>>[],
  };

  PreferenceSource get source => PreferenceSource.fromJson({
    'complete': true,
    'status': legacy && entries.isNotEmpty
        ? 'confirmation_required'
        : 'current',
    'revision': revision,
    'source_token': 'server-receipt-$revision',
    'bootstrap_enabled': bootstrap,
    'items': [
      for (var i = 0; i < entries.length; i++)
        {
          'key': 'server-ref-$revision-$i',
          'text': entries[i].$1,
          'polarity': entries[i].$2,
          'identity_status': legacy ? 'legacy_unconfirmed' : 'verified_v2',
        },
    ],
    'prefers': [
      for (final e in entries)
        if (e.$2 == 'PREFERS') e.$1,
    ],
    'avoids': [
      for (final e in entries)
        if (e.$2 == 'AVOIDS') e.$1,
    ],
  });

  @override
  Future<PreferenceSource> getPreferenceSource(String userId) async {
    expect(userId, _owner);
    reads++;
    final pending = nextRead;
    nextRead = null;
    if (pending != null) return pending.future;
    if (readError != null) throw readError!;
    return source;
  }

  void changed() => MemoryCacheEvents.publish(
    MemoryCacheChange(
      scope: MemoryCacheScope.capture(_owner),
      kind: MemoryCacheKind.profile,
      id: 'server-invalidates-old-revision',
    ),
  );

  int _index(String key) => source.items.indexWhere((i) => i.key == key);

  @override
  Future<AyueProfileMemory> addProfileMemory({
    required String userId,
    required String label,
    required String stance,
    required String requestId,
  }) async {
    writes.add({
      'action': 'add',
      'owner': userId,
      'label': label,
      'stance': stance,
    });
    entries.add((label, stance == 'avoid' ? 'AVOIDS' : 'PREFERS'));
    revision++;
    changed();
    return AyueProfileMemory(
      key: 'server-write-result',
      label: label,
      stance: stance,
      category: 'preference',
      embeddingStatus: 'pending',
    );
  }

  @override
  Future<void> correctProfileMemory({
    required String userId,
    required String key,
    required String value,
  }) async {
    writes.add({
      'action': 'correct',
      'owner': userId,
      'key': key,
      'value': value,
    });
    if (actionError != null) {
      revision++;
      throw actionError!;
    }
    final index = _index(key);
    expect(index, isNonNegative);
    entries[index] = (value, entries[index].$2);
    revision++;
    changed();
  }

  @override
  Future<void> disableProfileMemory({
    required String userId,
    required String key,
  }) async {
    writes.add({'action': 'disable', 'owner': userId, 'key': key});
    if (actionError != null) {
      revision++;
      throw actionError!;
    }
    final index = _index(key);
    expect(index, isNonNegative);
    entries.removeAt(index);
    revision++;
    changed();
  }

  @override
  Future<List<AyueRelationshipMemory>> getRelationshipMemories(
    String userId, {
    String? otherUserId,
  }) async {
    relationshipReads++;
    return relationship == null
        ? []
        : [AyueRelationshipMemory.fromJson(relationship!)];
  }

  @override
  Future<AyueRelationshipMemory> updateRelationshipMemory({
    required String userId,
    required String memoryId,
    required int expectedVersion,
    String? statement,
    String? facetId,
    bool delete = false,
  }) async {
    relationshipWrites.add({
      'user_id': userId,
      'memory_id': memoryId,
      'expected_version': expectedVersion,
      'statement': statement,
      'delete': delete,
    });
    final updated = {
      ...relationship!,
      'version': expectedVersion + 1,
      'statement': delete ? '' : statement,
    };
    relationship = delete ? null : updated;
    MemoryCacheEvents.publish(
      MemoryCacheChange(
        scope: MemoryCacheScope.capture(userId),
        kind: MemoryCacheKind.relationship,
        id: memoryId,
        value: relationship,
      ),
    );
    return AyueRelationshipMemory.fromJson(updated);
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _action(
  WidgetTester tester,
  String action, {
  int index = 0,
}) async {
  await _tap(tester, find.byKey(ValueKey('preference-menu-$index')));
  await _tap(tester, find.text(action).last);
}

void main() {
  late _Api api;
  late MemoryCacheRepository repository;
  setUp(() {
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppSession.instance.epoch++;
    AppSession.instance.user = {r'$id': _owner};
    AppSession.instance.mode = SessionMode.online;
    AppCache.instance.allow(_owner);
    api = _Api();
    repository = MemoryCacheRepository();
  });
  tearDown(() {
    repository.dispose();
    api.dispose();
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  Future<void> open(
    WidgetTester tester, {
    String? other,
    bool settle = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AyueMemoryPage(
          userId: _owner,
          otherUserId: other,
          api: api,
          repository: repository,
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  testWidgets(
    'first layer shows each polarity once, before relationships, with no duplicate navigation',
    (tester) async {
      await open(tester);
      expect(find.byType(PreferenceManagementSection), findsOneWidget);
      expect(find.text('安靜地看電影'), findsOneWidget);
      expect(find.text('煙味很重的場合'), findsOneWidget);
      expect(find.text('喜歡'), findsOneWidget);
      expect(find.text('不喜歡／避免'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('你的偏好')).dy,
        lessThan(tester.getTopLeft(find.text('你對關係的看法')).dy),
      );
      expect(find.byTooltip('管理完整偏好'), findsNothing);
      expect(find.text('逐筆管理'), findsNothing);
      expect(find.textContaining('Identity V2'), findsNothing);
      expect(api.reads, 1);
    },
  );

  for (final (name, theme) in [
    ('dark', AppTheme.getThemeData(ThemeType.etherealDrift)),
    ('light', AppTheme.getThemeData(ThemeType.light)),
    (
      'otter-light',
      AppTheme.getThemeData(ThemeType.etherealDrift, otterDarkMode: false),
    ),
  ]) {
    testWidgets('$name header and status inset stay opaque while scrolling', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.padding = const FakeViewPadding(top: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 24);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await (FontLoader(
          'MemoryHeaderTest',
        )..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'))).load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      api.entries.addAll([
        for (var i = 0; i < 24; i++) ('用於測試捲動的偏好 $i', 'PREFERS'),
      ]);
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme.copyWith(
            platform: TargetPlatform.android,
            textTheme: theme.textTheme.apply(fontFamily: 'MemoryHeaderTest'),
            appBarTheme: theme.appBarTheme.copyWith(
              titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(
                fontFamily: 'MemoryHeaderTest',
              ),
            ),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => RepaintBoundary(
                      key: boundaryKey,
                      child: AyueMemoryPage(
                        userId: _owner,
                        api: api,
                        repository: repository,
                      ),
                    ),
                  ),
                ),
                child: const Text('開啟記憶頁'),
              ),
            ),
          ),
        ),
      );
      await _tap(tester, find.text('開啟記憶頁'));
      final page = find.byType(AyueMemoryPage);
      final bar = find.descendant(of: page, matching: find.byType(AppBar));
      final list = find.descendant(of: page, matching: find.byType(ListView));
      final title = find.descendant(of: bar, matching: find.text('阿月記住的事'));
      final back = find.descendant(of: bar, matching: find.byType(BackButton));
      final refresh = find.byTooltip('重新整理記憶');
      final header = tester.widget<AppBar>(bar);
      final surface = theme.colorScheme.surface.withValues(alpha: 1);
      expect(header.backgroundColor, surface);
      expect(header.surfaceTintColor, Colors.transparent);
      expect(header.elevation, 0);
      expect(header.scrolledUnderElevation, 0);
      expect(header.forceMaterialTransparency, isFalse);
      expect(
        tester
            .widget<Scaffold>(
              find.descendant(of: page, matching: find.byType(Scaffold)),
            )
            .extendBodyBehindAppBar,
        isFalse,
      );
      final headerRect = tester.getRect(bar);
      final titleRect = tester.getRect(title);
      final backRect = tester.getRect(back);
      final refreshRect = tester.getRect(refresh);
      expect(headerRect.top, 0);
      expect(headerRect.height, kToolbarHeight + 24);
      expect(tester.getTopLeft(list).dy, headerRect.bottom);
      expect(
        tester.widget<ListView>(list).padding,
        const EdgeInsets.fromLTRB(16, 12, 16, 32),
      );

      Future<List<int>> headerPixels() async =>
          (await tester.runAsync(() async {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(boundaryKey),
            );
            final image = await boundary.toImage(pixelRatio: 1);
            try {
              final data = (await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!;
              final bytes = data.buffer.asUint8List(
                data.offsetInBytes,
                data.lengthInBytes,
              );
              final argb = surface.toARGB32();
              final expected = [
                (argb >> 16) & 255,
                (argb >> 8) & 255,
                argb & 255,
                255,
              ];
              // Painted Flutter surface behind the Android status-bar region.
              for (final x in [8, 195, 382]) {
                final offset = (12 * image.width + x) * 4;
                expect(bytes.sublist(offset, offset + 4), expected);
              }
              return bytes.sublist(
                0,
                image.width * headerRect.bottom.toInt() * 4,
              );
            } finally {
              image.dispose();
            }
          }))!;

      final before = await headerPixels();
      await tester.drag(list, const Offset(0, -650));
      await tester.pumpAndSettle();
      final scroll = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      expect(
        tester.state<ScrollableState>(scroll).position.pixels,
        greaterThan(0),
      );
      expect(await headerPixels(), before);
      expect(tester.getRect(bar), headerRect);
      expect(tester.getRect(title), titleRect);
      expect(tester.getRect(back), backRect);
      expect(tester.getRect(refresh), refreshRect);
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('MEMORY_HEADER_SCREENSHOTS')) {
        await expectLater(
          find.byKey(boundaryKey),
          matchesGoldenFile('/tmp/ayue-memory-header-$name.png'),
        );
      }
      await _tap(tester, refresh);
      expect(api.reads, 2);
      expect(api.relationshipReads, 2);
      expect(api.writes, isEmpty);
      await _tap(tester, back);
      expect(find.byType(AyueMemoryPage), findsNothing);
      expect(find.text('開啟記憶頁'), findsOneWidget);
    });
  }

  testWidgets(
    'add AVOIDS uses explicit polarity and refreshes only preference state; pending is saved',
    (tester) async {
      await open(tester);
      await _tap(tester, find.byKey(const Key('add-preference')));
      await _tap(tester, find.byType(DropdownButtonFormField<String>));
      await _tap(tester, find.text('不喜歡／避免').last);
      await tester.enterText(
        find.byKey(const Key('preference-text')),
        '吵雜的大型聚會',
      );
      await _tap(tester, find.text('儲存內容'));
      expect(api.writes.single, {
        'action': 'add',
        'owner': _owner,
        'label': '吵雜的大型聚會',
        'stance': 'avoid',
      });
      expect(find.text('吵雜的大型聚會'), findsOneWidget);
      expect(find.textContaining('偏好已儲存'), findsOneWidget);
      expect(api.reads, 2);
      expect(api.relationshipReads, 1);
    },
  );

  for (final adding in [true, false]) {
    final flow = adding ? 'add' : 'edit';
    testWidgets('$flow input grows from one line and shrinks without clipping', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await (FontLoader(
          'PreferenceInputTest',
        )..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'))).load();
      });
      final base = AppTheme.getThemeData(ThemeType.etherealDrift);
      await tester.pumpWidget(
        MaterialApp(
          theme: base.copyWith(
            platform: TargetPlatform.android,
            textTheme: base.textTheme.apply(fontFamily: 'PreferenceInputTest'),
          ),
          home: AyueMemoryPage(
            userId: _owner,
            api: api,
            repository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (adding) {
        await _tap(tester, find.byKey(const Key('add-preference')));
      } else {
        await _action(tester, '編輯');
      }
      final field = find.byKey(const Key('preference-text'));
      final input = find.descendant(
        of: field,
        matching: find.byType(TextField),
      );
      final editable = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      final widget = tester.widget<TextField>(input);
      expect(widget.minLines, 1);
      expect(widget.maxLines, 6);
      expect(widget.expands, isFalse);
      expect(widget.textAlignVertical, TextAlignVertical.center);
      expect(
        widget.decoration!.floatingLabelBehavior,
        FloatingLabelBehavior.always,
      );
      expect(
        widget.decoration!.contentPadding,
        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      );
      for (final (actual, original) in [
        (widget.decoration!.border, base.inputDecorationTheme.border),
        (
          widget.decoration!.enabledBorder,
          base.inputDecorationTheme.enabledBorder,
        ),
        (
          widget.decoration!.focusedBorder,
          base.inputDecorationTheme.focusedBorder,
        ),
        (widget.decoration!.errorBorder, base.inputDecorationTheme.errorBorder),
        (
          widget.decoration!.focusedErrorBorder,
          base.inputDecorationTheme.focusedErrorBorder,
        ),
        (
          widget.decoration!.disabledBorder,
          base.inputDecorationTheme.disabledBorder,
        ),
      ]) {
        if (original is OutlineInputBorder) {
          final border = actual! as OutlineInputBorder;
          expect(border.borderRadius, BorderRadius.circular(12));
          expect(border.borderSide, original.borderSide);
          expect(border.gapPadding, original.gapPadding);
        }
      }
      if (adding) {
        final direction = find.byType(DropdownButtonFormField<String>);
        expect(
          tester.getTopLeft(field).dy - tester.getBottomLeft(direction).dy,
          greaterThanOrEqualTo(16),
        );
      }

      await tester.enterText(field, '抒情音樂');
      await tester.pumpAndSettle();
      final shortHeight = tester.getSize(field).height;
      final render = tester.state<EditableTextState>(editable).renderEditable;
      expect(render.size.height, closeTo(render.preferredLineHeight, 1));
      final container = InputDecorator.containerOf(tester.element(editable))!;
      final borderRect = container.localToGlobal(Offset.zero) & container.size;
      final textRect = render.localToGlobal(Offset.zero) & render.size;
      expect(textRect.center.dy, closeTo(borderRect.center.dy, 6));
      // Optional fake-data visual fixtures; never production/account screenshots.
      if (const bool.fromEnvironment('PREFERENCE_INPUT_SCREENSHOTS')) {
        await expectLater(
          find.byType(AlertDialog),
          matchesGoldenFile('/tmp/preference-input-$flow-short.png'),
        );
      }

      await tester.enterText(field, '抒情音樂\n爵士樂\n原聲音樂');
      await tester.pumpAndSettle();
      expect(tester.getSize(field).height, greaterThan(shortHeight + 20));
      await tester.enterText(field, '一\n二\n三\n四\n五\n六');
      await tester.pumpAndSettle();
      final sixLineHeight = tester.getSize(field).height;
      final longText = List.filled(20, '週末喜歡聽抒情音樂和原聲音樂').join();
      await tester.enterText(field, longText);
      await tester.pumpAndSettle();
      expect(tester.getSize(field).height, closeTo(sixLineHeight, 1));
      expect(tester.widget<EditableText>(editable).controller.text, longText);
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('PREFERENCE_INPUT_SCREENSHOTS')) {
        await expectLater(
          find.byType(AlertDialog),
          matchesGoldenFile('/tmp/preference-input-$flow-long.png'),
        );
      }
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('儲存內容'));
      await tester.pumpAndSettle();
      expect(find.text('儲存內容').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.enterText(field, '抒情音樂');
      await tester.pumpAndSettle();
      expect(tester.getSize(field).height, closeTo(shortHeight, 1));
      expect(api.writes, isEmpty);
    });

    testWidgets('$flow dialog retains the 500 Unicode character contract', (
      tester,
    ) async {
      await open(tester);
      if (adding) {
        await _tap(tester, find.byKey(const Key('add-preference')));
        await _tap(tester, find.byType(DropdownButtonFormField<String>));
        await _tap(tester, find.text('喜歡').last);
      } else {
        await _action(tester, '編輯');
      }
      final field = find.byKey(const Key('preference-text'));
      final validText = '${List.filled(499, '樂').join()}🎵';
      expect(validText.runes.length, 500);
      await tester.enterText(field, '$validText!');
      await _tap(tester, find.text('儲存內容'));
      expect(api.writes, isEmpty);
      expect(find.textContaining('最多 500 個 Unicode 字元'), findsOneWidget);
      await tester.enterText(field, validText);
      await _tap(tester, find.text('儲存內容'));
      expect(api.writes.single[adding ? 'label' : 'value'], validText);
      expect(api.writes.single['action'], adding ? 'add' : 'correct');
      if (!adding) expect(api.writes.single['key'], 'server-ref-1-0');
    });
  }

  testWidgets(
    'polarity grouping preserves original server reference, not display index',
    (tester) async {
      final reversed = api.entries.reversed.toList();
      api.entries
        ..clear()
        ..addAll(reversed);
      await open(tester);
      expect(
        tester.getTopLeft(find.text('安靜地看電影')).dy,
        lessThan(tester.getTopLeft(find.text('煙味很重的場合')).dy),
      );
      await _action(tester, '編輯');
      await tester.enterText(
        find.byKey(const Key('preference-text')),
        '安靜地看紀錄片',
      );
      await _tap(tester, find.text('儲存內容'));
      expect(api.writes.single['key'], 'server-ref-1-1');
    },
  );

  testWidgets(
    'edit then delete uses newly fetched server refs and preserves polarity',
    (tester) async {
      await open(tester);
      await _action(tester, '編輯', index: 1);
      await tester.enterText(
        find.byKey(const Key('preference-text')),
        '煙味重或不通風的場所',
      );
      await _tap(tester, find.text('儲存內容'));
      expect(api.writes.single['key'], 'server-ref-1-1');
      expect(api.entries[1].$2, 'AVOIDS');
      await _action(tester, '刪除', index: 1);
      expect(api.writes, hasLength(1));
      await _tap(tester, find.text('刪除我的偏好'));
      expect(api.writes.last['key'], 'server-ref-2-1');
      expect(find.text('煙味重或不通風的場所'), findsNothing);
      expect(find.text('安靜地看電影'), findsOneWidget);
      expect(api.reads, 3);
      expect(api.relationshipReads, 1);
    },
  );

  for (final action in ['編輯', '刪除']) {
    testWidgets(
      '$action 409 refreshes authoritative source without replaying mutation',
      (tester) async {
        api.actionError = const AyueV3ApiException(
          '',
          statusCode: 409,
          code: 'stale_source',
        );
        await open(tester);
        await _action(tester, action);
        if (action == '編輯') {
          await tester.enterText(
            find.byKey(const Key('preference-text')),
            '新的偏好',
          );
          await _tap(tester, find.text('儲存內容'));
        } else {
          await _tap(tester, find.text('刪除我的偏好'));
        }
        expect(api.writes, hasLength(1));
        expect(api.reads, 2);
        expect(find.textContaining('未重送原提交'), findsOneWidget);
        expect(api.relationshipReads, 1);
        expect(
          repository.peekPreferenceSource(_owner)!.items.first.key,
          'server-ref-2-0',
        );
      },
    );
  }

  testWidgets(
    'a dialog cannot silently rebind same text to a newly issued reference',
    (tester) async {
      await open(tester);
      await _action(tester, '編輯');
      api.revision++;
      api.changed();
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('preference-text')),
        '舊畫面的修改',
      );
      await _tap(tester, find.text('儲存內容'));
      expect(api.writes, isEmpty);
      expect(find.textContaining('未重送原提交'), findsOneWidget);
      expect(find.text('安靜地看電影'), findsOneWidget);
    },
  );

  testWidgets(
    'cached full source is immediate but refs are read-only until background refresh',
    (tester) async {
      await repository.loadPreferenceSource(
        _owner,
        fetch: () async => api.source,
      );
      final pending = Completer<PreferenceSource>();
      api.nextRead = pending;
      await open(tester, settle: false);
      expect(find.text('安靜地看電影'), findsOneWidget);
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byKey(const ValueKey('preference-menu-0')),
            )
            .enabled,
        isFalse,
      );
      api.entries[0] = ('看紀錄片', 'PREFERS');
      api.revision++;
      pending.complete(api.source);
      await tester.pumpAndSettle();
      expect(find.text('看紀錄片'), findsOneWidget);
      expect(find.text('安靜地看電影'), findsNothing);
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byKey(const ValueKey('preference-menu-0')),
            )
            .enabled,
        isTrue,
      );
    },
  );

  testWidgets(
    'failed background refresh keeps cached content but not write authority',
    (tester) async {
      await repository.loadPreferenceSource(
        _owner,
        fetch: () async => api.source,
      );
      api.readError = TimeoutException('offline');
      await open(tester);
      expect(find.text('安靜地看電影'), findsOneWidget);
      expect(find.textContaining('偏好更新失敗'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('add-preference')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byKey(const ValueKey('preference-menu-0')),
            )
            .enabled,
        isFalse,
      );
      expect(find.text('希望慢慢熟悉彼此'), findsOneWidget);
    },
  );

  testWidgets('offline entry displays cache without network or mutation', (
    tester,
  ) async {
    await repository.loadPreferenceSource(
      _owner,
      fetch: () async => api.source,
    );
    AppSession.instance.mode = SessionMode.offline;
    await open(tester);
    expect(find.text('安靜地看電影'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('add-preference')))
          .onPressed,
      isNull,
    );
    expect(api.reads, 0);
    expect(api.relationshipReads, 0);
    expect(api.writes, isEmpty);
  });

  testWidgets('401 removes cached editable source and prompts sign-in', (
    tester,
  ) async {
    await repository.loadPreferenceSource(
      _owner,
      fetch: () async => api.source,
    );
    api.readError = const AyueV3ApiException(
      '',
      statusCode: 401,
      code: 'owner_auth_required',
    );
    await open(tester);
    expect(find.text('安靜地看電影'), findsNothing);
    expect(find.textContaining('重新登入'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('add-preference')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('relationship-only entry does not fetch or manage preferences', (
    tester,
  ) async {
    await open(tester, other: 'friend');
    expect(api.reads, 0);
    expect(api.relationshipReads, 1);
    expect(find.text('你的偏好'), findsNothing);
    expect(find.byType(PreferenceManagementSection), findsNothing);
    expect(find.text('希望慢慢熟悉彼此'), findsOneWidget);
  });

  testWidgets(
    'relationship edit retains its API/version and does not reload preferences',
    (tester) async {
      await open(tester);
      await _tap(tester, find.text('修改').last);
      await tester.enterText(find.byType(TextField), '希望更常分享近況');
      await _tap(tester, find.text('儲存'));
      expect(api.relationshipWrites.single, {
        'user_id': _owner,
        'memory_id': 'relationship-one',
        'expected_version': 1,
        'statement': '希望更常分享近況',
        'delete': false,
      });
      expect(find.text('希望更常分享近況'), findsOneWidget);
      expect(api.reads, 1);
      expect(api.writes, isEmpty);
    },
  );

  testWidgets(
    'full source beyond 12 items remains editable at the first layer',
    (tester) async {
      api.entries.clear();
      api.entries.addAll(List.generate(14, (i) => ('偏好項目 $i', 'PREFERS')));
      await open(tester);
      expect(find.text('偏好項目 13'), findsOneWidget);
      await _action(tester, '編輯', index: 13);
      await tester.enterText(
        find.byKey(const Key('preference-text')),
        '更新最後一筆',
      );
      await _tap(tester, find.text('儲存內容'));
      expect(api.writes.single['key'], 'server-ref-1-13');
      expect(find.text('更新最後一筆'), findsOneWidget);
    },
  );

  testWidgets('first-use review opens the same primary management surface', (
    tester,
  ) async {
    api.legacy = true;
    await tester.pumpWidget(
      MaterialApp(
        home: PreferenceLifecyclePrompt(
          userId: _owner,
          api: api,
          child: const Scaffold(body: Text('搜尋')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('檢視完整偏好'));
    expect(find.byType(AyueMemoryPage), findsOneWidget);
    expect(find.byType(PreferenceManagementSection), findsOneWidget);
    expect(find.byTooltip('管理完整偏好'), findsNothing);
    expect(find.text('需要本人確認完整偏好'), findsOneWidget);
  });

  test(
    'source singleflight invalidates late responses after mutation and logout',
    () async {
      final pending = Completer<PreferenceSource>();
      var fetches = 0;
      Future<PreferenceSource> fetch() {
        fetches++;
        return pending.future;
      }

      final first = repository.loadPreferenceSource(_owner, fetch: fetch);
      final second = repository.loadPreferenceSource(_owner, fetch: fetch);
      expect(fetches, 1);
      final one = expectLater(first, throwsA(isA<MemoryCacheInvalidated>()));
      final two = expectLater(second, throwsA(isA<MemoryCacheInvalidated>()));
      api.changed();
      pending.complete(api.source);
      await Future.wait([one, two]);
      expect(repository.peekPreferenceSource(_owner), isNull);
      await repository.loadPreferenceSource(
        _owner,
        fetch: () async => api.source,
      );
      AppSession.instance.epoch++;
      expect(repository.peekPreferenceSource(_owner), isNull);
    },
  );
}
