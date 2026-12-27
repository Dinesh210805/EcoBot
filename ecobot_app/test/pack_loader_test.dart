import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/core/data/content_store.dart';
import 'package:ecobot_app/core/data/pack_loader.dart';
import 'package:ecobot_app/core/db/app_database.dart';

/// The real shipped pack; tests run from the `ecobot_app` folder.
final _packJson = File('assets/pack/pack.json').readAsStringSync();

/// A fresh copy each time, because some tests change it.
Pack _pack() => jsonDecode(_packJson) as Pack;

Future<int> _count(Database db, String table) async =>
    (await db.rawQuery('SELECT COUNT(*) AS n FROM $table')).first['n'] as int;

void main() {
  late Directory dir;
  late Database db;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ecobot_pack_');
    db = await AppDatabase.openAt(join(dir.path, 'app.db'));
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('first seed loads every pack row', () async {
    final pack = _pack();

    expect(await PackLoader.ensureSeeded(db, _pack()), pack['version']);
    for (final table in ['items', 'aliases', 'keywords', 'facilities']) {
      expect(
        await _count(db, table),
        (pack[table] as List).length,
        reason: table,
      );
    }
    expect(await AppDatabase.packVersion(db), pack['version']);
  });

  test('the same version is a no-op', () async {
    await PackLoader.ensureSeeded(db, _pack());
    final items = await _count(db, 'items');

    expect(await PackLoader.ensureSeeded(db, _pack()), isNull);
    expect(await _count(db, 'items'), items);
  });

  test(
    'a version bump re-seeds once and keeps history and corrections',
    () async {
      await PackLoader.ensureSeeded(db, _pack());
      await db.insert('history', {
        'id': 'h1',
        'item_name': 'raddi',
        'category': 'dry_waste',
        'bin_color': 'blue',
        'bin_label': 'Dry Recyclable',
        'timestamp': '2026-11-29T10:00:00.000',
      });
      await db.insert('corrections', {
        'item': 'tetrapak',
        'category': 'dry_waste',
        'created_at': '2026-12-04T10:00:00.000',
      });

      final pack = _pack();
      final items = pack['items'] as List;
      final oldName = items.first['name'] as String;
      final renamed = '$oldName renamed';
      items.first['name'] = renamed;
      for (final row in [...pack['aliases'] as List, ...pack['keywords']]) {
        if (row['item'] == oldName) row['item'] = renamed;
      }
      final next = (pack['version'] as int) + 1;
      pack['version'] = next;
      final bumped = jsonDecode(jsonEncode(pack)) as Pack;

      expect(await PackLoader.ensureSeeded(db, bumped), next);
      expect(
        await db.query('items', where: 'name = ?', whereArgs: [renamed]),
        hasLength(1),
      );
      expect(
        await db.query('items', where: 'name = ?', whereArgs: [oldName]),
        isEmpty,
      );
      expect(await _count(db, 'history'), 1);
      expect(await _count(db, 'corrections'), 1);
      expect(await PackLoader.ensureSeeded(db, bumped), isNull);
    },
  );

  test('a bad pack rolls back and keeps the old rows', () async {
    await PackLoader.ensureSeeded(db, _pack());
    final items = await _count(db, 'items');

    final pack = _pack();
    final next = (pack['version'] as int) + 1;
    pack['version'] = next;
    (pack['aliases'] as List).add({'alias': 'ghost', 'item': 'no such item'});

    await expectLater(
      PackLoader.ensureSeeded(db, pack),
      throwsFormatException,
    );
    expect(await _count(db, 'items'), items);
    expect(await AppDatabase.packVersion(db), next - 1);
  });
}
