import 'package:dating_app/services/main_tab_snapshot_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cache = MainTabSnapshotCache.instance;

  setUp(cache.clear);
  tearDown(cache.clear);

  test('main-tab snapshots are isolated by account, epoch and slot', () {
    cache.write<Map<String, Object>>(
      userId: 'alice',
      sessionEpoch: 4,
      slot: 'matching',
      value: <String, Object>{'label': 'cached matching'},
    );

    expect(
      cache.read<Map<String, Object>>(
        userId: 'alice',
        sessionEpoch: 4,
        slot: 'matching',
      ),
      <String, Object>{'label': 'cached matching'},
    );
    expect(
      cache.read<Map<String, Object>>(
        userId: 'alice',
        sessionEpoch: 4,
        slot: 'settings',
      ),
      isNull,
    );
    expect(
      cache.read<Map<String, Object>>(
        userId: 'bob',
        sessionEpoch: 4,
        slot: 'matching',
      ),
      isNull,
    );
  });

  test('new session epoch cannot restore an earlier login snapshot', () {
    cache.write<String>(
      userId: 'alice',
      sessionEpoch: 4,
      slot: 'settings',
      value: 'old',
    );
    cache.write<String>(
      userId: 'alice',
      sessionEpoch: 5,
      slot: 'settings',
      value: 'new',
    );

    expect(
      cache.read<String>(userId: 'alice', sessionEpoch: 4, slot: 'settings'),
      isNull,
    );
    expect(
      cache.read<String>(userId: 'alice', sessionEpoch: 5, slot: 'settings'),
      'new',
    );
  });
}
