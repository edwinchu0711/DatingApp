import 'dart:io';

import 'package:dating_app/services/appwrite_config.dart';
import 'package:dating_app/services/appwrite_tls_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'TLS policy defaults to strict and production endpoint stays unchanged',
    () {
      expect(allowDevelopmentSelfSigned, isFalse);
      // Do not start SDK cookie/device initialization just to inspect policy.
      // The factory binding is checked below; product/profile/debug compiled
      // policy variants run through the pure Dart probe separately.
      expect(AppwriteConfig.endpoint, 'https://appwrite.misproject.us.ci/v1');
    },
  );

  test(
    'Appwrite factory uses the compile-time TLS policy, no unconditional bypass',
    () {
      final source = File(
        'lib/services/appwrite_config.dart',
      ).readAsStringSync();
      expect(
        source,
        contains('setSelfSigned(status: allowDevelopmentSelfSigned)'),
      );
      expect(source, isNot(contains('setSelfSigned(status: true)')));
    },
  );

  test('Android release is wired exclusively to guarded release signing', () {
    final source = File('android/app/build.gradle.kts').readAsStringSync();
    expect(
      source,
      contains('apply(from = rootProject.file("release-signing.gradle"))'),
    );
    expect(source, contains('create("release")'));
    expect(
      source,
      contains('signingConfig = signingConfigs.getByName("release")'),
    );
    expect(source, isNot(contains('signingConfigs.getByName("debug")')));
    expect(source, isNot(contains('hasReleaseKey')));
    // No version bump or task-name-only command-line preflight.
    expect(source, contains('versionCode = flutter.versionCode'));
    expect(source, isNot(contains('startParameter.taskNames')));
  });
}
