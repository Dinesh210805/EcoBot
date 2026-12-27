import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/main.dart';

/// The licences page shows a bundled copy of the repo's notices; it must not
/// drift from the file people edit.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled notices equal the repo-root THIRD_PARTY_NOTICES.md', () {
    String read(String path) =>
        File(path).readAsStringSync().replaceAll('\r\n', '\n');

    expect(
      read('assets/THIRD_PARTY_NOTICES.md'),
      read('../THIRD_PARTY_NOTICES.md'),
      reason: 'Copy THIRD_PARTY_NOTICES.md into ecobot_app/assets/.',
    );
  });

  test('the licence page lists every bundled font with its licence', () async {
    final entries = await thirdPartyNotices().toList();
    final packages = entries.expand((entry) => entry.packages).toSet();

    expect(packages, containsAll(bundledFontLicences.keys));
    for (final entry in entries.skip(1)) {
      final text = entry.paragraphs.map((p) => p.text).join(' ');
      final licence = entry.packages.contains('Lucide icons')
          ? 'ISC License'
          : 'SIL Open Font License';
      expect(text, contains(licence));
    }
  });
}
