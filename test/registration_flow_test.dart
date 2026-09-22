import 'dart:async';
import 'dart:convert';

import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/register_page.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/profile_form_validation.dart';
import 'package:dating_app/services/registration_flow.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const details = RegistrationDetails(
  email: 'new@example.com',
  name: '小月',
  gender: 'female',
  phone: '0912345678',
  age: 25,
  region: '台北市',
  interest: '爬山',
);

class MemoryRegistrationStore extends RegistrationProgressStore {
  RegistrationCheckpoint? saved;
  @override
  Future<RegistrationCheckpoint?> load() async => saved;
  @override
  Future<void> save(RegistrationCheckpoint checkpoint) async =>
      saved = checkpoint;
  @override
  Future<void> clear() async => saved = null;
}

class RegistrationAuth implements AuthService {
  int registrations = 0;
  int profileWrites = 0;
  int logins = 0;
  bool signedIn = false;
  bool failLoginOnce = false;
  bool failProfileOnce = false;
  bool loseProfileResponseOnce = false;
  bool existingAccount = false;
  bool hasProfile = false;
  String currentId = 'new-user';

  models.User get user => models.User.fromMap({
    r'$id': currentId,
    'email': details.email,
    'name': details.name,
    'status': true,
    'emailVerification': false,
    'phoneVerification': false,
    'mfa': false,
    'prefs': <String, dynamic>{},
    'targets': <dynamic>[],
  });

  @override
  Future<models.User> register(
    String email,
    String password,
    String name,
  ) async {
    registrations++;
    if (existingAccount) throw AppwriteException('already exists', 409);
    return user;
  }

  @override
  Future<models.Session> login(String email, String password) async {
    logins++;
    if (failLoginOnce) {
      failLoginOnce = false;
      throw AppwriteException('network interrupted', 503);
    }
    signedIn = true;
    return models.Session.fromMap({
      r'$id': 'session',
      'current': true,
      'factors': <String>[],
    });
  }

  @override
  Future<models.User?> getCurrentUser() async => signedIn ? user : null;
  @override
  Future<models.User?> refreshCurrentUser() async => signedIn ? user : null;

  @override
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) async {
    if (!hasProfile) {
      throw AppwriteException('missing', 404, 'document_not_found');
    }
    return models.Document.fromMap({
      r'$id': userId,
      'name': 'existing profile',
    });
  }

  @override
  Future<models.Document?> createUserProfile({
    required String userId,
    required String name,
    required String gender,
    required String phone,
    required int age,
    required String region,
    String? photoId,
    String? interest,
  }) async {
    profileWrites++;
    if (failProfileOnce) {
      failProfileOnce = false;
      throw AppwriteException('offline', 503);
    }
    hasProfile = true;
    if (loseProfileResponseOnce) {
      loseProfileResponseOnce = false;
      throw TimeoutException('response lost after server commit');
    }
    return getUserProfile(userId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected ${invocation.memberName}');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('registration only confirms leaving when fields have changed', (
    tester,
  ) async {
    final flow = RegistrationFlow(
      initializeAnalysis: (_, _) async {},
      auth: RegistrationAuth(),
      store: MemoryRegistrationStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => RegisterPage(registrationFlow: flow),
              ),
            ),
            child: const Text('開始註冊'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('開始註冊'));
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('離開目前的填寫內容？'), findsNothing);
    expect(find.text('開始註冊'), findsOneWidget);
    await tester.tap(find.text('開始註冊'));
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('name_field')),
        matching: find.byType(TextFormField),
      ),
      '還沒完成',
    );
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('離開目前的填寫內容？'), findsOneWidget);
    await tester.tap(find.text('繼續填寫'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('還沒完成'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('shared rules reject blank names, phones and invalid ages', () {
    expect(ProfileFormValidation.name('  '), isNotNull);
    expect(ProfileFormValidation.phone('  '), isNotNull);
    for (final value in ['17', '121', 'abc', '25.5', '']) {
      expect(ProfileFormValidation.age(value), isNotNull);
    }
    expect(ProfileFormValidation.age(' 18 '), isNull);
    expect(ProfileFormValidation.age('120'), isNull);
  });

  test(
    'retry after automatic login fails never creates the account twice',
    () async {
      final auth = RegistrationAuth()..failLoginOnce = true;
      final flow = RegistrationFlow(
        initializeAnalysis: (_, _) async {},
        auth: auth,
        store: MemoryRegistrationStore(),
      );
      await expectLater(
        flow.submit(details: details, password: 'secret123'),
        throwsA(isA<AppwriteException>()),
      );
      expect(flow.checkpoint?.userId, 'new-user');
      await flow.submit(details: details, password: 'secret123');
      expect(auth.registrations, 1);
      expect(auth.logins, 2);
      expect(auth.profileWrites, 1);
    },
  );

  test(
    'restored registration resumes profile setup after process restart',
    () async {
      final auth = RegistrationAuth()..failProfileOnce = true;
      final store = MemoryRegistrationStore();
      final first = RegistrationFlow(
        initializeAnalysis: (_, _) async {},
        auth: auth,
        store: store,
      );
      await expectLater(
        first.submit(details: details, password: 'secret123'),
        throwsA(isA<AppwriteException>()),
      );
      final restarted = RegistrationFlow(
        initializeAnalysis: (_, _) async {},
        auth: auth,
        store: store,
      );
      expect((await restarted.restore())?.details.name, '小月');
      await restarted.submit(details: details, password: 'secret123');
      expect(auth.registrations, 1);
      expect(auth.profileWrites, 2);
      expect(store.saved, isNull);
    },
  );

  test(
    'analysis initialization failure resumes without recreating the account or profile',
    () async {
      final auth = RegistrationAuth();
      final store = MemoryRegistrationStore();
      var initializations = 0;
      Future<void> initialize(String id, String interest) async {
        expect(auth.hasProfile, isTrue);
        initializations++;
        if (initializations == 1) {
          throw TimeoutException('initialization offline');
        }
      }

      final first = RegistrationFlow(
        auth: auth,
        store: store,
        initializeAnalysis: initialize,
      );
      await expectLater(
        first.submit(details: details, password: 'secret123'),
        throwsA(isA<TimeoutException>()),
      );
      expect(store.saved?.userId, 'new-user');
      final second = RegistrationFlow(
        auth: auth,
        store: store,
        initializeAnalysis: initialize,
      );
      await second.restore();
      await second.submit(details: details, password: 'secret123');
      expect(initializations, 2);
      expect(auth.registrations, 1);
      expect(auth.profileWrites, 1);
      expect(store.saved, isNull);
    },
  );

  test(
    'lost profile response is verified before retry and never overwritten',
    () async {
      final auth = RegistrationAuth()..loseProfileResponseOnce = true;
      final flow = RegistrationFlow(
        initializeAnalysis: (_, _) async {},
        auth: auth,
        store: MemoryRegistrationStore(),
      );
      await expectLater(
        flow.submit(details: details, password: 'secret123'),
        throwsA(isA<TimeoutException>()),
      );
      await flow.submit(details: details, password: 'secret123');
      expect(auth.registrations, 1);
      expect(auth.profileWrites, 1);
    },
  );

  test(
    'existing email offers login without touching existing profile',
    () async {
      final auth = RegistrationAuth()..existingAccount = true;
      final flow = RegistrationFlow(
        initializeAnalysis: (_, _) async {},
        auth: auth,
        store: MemoryRegistrationStore(),
      );
      await expectLater(
        flow.submit(details: details, password: 'secret123'),
        throwsA(
          isA<RegistrationFlowException>().having(
            (e) => e.needsLogin,
            'needsLogin',
            true,
          ),
        ),
      );
      expect(auth.profileWrites, 0);
      expect(auth.logins, 0);
    },
  );

  test(
    'wrong signed-in identity cannot complete another account profile',
    () async {
      final store = MemoryRegistrationStore()
        ..saved = const RegistrationCheckpoint(
          userId: 'new-user',
          details: details,
        );
      final auth = RegistrationAuth()
        ..signedIn = true
        ..currentId = 'different-user';
      final flow = RegistrationFlow(
        initializeAnalysis: (_, _) async {},
        auth: auth,
        store: store,
      );
      await flow.restore();
      await expectLater(
        flow.submit(details: details, password: 'secret123'),
        throwsA(isA<RegistrationFlowException>()),
      );
      expect(auth.registrations, 0);
      expect(auth.profileWrites, 0);
    },
  );

  test(
    'photo upload failure is explicit and does not discard account creation',
    () async {
      final auth = RegistrationAuth();
      final flow = RegistrationFlow(
        initializeAnalysis: (_, _) async {},
        auth: auth,
        store: MemoryRegistrationStore(),
      );
      final result = await flow.submit(
        details: details,
        password: 'secret123',
        uploadPhoto: (_) async => throw TimeoutException('upload failed'),
      );
      expect(result.photoUploadFailed, isTrue);
      expect(auth.profileWrites, 1);
    },
  );

  test(
    'uploaded photo is reused if profile creation must be retried',
    () async {
      final auth = RegistrationAuth()..failProfileOnce = true;
      final flow = RegistrationFlow(
        initializeAnalysis: (_, _) async {},
        auth: auth,
        store: MemoryRegistrationStore(),
      );
      var uploads = 0;
      Future<String> upload(String _) async {
        uploads++;
        return 'photo-id';
      }

      await expectLater(
        flow.submit(
          details: details,
          password: 'secret123',
          uploadPhoto: upload,
        ),
        throwsA(isA<AppwriteException>()),
      );
      await flow.submit(
        details: details,
        password: 'secret123',
        uploadPhoto: upload,
      );
      expect(uploads, 1);
    },
  );

  test(
    'photo failure notice survives an analysis failure and restart',
    () async {
      final auth = RegistrationAuth();
      final store = MemoryRegistrationStore();
      final first = RegistrationFlow(
        auth: auth,
        store: store,
        initializeAnalysis: (_, _) async =>
            throw TimeoutException('analysis offline'),
      );
      await expectLater(
        first.submit(
          details: details,
          password: 'secret123',
          uploadPhoto: (_) async => throw TimeoutException('photo offline'),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(store.saved?.profileSaved, isTrue);
      expect(store.saved?.photoPending, isTrue);
      final second = RegistrationFlow(
        auth: auth,
        store: store,
        initializeAnalysis: (_, _) async {},
      );
      await second.restore();
      final result = await second.submit(
        details: details,
        password: 'secret123',
      );
      expect(result.photoUploadFailed, isTrue);
      expect(auth.profileWrites, 1);
    },
  );

  test(
    'persisted checkpoint contains only allowlisted fields and never the password',
    () async {
      SharedPreferences.setMockInitialValues({});
      final auth = RegistrationAuth()..failLoginOnce = true;
      final flow = RegistrationFlow(
        initializeAnalysis: (_, _) async {},
        auth: auth,
      );
      await expectLater(
        flow.submit(details: details, password: 'never-store-this'),
        throwsA(isA<AppwriteException>()),
      );
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(RegistrationProgressStore.key)!;
      expect(raw, isNot(contains('never-store-this')));
      expect(raw, isNot(contains('password')));
      expect(
        (jsonDecode(raw) as Map).keys,
        unorderedEquals([
          'userId',
          'details',
          'photoId',
          'profileSaved',
          'photoPending',
        ]),
      );
      expect((await RegistrationProgressStore().load())?.userId, 'new-user');
    },
  );
}
