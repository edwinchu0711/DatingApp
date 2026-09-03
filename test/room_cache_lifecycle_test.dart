import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/cache/room_cache_mixin.dart';
import 'support/memory_cache_store.dart';

class TestRoom extends StatefulWidget {
  final AppCache cache;
  const TestRoom({super.key, required this.cache});
  @override
  State<TestRoom> createState() => TestRoomState();
}

class TestRoomState extends State<TestRoom> with RoomCacheMixin<TestRoom> {
  @override
  AppCache get conversationCache => widget.cache;
  @override
  Map<String, dynamic>? exportRoomSnapshot() => {
    'messages': [
      {'content': 'remember me'},
    ],
  };
  @override
  void applyRoomSnapshot(Map<String, dynamic> snapshot) {}
  @override
  Future<void> refreshCachedRoom() async {}
  @override
  Widget build(BuildContext context) => const SizedBox();
  void change() => setState(() {});
}

void main() {
  testWidgets(
    'deleting an active room cancels pending and disposal snapshot writes',
    (tester) async {
      final cache = AppCache(store: MemoryCacheStore());
      final key = GlobalKey<TestRoomState>();
      await tester.pumpWidget(
        MaterialApp(
          home: TestRoom(key: key, cache: cache),
        ),
      );
      await key.currentState!.bindRoomCache('alice', 'public:room');
      key.currentState!.change();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        await MessageCache(cache: cache).load('alice', 'public:room'),
        isNotNull,
      );
      key.currentState!.change();
      await key.currentState!.forgetRoomCache();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(
        await MessageCache(cache: cache).load('alice', 'public:room'),
        isNull,
      );
    },
  );
}
