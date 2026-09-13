import 'dart:async';
import 'dart:convert';
import 'package:appwrite/appwrite.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/memory_cache_store.dart';

class PendingAccount extends Account {
  PendingAccount() : super(Client());
  final completion = Completer<void>();
  int deletions = 0;
  @override
  Future<void> deleteSession({required String sessionId}) {
    deletions++;
    return completion.future;
  }
}

class SlowStore extends MemoryCacheStore {
  final releaseKeys = Completer<List<String>>();
  @override
  Future<List<String>> keys() => releaseKeys.future;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppSession.instance.user = {'\$id': 'old'};
    AppSession.instance.mode = SessionMode.online;
    AppSession.instance.explicitlySignedOut = false;
  });
  tearDown(() {
    AppCache.instanceForTesting = null;
    AppSession.instance.user = null;
    AppSession.instance.explicitlySignedOut = false;
    AppSession.instance.mode = SessionMode.signedOut;
  });

  testWidgets('logout revokes locally immediately and bounds remote wait', (
    tester,
  ) async {
    final account = PendingAccount();
    final auth = AuthService(account: account);
    final pending = auth.logout();
    expect(AppSession.instance.userId, isNull);
    expect(AppSession.instance.explicitlySignedOut, isTrue);
    expect(identical(pending, auth.logout()), isTrue);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await pending;
    expect(account.deletions, 1);
    expect(await auth.refreshCurrentUser(), isNull);
    account.completion.complete();
    await tester.pump();
  });

  test('slow old-account cache cleanup cannot erase a newer login', () async {
    final store = SlowStore();
    AppCache.instanceForTesting = AppCache(store: store);
    final logout = AppSession.instance.signOut();
    final login = AppSession.instance.verified({'\$id': 'new'});
    store.releaseKeys.complete([]);
    await Future.wait([logout, login]);
    final session = jsonDecode(utf8.decode(store.entries['session:v1']!));
    expect(session['user']['\$id'], 'new');
    expect(AppSession.instance.userId, 'new');
  });

  testWidgets('push cleanup precedes remote revocation, not local revocation', (
    tester,
  ) async {
    final push = Completer<void>();
    final account = PendingAccount();
    final auth = AuthService(account: account);
    final logout = auth.logout(beforeRemote: push.future);
    expect(AppSession.instance.userId, isNull);
    expect(account.deletions, 0);
    push.complete();
    await tester.pump();
    expect(account.deletions, 1);
    account.completion.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await logout;
  });
}
