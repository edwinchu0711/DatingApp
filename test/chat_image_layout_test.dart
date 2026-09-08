import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dating_app/models/chat_media.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/chat_image_cache.dart';
import 'package:dating_app/services/image_cache_repository.dart';
import 'package:dating_app/widgets/chat_image_content.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_cache_store.dart';
import 'support/cache_bridge_fixture.dart';

// Small, real PNGs ensure layout reacts to an actual decoded frame.
final portrait = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAABQAAAAoCAYAAAD+MdrbAAAAKUlEQVR4nO3MMQEAAAQAMHGEFVEXQnDu2LvI6vkUQqFQKBQKhUKhUHizeDH/Sj1jZwIAAAAASUVORK5CYII=',
);
final landscape = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAACgAAAAUCAYAAAD/Rn+7AAAAM0lEQVR4nO3OMQ0AAAjAMOQgFol4ARVkHDv6N7J6Pgs6YNAgHTBokA4YNEgHDBqkAwavLX6t/0pajBXsAAAAAElFTkSuQmCC',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  prepareCacheBridgeFixture();
  late AppCache cache;
  late ImageCacheRepository repository;
  final downloads = <String, Future<Uint8List>>{};
  final gates = <Completer<void>>[];
  var sequence = 0;

  setUp(() {
    final owner = 'image-layout-${sequence++}';
    cache = AppCache(store: MemoryCacheStore());
    AppCache.instanceForTesting = cache;
    repository = ImageCacheRepository(
      cache: cache,
      downloader: (ref) => downloads[ref.id]!,
    );
    ImageCacheRepository.instanceForTesting = repository;
    AppSession.instance.user = {r'$id': owner};
    AppSession.instance.mode = SessionMode.online;
    cache.allow(owner);
    ChatImageCacheService.clearSharedCache();
    repository.clearMemory();
  });
  tearDown(() {
    for (final gate in gates) {
      if (!gate.isCompleted) gate.complete();
    }
    gates.clear();
    downloads.clear();
    repository.clearMemory();
    ImageCacheRepository.instanceForTesting = null;
    AppCache.instanceForTesting = null;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
  });

  Future<Completer<void>> seed(String id, Uint8List png) async {
    final gate = Completer<void>();
    gates.add(gate);
    downloads[id] = gate.future.then((_) => png);
    return gate;
  }

  Widget page(String id, {bool pending = false}) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: ChatImageContent(
          media: ChatMedia(
            uri: Uri.parse('https://service.misproject.us.ci/image/$id'),
            appwriteFileId: id,
          ),
          caption: '',
          textColor: Colors.black,
          isPending: pending,
        ),
      ),
    ),
  );

  Future<void> mount(
    WidgetTester tester,
    String id, {
    bool pending = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(page(id, pending: pending));
    await tester.pump();
  }

  Finder bubbleImage() => find.descendant(
    of: find.byType(ChatImageContent),
    matching: find.byType(Image),
  );
  double renderedRatio(WidgetTester tester) {
    final size = tester.getSize(bubbleImage());
    return size.width / size.height;
  }

  Future<void> release(WidgetTester tester, Completer<void> gate) async {
    gate.complete();
    // Codec work runs outside fake time. Pump actual decoded frame delivery.
    for (var frame = 0; frame < 12; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await cache.serial(() async {});
  }

  for (final fixture in [(portrait, 20, 40), (landscape, 40, 20)]) {
    testWidgets(
      'cold ${fixture.$2}x${fixture.$3} image resizes on its first decoded frame and matches warm reopen',
      (tester) async {
        final gate = await seed('photo', fixture.$1);
        expect(ChatImageCacheService.aspectRatioOf('photo'), isNull);
        await mount(tester, 'photo');
        expect(renderedRatio(tester), closeTo(1.25, .001));
        await release(tester, gate);
        expect(renderedRatio(tester), closeTo(fixture.$2 / fixture.$3, .001));
        final firstSize = tester.getSize(bubbleImage());
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(page('photo'));
        await tester.pump();
        expect(tester.getSize(bubbleImage()), firstSize);
        await close(tester);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'switching image identity rebinds dimensions and ignores the previous delayed frame',
    (tester) async {
      final oldGate = await seed('portrait', portrait);
      final newGate = await seed('landscape', landscape);
      await mount(tester, 'portrait');
      await tester.pumpWidget(page('landscape'));
      await release(tester, newGate);
      expect(renderedRatio(tester), closeTo(2, .001));
      await release(tester, oldGate);
      expect(renderedRatio(tester), closeTo(2, .001));
      await close(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('disposing during a delayed decode removes dimension listeners', (
    tester,
  ) async {
    final gate = await seed('photo', portrait);
    await mount(tester, 'photo');
    await tester.pumpWidget(const SizedBox.shrink());
    await release(tester, gate);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'decoded image still opens the interactive preview and pending sends stay disabled',
    (tester) async {
      final gate = await seed('photo', portrait);
      await mount(tester, 'photo', pending: true);
      await release(tester, gate);
      await tester.tapAt(tester.getCenter(bubbleImage()));
      await tester.pump();
      expect(find.byType(InteractiveViewer), findsNothing);
      await tester.pumpWidget(page('photo'));
      await tester.tap(bubbleImage());
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(renderedRatio(tester), closeTo(.5, .001));
      await close(tester);
    },
  );
}
