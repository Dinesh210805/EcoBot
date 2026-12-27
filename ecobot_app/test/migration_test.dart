import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/services/history_service.dart';
import 'package:ecobot_app/models/waste_classification.dart';

/// The v2 schema exactly as `AppDatabase._createEmptyDatabase` created it on
/// phones. Frozen here on purpose: the app no longer contains this DDL.
const _v2Schema = [
  'CREATE TABLE waste_items (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT '
      'NOT NULL, category TEXT NOT NULL, bin_color TEXT NOT NULL, bin_label '
      'TEXT NOT NULL, recyclable INTEGER DEFAULT 0, hazardous INTEGER DEFAULT '
      '0, special_facility_required INTEGER DEFAULT 0, aliases TEXT, '
      'preparation_steps TEXT)',
  'CREATE TABLE facilities (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT '
      'NOT NULL, address TEXT NOT NULL, city TEXT, pin_code TEXT, phone TEXT, '
      'latitude REAL, longitude REAL, accepted_categories TEXT, verified '
      'INTEGER DEFAULT 0)',
  'CREATE TABLE history (id TEXT PRIMARY KEY, item_name TEXT NOT NULL, '
      'category TEXT NOT NULL, bin_color TEXT NOT NULL, bin_label TEXT NOT '
      'NULL, recyclable INTEGER, confidence TEXT, reason TEXT, '
      'preparation_steps TEXT, safety_notes TEXT, special_facility_required '
      'INTEGER, source TEXT, timestamp TEXT NOT NULL)',
  "CREATE TABLE complaints (id TEXT PRIMARY KEY, description TEXT NOT NULL, "
      "image_path TEXT, latitude REAL, longitude REAL, address TEXT, status "
      "TEXT DEFAULT 'pending', category TEXT DEFAULT 'missed_pickup', "
      "created_at TEXT NOT NULL, resolved_at TEXT, resolution TEXT)",
  "CREATE TABLE gamification (total_classifications INTEGER DEFAULT 0, "
      "on_device_classifications INTEGER DEFAULT 0, streak_days INTEGER "
      "DEFAULT 0, best_streak INTEGER DEFAULT 0, trees_grown INTEGER DEFAULT "
      "0, organisms_saved INTEGER DEFAULT 0, total_co2_saved REAL DEFAULT 0, "
      "challenges_completed INTEGER DEFAULT 0, last_active_date TEXT, "
      "completed_challenge_ids TEXT DEFAULT '')",
  'CREATE TABLE collection_schedule (id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'ward_name TEXT NOT NULL, day_of_week TEXT NOT NULL, category TEXT NOT '
      'NULL, start_time TEXT, end_time TEXT, notes TEXT)',
];

/// The v3 schema exactly as `AppDatabase.createSchemaV3` created it on phones
/// (before `corrections`). Frozen here on purpose, like [_v2Schema].
const _v3Schema = [
  'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  'CREATE TABLE items (id INTEGER PRIMARY KEY, '
      'name TEXT NOT NULL UNIQUE COLLATE NOCASE, category TEXT NOT NULL, '
      'reason TEXT, recyclable INTEGER NOT NULL, safety_notes TEXT, '
      'steps_json TEXT NOT NULL, special_facility INTEGER NOT NULL)',
  'CREATE TABLE aliases (alias TEXT PRIMARY KEY COLLATE NOCASE, '
      'item_id INTEGER NOT NULL REFERENCES items(id))',
  'CREATE TABLE keywords (id INTEGER PRIMARY KEY, pattern TEXT NOT NULL, '
      'item_id INTEGER NOT NULL REFERENCES items(id))',
  'CREATE TABLE facilities (id INTEGER PRIMARY KEY, name TEXT NOT NULL, '
      'lat REAL NOT NULL, lng REAL NOT NULL, accepts_json TEXT NOT NULL, '
      'address TEXT, city TEXT, pincode TEXT, hours TEXT, phone TEXT, '
      'source TEXT NOT NULL, source_date TEXT NOT NULL)',
  'CREATE TABLE history (id TEXT PRIMARY KEY, item_name TEXT NOT NULL, '
      'category TEXT NOT NULL, bin_color TEXT NOT NULL, '
      'bin_label TEXT NOT NULL, recyclable INTEGER, confidence TEXT, '
      'reason TEXT, preparation_steps TEXT, safety_notes TEXT, '
      'special_facility_required INTEGER, source TEXT, timestamp TEXT NOT NULL, '
      'input_kind TEXT, method TEXT, response_ms INTEGER, '
      'safety_override TEXT, model_id TEXT, pack_version INTEGER)',
];

Future<String> _v3File(Directory dir) async {
  final path = join(dir.path, 'v3.db');
  final db = await openDatabase(
    path,
    version: 3,
    onCreate: (db, _) async {
      for (final sql in _v3Schema) {
        await db.execute(sql);
      }
    },
  );
  for (var n = 1; n <= 2; n++) {
    await db.insert('history', {..._historyRow(n), 'method': 'lookup'});
  }
  await db.close();
  return path;
}

/// The v4 schema: v3 plus `corrections`. Frozen here on purpose.
Future<String> _v4File(Directory dir) async {
  final path = join(dir.path, 'v4.db');
  final db = await openDatabase(
    path,
    version: 4,
    onCreate: (db, _) async {
      for (final sql in [
        ..._v3Schema,
        'CREATE TABLE corrections (item TEXT PRIMARY KEY, '
            'category TEXT NOT NULL, created_at TEXT NOT NULL)',
      ]) {
        await db.execute(sql);
      }
    },
  );
  await db.insert('corrections', {
    'item': 'tetrapak',
    'category': 'dry_waste',
    'created_at': '2026-12-04T10:00:00.000',
  });
  await db.insert('facilities', {
    'name': 'E-Parisaraa',
    'lat': 12.8,
    'lng': 77.6,
    'accepts_json': '["e_waste"]',
    'source': 'CPCB',
    'source_date': '2023-06-08',
  });
  await db.close();
  return path;
}

Map<String, Object?> _historyRow(int n) => {
  'id': 'h$n',
  'item_name': 'item $n',
  'category': 'dry_waste',
  'bin_color': 'blue',
  'bin_label': 'Dry Recyclable',
  'recyclable': 1,
  'confidence': 'high',
  'reason': 'reason $n',
  'preparation_steps': 'Rinse|Dry',
  'safety_notes': null,
  'special_facility_required': 0,
  'source': 'local',
  'timestamp': '2026-11-0${n}T10:00:00.000',
};

Future<String> _v2File(Directory dir) async {
  final path = join(dir.path, 'v2.db');
  final db = await openDatabase(
    path,
    version: 2,
    onCreate: (db, _) async {
      for (final sql in _v2Schema) {
        await db.execute(sql);
      }
    },
  );
  for (var n = 1; n <= 3; n++) {
    await db.insert('history', _historyRow(n));
  }
  for (final name in ['Plastic Bottle', 'Newspaper']) {
    await db.insert('waste_items', {
      'name': name,
      'category': 'dry_waste',
      'bin_color': 'blue',
      'bin_label': 'Dry Recyclable',
    });
  }
  await db.close();
  return path;
}

Future<Set<String>> _tables(Database db) async {
  final rows = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite_%'",
  );
  return rows.map((row) => row['name'] as String).toSet();
}

Future<List<String>> _columns(Database db, String table) async {
  final rows = await db.rawQuery('PRAGMA table_info($table)');
  return rows.map((row) => row['name'] as String).toList();
}

void main() {
  late Directory dir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ecobot_migration_');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  test('upgrade from v2 keeps history and drops cut tables', () async {
    final db = await AppDatabase.openAt(await _v2File(dir));

    expect(await db.getVersion(), AppDatabase.schemaVersion);
    final history = await db.query('history', orderBy: 'id');
    expect(history, hasLength(3));
    for (var n = 1; n <= 3; n++) {
      final row = history[n - 1];
      _historyRow(n).forEach((key, value) => expect(row[key], value));
      for (final added in [
        'input_kind',
        'method',
        'response_ms',
        'safety_override',
        'model_id',
        'pack_version',
      ]) {
        expect(row.containsKey(added), isTrue, reason: added);
        expect(row[added], isNull, reason: added);
      }
    }
    final tables = await _tables(db);
    for (final gone in [
      'waste_items',
      'complaints',
      'gamification',
      'collection_schedule',
    ]) {
      expect(tables, isNot(contains(gone)));
    }
    await db.close();
  });

  test('upgrade from v3 keeps history and adds corrections', () async {
    final db = await AppDatabase.openAt(await _v3File(dir));

    expect(await db.getVersion(), AppDatabase.schemaVersion);
    final history = await db.query('history', orderBy: 'id');
    expect(history.map((row) => row['method']), ['lookup', 'lookup']);
    expect(await _tables(db), contains('corrections'));
    expect(await db.query('corrections'), isEmpty);
    await db.close();
  });

  test(
    'upgrade from v4 keeps corrections and marks old places inexact',
    () async {
      final db = await AppDatabase.openAt(await _v4File(dir));

      expect(await db.query('corrections'), hasLength(1));
      expect((await db.query('facilities')).single['exact'], 0);
      await db.close();
    },
  );

  for (final (name, file) in [
    ('v2', _v2File),
    ('v3', _v3File),
    ('v4', _v4File),
  ]) {
    test('a fresh schema equals one migrated from $name', () async {
      final migrated = await AppDatabase.openAt(await file(dir));
      final fresh = await AppDatabase.openAt(join(dir.path, 'fresh.db'));

      final tables = await _tables(fresh);
      expect(await _tables(migrated), tables);
      for (final table in tables) {
        expect(
          await _columns(migrated, table),
          await _columns(fresh, table),
          reason: table,
        );
      }
      await migrated.close();
      await fresh.close();
    });
  }

  test('history writes how the answer was made', () async {
    // HistoryService opens the app database through getDatabasesPath(), so
    // point that at the temp folder for this test.
    await databaseFactory.setDatabasesPath(dir.path);
    final classification = WasteClassification(
      id: 'r1',
      itemName: 'raddi',
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      confidence: 'medium',
      reason: 'Paper.',
      preparationSteps: const ['Keep dry'],
      specialFacilityRequired: false,
      source: ClassificationSource.local,
      timestamp: DateTime(2026, 11, 29),
    );
    await HistoryService().saveClassification(
      ClassificationResult(
        classification: classification,
        method: 'lookup_keyword',
        responseTimeMs: 4,
      ),
      inputKind: 'text',
    );

    final db = await AppDatabase.database;
    final row = (await db.query('history')).single;
    expect(row['method'], 'lookup_keyword');
    expect(row['response_ms'], 4);
    expect(row['input_kind'], 'text');
    expect(row['model_id'], isNull);
    expect(row['pack_version'], isNull);
    await db.close();
  });
}
