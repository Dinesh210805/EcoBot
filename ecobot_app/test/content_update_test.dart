import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

import 'package:ecobot_app/core/data/content_store.dart';
import 'package:ecobot_app/core/data/content_updater.dart';

/// The shipped pack with [changes], as JSON.
String _pack([Map<String, Object?> changes = const {}]) {
  final pack = jsonDecode(File('assets/pack/pack.json').readAsStringSync());
  return jsonEncode({...pack as Pack, ...changes});
}

void main() {
  late Directory dir;
  late ContentStore store;
  final bundled = _pack();
  final version = (jsonDecode(bundled) as Pack)['version'] as int;
  final newer = _pack({'version': version + 1});

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ecobot_content_');
    store = ContentStore(dir);
  });
  tearDown(() => dir.delete(recursive: true));

  Future<int> usedVersion() async =>
      (await store.newest(bundled))['version'] as int;

  group('the pack in use', () {
    test('is the bundled one until something is downloaded', () async {
      expect(await usedVersion(), version);
    });

    test('is a newer download', () async {
      await store.save(newer);
      expect(await usedVersion(), version + 1);
    });

    for (final (name, text) in [
      ('older', _pack({'version': version - 1})),
      ('cut off', newer.substring(0, 5000)),
      ('for a later app', _pack({'version': version + 1, 'format': 99})),
      ('without guides', _pack({'version': version + 1, 'guides': []})),
      ('not a pack', '[]'),
    ]) {
      test('is never a download that is $name', () async {
        await store.save(text);
        expect(await usedVersion(), version);
      });
    }
  });

  group('Check for new content', () {
    Future<(ContentUpdate, List<int>)> update(
      Future<String> Function() fetch, {
      bool refuse = false,
    }) async {
      final installed = <int>[];
      final outcome = await ContentUpdater(
        store: store,
        fetch: fetch,
        install: (pack) async {
          if (refuse) throw const FormatException('unknown item');
          installed.add(pack['version'] as int);
        },
      ).run(version);
      return (outcome, installed);
    }

    test('installs and keeps newer content', () async {
      final (outcome, installed) = await update(() async => newer);
      expect(outcome, ContentUpdate.updated);
      expect(installed, [version + 1]);
      expect(await usedVersion(), version + 1);
    });

    test('changes nothing when there is nothing newer', () async {
      final (outcome, installed) = await update(() async => bundled);
      expect(outcome, ContentUpdate.upToDate);
      expect(installed, isEmpty);
    });

    test(
      'offline, a web page or a bad row keep the last good content',
      () async {
        final offline = await update(() => throw const SocketException('no'));
        final page = await update(() async => '<html></html>');
        final broken = await update(() async => newer, refuse: true);
        for (final (outcome, installed) in [offline, page, broken]) {
          expect(outcome, ContentUpdate.failed);
          expect(installed, isEmpty);
        }
        expect(dir.listSync().map((f) => basename(f.path)), isEmpty);
      },
    );
  });

  test('a guide link that is not https is refused', () {
    for (final url in ['intent://x', 'tel:112', 'http://a.in', 'https:', '']) {
      final pack = jsonDecode(newer) as Pack;
      pack['guides'][0]['sources'][0]['url'] = url;
      expect(checkedPackVersion(pack), isNull, reason: url);
    }
  });

  test('an item in an unknown category is refused', () {
    final pack = jsonDecode(newer) as Pack;
    (pack['items'] as List).first['category'] = 'plastic';
    expect(checkedPackVersion(pack), isNull);
  });
}
