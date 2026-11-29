import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ecobot_app/core/ai/model_catalog.dart';

/// A valid two-entry allowlist; each test breaks one thing in a copy of it.
List<Map<String, dynamic>> _validEntries() => [
  {
    'id': 'a',
    'name': 'Model A',
    'url': 'https://huggingface.co/org/a/resolve/main/a.litertlm',
    'sizeInBytes': 100,
    'sha256': 'a' * 64,
    'minDeviceMemoryInGb': 6,
    'licenseUrl': 'https://huggingface.co/org/a',
    'isDefault': true,
  },
  {
    'id': 'b',
    'name': 'Model B',
    'url': 'https://huggingface.co/org/b/resolve/main/b.litertlm',
    'sizeInBytes': 200,
    'sha256': 'b' * 64,
    'minDeviceMemoryInGb': 8,
    'licenseUrl': 'https://huggingface.co/org/b',
    'isDefault': false,
  },
];

ModelCatalog _parseWith(void Function(List<Map<String, dynamic>>) breakIt) {
  final entries = _validEntries();
  breakIt(entries);
  return ModelCatalog.parse(jsonEncode(entries));
}

void main() {
  test('the shipped allowlist parses with E2B as default', () {
    final catalog = ModelCatalog.parse(
      File('assets/models.json').readAsStringSync(),
    );
    expect(catalog.entries.map((e) => e.id), ['gemma-4-e2b', 'gemma-4-e4b']);
    expect(catalog.defaultEntry.id, 'gemma-4-e2b');
    expect(catalog.defaultEntry.fileName, 'gemma-4-E2B-it.litertlm');
    expect(catalog.bySize(3659530240)?.id, 'gemma-4-e4b');
    expect(catalog.bySize(1), isNull);
    expect(catalog.byId('nope'), isNull);
  });

  test('a valid list parses', () {
    expect(_parseWith((_) {}).entries, hasLength(2));
  });

  test('a 63-character sha256 throws', () {
    expect(
      () => _parseWith((e) => e[0]['sha256'] = 'a' * 63),
      throwsFormatException,
    );
  });

  test('an http url throws', () {
    expect(
      () => _parseWith(
        (e) =>
            e[0]['url'] = 'http://huggingface.co/org/a/resolve/main/a.litertlm',
      ),
      throwsFormatException,
    );
  });

  test('two defaults throw', () {
    expect(
      () => _parseWith((e) => e[1]['isDefault'] = true),
      throwsFormatException,
    );
  });

  test('a duplicate size throws', () {
    expect(
      () => _parseWith((e) => e[1]['sizeInBytes'] = 100),
      throwsFormatException,
    );
  });

  test('a missing field throws', () {
    expect(
      () => _parseWith((e) => e[0].remove('licenseUrl')),
      throwsFormatException,
    );
  });
}
