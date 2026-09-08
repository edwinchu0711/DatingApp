import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/mediator_private_chat_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_cache_store.dart';

void main() {
  testWidgets(
    'cached private chat opens bottom-anchored without scroll animation',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final previousCache = AppCache.instanceForTesting;
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      final cache = AppCache(store: MemoryCacheStore());
      AppCache.instanceForTesting = cache;
      AppSession.instance.user = models.User.fromMap(<String, dynamic>{
        r'$id': 'owner',
        'name': '測試使用者',
        'status': true,
        'emailVerification': false,
        'phoneVerification': false,
        'mfa': false,
        'prefs': <String, dynamic>{},
        'targets': <dynamic>[],
      }).toMap();
      AppSession.instance.mode = SessionMode.offline;
      addTearDown(() {
        PushNotificationService.instance.didChangeAppLifecycleState(
          AppLifecycleState.paused,
        );
        AppCache.instanceForTesting = previousCache;
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      await MessageCache(cache: cache).save(
        'owner',
        'private:other',
        List<Map<String, dynamic>>.generate(
          20,
          (index) => <String, dynamic>{
            'id': 'message-$index',
            'timestamp': index.toDouble(),
            'content': '第 $index 則',
            'is_me': index.isEven,
            'metadata': <String, dynamic>{},
          },
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: MediatorPrivateChatPage(
            currentUserId: 'owner',
            otherUserId: 'other',
            otherUserName: '小明',
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final reversedList = find.byWidgetPredicate(
        (widget) => widget is ListView && widget.reverse,
      );
      expect(reversedList, findsOneWidget);
      final scrollable = find.descendant(
        of: reversedList,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable && widget.axisDirection == AxisDirection.up,
        ),
      );
      expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
      expect(find.text('第 19 則'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      PushNotificationService.instance.didChangeAppLifecycleState(
        AppLifecycleState.paused,
      );
    },
  );
}
