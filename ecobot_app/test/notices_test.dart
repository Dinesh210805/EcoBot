import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The licences page shows a bundled copy of the repo's notices; it must not
/// drift from the file people edit.
void main() {
  test('bundled notices equal the repo-root THIRD_PARTY_NOTICES.md', () {
    String read(String path) =>
        File(path).readAsStringSync().replaceAll('\r\n', '\n');

    expect(
      read('assets/THIRD_PARTY_NOTICES.md'),
      read('../THIRD_PARTY_NOTICES.md'),
      reason: 'Copy THIRD_PARTY_NOTICES.md into ecobot_app/assets/.',
    );
  });
}
