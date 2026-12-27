import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Reads the main manifest: the debug one adds INTERNET by itself, so a debug
/// build works even when the release build could not download the model.
void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();

  for (final permission in [
    'INTERNET',
    'ACCESS_COARSE_LOCATION',
    'ACCESS_FINE_LOCATION',
  ]) {
    test('a release build declares $permission', () {
      expect(manifest, contains('"android.permission.$permission"'));
    });
  }

  test('the name under the icon is EcoBot', () {
    expect(manifest, contains('android:label="EcoBot"'));
  });
}
