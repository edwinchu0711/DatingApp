import 'dart:async';
import 'dart:convert';
import 'package:appwrite/models.dart' as models;
import 'package:dating_app/models/post_model.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/image_cache_repository.dart';
import 'package:dating_app/services/post_service.dart';
import 'package:dating_app/widgets/cached_app_image.dart';
import 'package:dating_app/widgets/custom_widgets/avatar_widgets.dart';
import 'package:dating_app/widgets/post_detail_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/memory_cache_store.dart';

class _Posts implements PostService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('$invocation');
}

void main() {
  testWidgets(
    'personal post detail loads the current avatar instead of the stored post photo',
    (tester) async {
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      final previousCache = AppCache.instanceForTesting;
      final previousImages = ImageCacheRepository.instanceForTesting;
      final cache = AppCache(store: MemoryCacheStore());
      AppCache.instanceForTesting = cache;
      AppSession.instance.user = {r'$id': 'owner'};
      AppSession.instance.mode = SessionMode.online;
      cache.allow('owner');
      ImageCacheRepository.instanceForTesting = ImageCacheRepository(
        cache: cache,
        downloader: (_) async => base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jr04AAAAASUVORK5CYII=',
        ),
      );
      addTearDown(() {
        ImageCacheRepository.instanceForTesting?.clearMemory();
        AppCache.instanceForTesting = previousCache;
        ImageCacheRepository.instanceForTesting = previousImages;
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      final profile = Completer<models.Document>();
      final post = PostModel(
        id: 'post',
        userId: 'owner',
        userName: 'Owner',
        userPhotoId: 'old-photo',
        imageIds: const [],
        createdAt: DateTime(2026, 9, 18),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showPostDetailModal(
                  context,
                  post: post,
                  isOwner: true,
                  onDeleted: () {},
                  postService: _Posts(),
                  profileLoader: (_) => profile.future,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      profile.complete(
        models.Document.fromMap({r'$id': 'owner', 'photo_id': 'new-photo'}),
      );
      await tester.pump();
      await tester.pump();
      final avatar = tester.widget<GlowAvatar>(find.byType(GlowAvatar).first);
      expect((avatar.image! as AppImageProvider).resource.id, 'new-photo');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
