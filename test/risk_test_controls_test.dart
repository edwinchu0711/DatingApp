import 'package:dating_app/services/risk_test_controls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _configuredIds = String.fromEnvironment(
  'RISK_TEST_USER_IDS',
  defaultValue: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    RiskTestControls.clearSessionOverridesForTesting();
  });

  test('test user allowlist is trimmed and ignores empty entries', () {
    expect(
      RiskTestControls.parseAllowedIdsForTesting(' user-a, ,user-b,user-a '),
      <String>{'user-a', 'user-b'},
    );
  });

  test('seed test accounts can always access frontend cooldown controls', () {
    expect(RiskTestControls.canSkipFor('seed_user_01'), isTrue);
    expect(RiskTestControls.canSkipFor('seed_user_04'), isTrue);
    expect(RiskTestControls.canSkipFor('real-user'), isFalse);
  });

  test('additional user IDs still require build flag and allowlist', () {
    final configured = _configuredIds
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList();
    final userId = configured.isEmpty ? 'not-configured' : configured.first;
    final expected = RiskTestControls.enabled && configured.contains(userId);

    expect(RiskTestControls.canSkipFor(userId), expected);
    expect(RiskTestControls.canSkipFor('not-allowlisted'), isFalse);
  });

  test(
    'frontend skip survives a full app reload until backend expiry',
    () async {
      final now = DateTime.utc(2026, 9, 1, 12);
      expect(
        await RiskTestControls.skipCooldown(
          userId: 'seed_user_01',
          conversationId: 'conversation',
          remainingSeconds: 1800,
          now: now,
        ),
        isTrue,
      );
      RiskTestControls.clearSessionOverridesForTesting();

      expect(
        await RiskTestControls.isCooldownSkipped(
          userId: 'seed_user_01',
          conversationId: 'conversation',
          remainingSeconds: 1700,
          now: now.add(const Duration(seconds: 100)),
        ),
        isTrue,
      );
    },
  );

  test('a newer backend cooldown supersedes an older local skip', () async {
    final now = DateTime.utc(2026, 9, 1, 12);
    await RiskTestControls.skipCooldown(
      userId: 'seed_user_01',
      conversationId: 'conversation',
      remainingSeconds: 60,
      now: now,
    );
    RiskTestControls.clearSessionOverridesForTesting();

    expect(
      await RiskTestControls.isCooldownSkipped(
        userId: 'seed_user_01',
        conversationId: 'conversation',
        remainingSeconds: 1800,
        now: now.add(const Duration(seconds: 1)),
      ),
      isFalse,
    );
  });

  test('expired backend cooldown clears the local override', () async {
    final now = DateTime.utc(2026, 9, 1, 12);
    await RiskTestControls.skipCooldown(
      userId: 'seed_user_01',
      conversationId: 'conversation',
      remainingSeconds: 10,
      now: now,
    );

    expect(
      await RiskTestControls.isCooldownSkipped(
        userId: 'seed_user_01',
        conversationId: 'conversation',
        remainingSeconds: 0,
        now: now.add(const Duration(seconds: 11)),
      ),
      isFalse,
    );
  });
}
