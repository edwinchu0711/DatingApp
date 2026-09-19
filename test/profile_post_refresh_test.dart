import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dating_app/models/post_model.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/post_cache_repository.dart';
import 'package:dating_app/services/profile_post_list.dart';
import 'package:dating_app/widgets/post_refresh_notice.dart';
import 'support/memory_cache_store.dart';

PostModel post(String id, int day) => PostModel(
  id: id,
  userId: 'owner',
  userName: 'Owner',
  imageIds: const [],
  createdAt: DateTime.utc(2026, 9, day),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'cached posts sort without a false refresh failure or cache mutation',
    () async {
      AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
      AppSession.instance.epoch++;
      AppSession.instance.user = {r'$id': 'owner'};
      AppSession.instance.mode = SessionMode.online;
      AppCache.instance.allow('owner');
      final repository = PostCacheRepository();
      addTearDown(() {
        repository.clear();
        AppCache.instanceForTesting = null;
        AppSession.instance.epoch++;
        AppSession.instance.user = null;
        AppSession.instance.mode = SessionMode.signedOut;
      });
      var networkCalls = 0;
      Future<PostsPage> fetch() async {
        networkCalls++;
        return PostsPage(
          items: [post('older', 1), post('newer', 3)],
          hasMore: true,
        );
      }

      await repository.load(subjectId: 'owner', fetch: fetch);
      final cached = await repository.load(subjectId: 'owner', fetch: fetch);
      // This is the exact immutable response the profile page receives on revisit.
      expect(
        () => cached.items.sort((a, b) => b.createdAt.compareTo(a.createdAt)),
        throwsUnsupportedError,
      );
      final visible = copyPostsNewestFirst(cached.items);
      expect(visible.map((p) => p.id), ['newer', 'older']);
      visible.add(post('next-page', 2));
      visible.removeWhere((p) => p.id == 'older');
      expect(copyPostsNewestFirst(visible).map((p) => p.id), [
        'newer',
        'next-page',
      ]);
      expect(cached.items.map((p) => p.id), ['older', 'newer']);
      expect(networkCalls, 1);
    },
  );

  testWidgets(
    'stale refresh notice dismisses after six seconds without removing posts',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                PostRefreshNotice(onRetry: () {}),
                const Text('cached post'),
              ],
            ),
          ),
        ),
      );
      expect(find.textContaining('暫時無法更新'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('暫時無法更新'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('暫時無法更新'), findsNothing);
      expect(find.text('cached post'), findsOneWidget);
    },
  );

  testWidgets('refresh notice can be dismissed immediately', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PostRefreshNotice(onRetry: () {})),
      ),
    );
    await tester.tap(find.byTooltip('關閉提示'));
    await tester.pump();
    expect(find.textContaining('暫時無法更新'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('successful retry clears the notice and cancels its timer', (
    tester,
  ) async {
    var failed = true;
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Column(
              children: [
                if (failed)
                  PostRefreshNotice(
                    onRetry: () {
                      retries++;
                      setState(() => failed = false);
                    },
                  ),
                Text(failed ? 'cached post' : 'fresh post'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('重試'));
    await tester.pump();
    expect(retries, 1);
    expect(find.textContaining('暫時無法更新'), findsNothing);
    expect(find.text('fresh post'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh notice fits narrow screens with larger text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: Scaffold(body: PostRefreshNotice(onRetry: () {})),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
