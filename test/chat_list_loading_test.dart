import 'dart:async';
import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/chat_list_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/chat_list_cache.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_cache_store.dart';
import 'support/cache_bridge_fixture.dart';

models.Document profile(String id) =>
    models.Document.fromMap({r'$id': id, 'name': 'Profile $id'});

class ListAuth implements AuthService {
  final Future<models.Document> Function(String, bool) fetchProfile;
  ListAuth(this.fetchProfile);

  models.User get owner => models.User.fromMap({
    r'$id': 'alice',
    'name': 'Alice',
    'status': true,
    'emailVerification': false,
    'phoneVerification': false,
    'mfa': false,
    'prefs': <String, dynamic>{},
    'targets': <dynamic>[],
  });

  @override
  Future<models.User?> getCurrentUser() async => owner;

  @override
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) => fetchProfile(userId, forceRefresh);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth call: ${invocation.memberName}');
}

http.Response response(
  List<Map<String, dynamic>> contacts, {
  int status = 200,
}) => http.Response(
  jsonEncode({'contacts': contacts}),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

List<Map<String, dynamic>> contacts(int count) => List.generate(
  count,
  (index) => {
    'id': '$index',
    'name': 'Contact $index',
    'role': 'user',
    'context': '',
    'is_locked': false,
    'latest_message': 'Message $index',
  },
);

MatchmakingApiService api(Future<http.Response> Function() fetch) =>
    MatchmakingApiService(
      baseUrl: 'https://service.misproject.us.ci',
      client: MockClient((request) {
        expect(request.url.path, '/api/contacts');
        expect(request.url.queryParameters['user_id'], 'alice');
        return fetch();
      }),
    );

Future<void> frames(WidgetTester tester, [int count = 10]) async {
  for (var frame = 0; frame < count; frame++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> mount(
  WidgetTester tester,
  ListAuth auth,
  MatchmakingApiService service,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ChatListPage(authService: auth, apiService: service),
    ),
  );
  await frames(tester);
}

Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  prepareCacheBridgeFixture();
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppSession.instance.epoch++;
    AppSession.instance.user = {r'$id': 'alice'};
    AppSession.instance.mode = SessionMode.online;
    AppCache.instance.allow('alice');
  });
  tearDown(() {
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  testWidgets('rapid tab re-entry reuses the latest chat-list refresh', (
    tester,
  ) async {
    var calls = 0;
    await mount(
      tester,
      ListAuth((id, _) async => profile(id)),
      api(() async {
        calls++;
        return response(contacts(1));
      }),
    );
    expect(calls, 1);

    tester
        .state<ChatListPageState>(find.byType(ChatListPage))
        .refreshFromParent();
    await frames(tester);

    expect(calls, 1);
    expect(find.text('Profile 0'), findsWidgets);
    await close(tester);
  });

  testWidgets('chat list renders the API latest-message summary faithfully', (
    tester,
  ) async {
    await mount(
      tester,
      ListAuth((id, _) async => profile(id)),
      api(
        () async => response([
          {
            'id': 'image',
            'name': 'Image contact',
            'role': 'user',
            'context': '這段情境不能取代圖片摘要',
            'is_locked': false,
            'latest_message': '傳送了一張圖片',
          },
          {
            'id': 'empty',
            'name': 'Empty contact',
            'role': 'user',
            'context': '這段情境不能取代空訊息摘要',
            'is_locked': false,
            'latest_message': '',
          },
          {
            'id': 'text',
            'name': 'Text contact',
            'role': 'user',
            'context': '這段情境不能取代一般文字',
            'is_locked': false,
            'latest_message': '晚安，明天見',
          },
        ]),
      ),
    );

    expect(find.text('傳送了一張圖片'), findsOneWidget);
    expect(find.text('目前沒有訊息'), findsOneWidget);
    expect(find.text('晚安，明天見'), findsOneWidget);
    expect(find.textContaining('不能取代'), findsNothing);
    expect(find.text('你們已經對上頻率，開場不用太完美。'), findsNothing);

    await close(tester);
  });

  testWidgets(
    'cold 50 contacts render before one slow profile and Drift rows stay lazy',
    (tester) async {
      final slow = Completer<models.Document>();
      var active = 0;
      var peak = 0;
      final requested = <String>[];
      final auth = ListAuth((id, force) async {
        requested.add(id);
        active++;
        if (active > peak) peak = active;
        try {
          return id == '0'
              ? await slow.future
              : await Future.value(profile(id));
        } finally {
          active--;
        }
      });
      await mount(tester, auth, api(() async => response(contacts(50))));
      expect(slow.isCompleted, isFalse);
      expect(find.text('Contact 0'), findsWidgets);
      expect(find.text('Profile 1'), findsWidgets);
      expect(find.text('正在讀取同頻聊天室'), findsNothing);
      expect(requested, hasLength(50));
      expect(peak, lessThanOrEqualTo(4));
      expect(find.text('Profile 49'), findsNothing);
      final sliver = tester
          .widgetList<SliverList>(find.byType(SliverList))
          .singleWhere((item) => item.delegate.estimatedChildCount == 50);
      expect(sliver.delegate, isA<SliverChildBuilderDelegate>());
      await tester.scrollUntilVisible(
        find.text('Profile 49'),
        500,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await frames(tester);
      expect(find.text('Profile 49'), findsWidgets);
      slow.complete(profile('0'));
      await frames(tester);
      await close(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'API 500 renders error and retry can resolve to a successful empty list',
    (tester) async {
      var calls = 0;
      await mount(
        tester,
        ListAuth((id, _) async => profile(id)),
        api(() async {
          calls++;
          return response([], status: calls == 1 ? 500 : 200);
        }),
      );
      expect(find.byKey(const ValueKey('chat-list-error')), findsOneWidget);
      expect(find.text('還沒有開始深夜對話'), findsNothing);
      expect(calls, 1);
      await tester.tap(find.text('重試'));
      await frames(tester);
      expect(calls, 2);
      expect(find.text('還沒有開始深夜對話'), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-list-error')), findsNothing);
      await close(tester);
    },
  );

  testWidgets(
    'failed refresh keeps cached contacts visible with an explicit stale notice',
    (tester) async {
      await ChatListCacheService().save('alice', [
        const CachedChatContact(
          id: 'cached',
          name: 'Cached friend',
          photoId: null,
          latestMessage: 'Previous message',
        ),
      ]);
      final network = Completer<http.Response>();
      await mount(
        tester,
        ListAuth((id, _) async => profile(id)),
        api(() => network.future),
      );
      expect(find.text('Cached friend'), findsWidgets);
      network.complete(response([], status: 500));
      await frames(tester);
      expect(find.text('Cached friend'), findsWidgets);
      expect(find.text('更新失敗，暫時顯示上次的聊天室。'), findsOneWidget);
      expect(find.text('還沒有開始深夜對話'), findsNothing);
      await close(tester);
    },
  );
}
