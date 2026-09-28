// Pure Dart compile-time probe: no Flutter startup, credentials or network.
import 'dart:convert';
import 'dart:io';
import 'package:dating_app/services/appwrite_tls_policy.dart';

void main() {
  stdout.writeln(
    jsonEncode({
      'product': const bool.fromEnvironment('dart.vm.product'),
      'profile': const bool.fromEnvironment('dart.vm.profile'),
      'optIn': const bool.fromEnvironment('APPWRITE_ALLOW_SELF_SIGNED'),
      'allowSelfSigned': allowDevelopmentSelfSigned,
    }),
  );
}
