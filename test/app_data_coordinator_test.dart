import 'dart:async';
import 'dart:io';

import 'package:dating_app/services/app_data_coordinator.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';

MatchingAnalysis analysis(String summary) => MatchingAnalysis(
  currentContext: 'context',
  personalitySummary: summary,
  deepProfileSummary: '',
  optimizationItems: const [],
  isBigFiveComplete: true,
  proactiveFrequency: 'none',
);

void signIn(String userId) {
  AppSession.instance.epoch++;
  AppSession.instance.user = {r'$id': userId};
  AppSession.instance.mode = SessionMode.online;
  AppCache.instance.allow(userId);
}

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temporary;
  late AppCache cache;
  late AppDataCoordinator coordinator;

  setUpAll(() async {
    temporary = await Directory.systemTemp.createTemp('app-data-coordinator-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => temporary.path,
        );
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await temporary.delete(recursive: true);
  });

  setUp(() {
    cache = AppCache(store: MemoryCacheStore());
    AppCache.instanceForTesting = cache;
    signIn('owner');
    coordinator = AppDataCoordinator();
  });

  tearDown(() {
    coordinator.dispose();
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  test(
    'same-session analysis calls share one in-flight /api/init read',
    () async {
      final response = Completer<MatchingAnalysis>();
      var calls = 0;
      Future<MatchingAnalysis> fetch() {
        calls++;
        return response.future;
      }

      final first = coordinator.loadAnalysis('owner', fetch: fetch);
      final second = coordinator.loadAnalysis('owner', fetch: fetch);
      await flush();
      expect(calls, 1);

      response.complete(analysis('shared'));
      final values = await Future.wait([first, second]);
      expect(
        values.map((item) => item.personalitySummary),
        everyElement('shared'),
      );
    },
  );

  test(
    'verified analysis is reused by settings without another init request',
    () async {
      var calls = 0;
      final loaded = await coordinator.loadAnalysis(
        'owner',
        fetch: () async {
          calls++;
          return analysis('verified');
        },
      );
      coordinator.rememberAnalysis('owner', loaded);

      final reused = await coordinator.loadAnalysis(
        'owner',
        fetch: () async {
          calls++;
          return analysis('unexpected-network');
        },
      );
      expect(reused.personalitySummary, 'verified');
      expect(calls, 1);
    },
  );

  test('a late init response is rejected after switching accounts', () async {
    final response = Completer<MatchingAnalysis>();
    final oldLoad = coordinator.loadAnalysis(
      'owner',
      fetch: () => response.future,
    );
    final rejected = expectLater(oldLoad, throwsStateError);
    await flush();

    signIn('new-owner');
    response.complete(analysis('old-account'));
    await rejected;
    final current = await coordinator.loadAnalysis(
      'new-owner',
      fetch: () async => analysis('new-account'),
    );
    expect(current.personalitySummary, 'new-account');
  });

  test('offline cached analysis never starts a forced refresh', () async {
    final cached = await coordinator.loadAnalysis(
      'owner',
      fetch: () async => analysis('cached'),
    );
    AppSession.instance.mode = SessionMode.offline;
    var calls = 0;
    final result = await coordinator.loadAnalysis(
      'owner',
      forceRefresh: true,
      fetch: () async {
        calls++;
        return analysis('network');
      },
    );
    expect(result.personalitySummary, cached.personalitySummary);
    expect(calls, 0);
  });
}
