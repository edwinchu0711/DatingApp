import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/models/post_model.dart';
import 'package:dating_app/pages/public_profile_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/post_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ProfileAuth implements AuthService {
  @override
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) async => models.Document.fromMap(<String, dynamic>{
    r'$id': userId,
    'name': '小美',
    'region': '高雄市',
    'age': 28,
    'gender': '女',
    'interest': '喜歡爬山、咖啡與攝影',
  });

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth call: ${invocation.memberName}');
}

class _ProfilePosts implements PostService {
  @override
  Future<PostsPage> listPosts({
    required String userId,
    int limit = 12,
    int offset = 0,
    bool forceRefresh = false,
  }) async => PostsPage(
    items: <PostModel>[
      PostModel(
        id: 'post-new',
        userId: userId,
        userName: '小美',
        caption: '今天去旗津看夕陽。',
        imageIds: const <String>['image-new'],
        createdAt: DateTime(2026, 9, 16),
      ),
      PostModel(
        id: 'post-old',
        userId: userId,
        userName: '小美',
        caption: '週末爬壽山。',
        imageIds: const <String>['image-old'],
        createdAt: DateTime(2026, 9, 10),
      ),
    ],
    hasMore: false,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected post call: ${invocation.memberName}');
}

void main() {
  testWidgets(
    'other user profile publishes safe visible content to App Voice',
    (tester) async {
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.epoch++;
      AppSession.instance.user = <String, dynamic>{
        r'$id': 'owner',
        'name': 'Owner',
        'status': true,
        'emailVerification': false,
        'phoneVerification': false,
        'mfa': false,
        'prefs': <String, dynamic>{},
        'targets': <dynamic>[],
      };
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.epoch++;
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });

      await tester.pumpWidget(
        MaterialApp(
          home: PublicProfilePage(
            userId: 'other-private-id',
            userName: '備用名稱',
            authService: _ProfileAuth(),
            postService: _ProfilePosts(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final context = AppVoiceScopeRegistry.instance.context;
      expect(context.scope, 'public_profile');
      final wire = context
          .withRuntime(
            permissions: const <String, bool>{
              'screen_read': true,
              'chat_list': true,
              'profile': true,
            },
            featureStatus: const <String, dynamic>{},
            voiceConfig: const <String, dynamic>{},
          )
          .toJson();
      final encoded = jsonEncode(wire);
      expect(encoded, contains('小美 的個人頁面'));
      expect(encoded, contains('高雄市'));
      expect(encoded, contains('喜歡爬山、咖啡與攝影'));
      expect(encoded, contains('今天去旗津看夕陽'));
      expect(encoded, contains('週末爬壽山'));
      expect(encoded, isNot(contains('other-private-id')));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
