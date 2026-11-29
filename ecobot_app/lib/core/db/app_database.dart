import 'dart:convert';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:ecobot_app/core/geo/haversine.dart';

/// The app's single SQLite database (`ecobot.db`), schema version 3.
///
/// - Contract: `items`, `aliases`, `keywords` and `facilities` are owned by the
///   data pack and replaced wholesale by `PackLoader`; `history` and `meta`
///   belong to the phone and survive every pack and schema change.
/// - Writes: `meta.pack_version` (by `PackLoader`), `history` (by
///   `HistoryService`).
/// - Change together: `test/migration_test.dart` holds a frozen copy of the v2
///   schema; a new version adds a step to [migrate] and a case to that test.
class AppDatabase {
  static const int schemaVersion = 3;
  static Database? _database;

  static Future<Database> get database async {
    return _database ??= await openAt(
      join(await getDatabasesPath(), 'ecobot.db'),
    );
  }

  /// Opens (creating or upgrading as needed) the database file at [path].
  static Future<Database> openAt(String path) {
    return openDatabase(
      path,
      version: schemaVersion,
      onCreate: (db, _) => createSchemaV3(db),
      onUpgrade: migrate,
    );
  }

  /// Tables a fresh install gets. Also run by [migrate] for the pack tables.
  static const List<String> _packTablesV3 = [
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
  ];

  /// The v2 history columns, unchanged in v3.
  static const String _historyV2 =
      'CREATE TABLE history (id TEXT PRIMARY KEY, item_name TEXT NOT NULL, '
      'category TEXT NOT NULL, bin_color TEXT NOT NULL, '
      'bin_label TEXT NOT NULL, recyclable INTEGER, confidence TEXT, '
      'reason TEXT, preparation_steps TEXT, safety_notes TEXT, '
      'special_facility_required INTEGER, source TEXT, timestamp TEXT NOT NULL)';

  /// Columns v3 adds to history, in order. NULL on rows saved before v3.
  static const Map<String, String> _historyAddedV3 = {
    'input_kind': 'TEXT',
    'method': 'TEXT',
    'response_ms': 'INTEGER',
    'safety_override': 'TEXT',
    'model_id': 'TEXT',
    'pack_version': 'INTEGER',
  };

  static Future<void> createSchemaV3(Database db) async {
    for (final sql in _packTablesV3) {
      await db.execute(sql);
    }
    await db.execute(_historyV2);
    await _addHistoryColumns(db);
  }

  /// Upgrades an older database in place.
  ///
  /// - Contract: never renames or drops a column. Android's system SQLite on
  ///   older API levels lacks RENAME/DROP COLUMN; the laptop's ffi SQLite has
  ///   them, so a test would pass where a phone fails.
  /// - Why: the dropped tables held only seed rows (refilled by `PackLoader`)
  ///   or features that were cut.
  static Future<void> migrate(Database db, int oldVersion, int _) async {
    if (oldVersion < 3) {
      for (final table in [
        'waste_items',
        'facilities',
        'complaints',
        'gamification',
        'collection_schedule',
      ]) {
        await db.execute('DROP TABLE IF EXISTS $table');
      }
      for (final sql in _packTablesV3) {
        await db.execute(sql);
      }
      await _addHistoryColumns(db);
    }
  }

  static Future<void> _addHistoryColumns(Database db) async {
    final existing = (await db.rawQuery('PRAGMA table_info(history)'))
        .map((column) => column['name'])
        .toSet();
    for (final entry in _historyAddedV3.entries) {
      if (existing.contains(entry.key)) continue;
      await db.execute(
        'ALTER TABLE history ADD COLUMN ${entry.key} ${entry.value}',
      );
    }
  }

  /// The installed pack version, or null before the first seed.
  static Future<int?> packVersion(Database db) async {
    final rows = await db.query(
      'meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['pack_version'],
    );
    if (rows.isEmpty) return null;
    return int.tryParse(rows.first['value'].toString());
  }

  /// Facilities nearest to a point, optionally only those accepting
  /// [category].
  ///
  /// - Contract: each row has the `facilities` columns plus `accepts` (the
  ///   accepted categories joined with ", ") and `distance_km`, sorted nearest
  ///   first.
  static Future<List<Map<String, dynamic>>> getNearbyFacilities(
    double latitude,
    double longitude, {
    String? category,
    int limit = 10,
  }) async {
    final db = await database;
    final hasCategory = category != null && category.isNotEmpty;
    final rows = await db.query(
      'facilities',
      // The quotes match one whole JSON array element, so "dry_waste" does not
      // also match a category that merely contains it.
      where: hasCategory ? 'accepts_json LIKE ?' : null,
      whereArgs: hasCategory ? ['%"$category"%'] : null,
    );

    final withDistance = rows.map((row) {
      final accepts = (jsonDecode(row['accepts_json'] as String) as List)
          .join(', ');
      final distance = haversineDistance(
        latitude,
        longitude,
        row['lat'] as double,
        row['lng'] as double,
      );
      return {...row, 'accepts': accepts, 'distance_km': distance};
    }).toList();

    withDistance.sort(
      (a, b) =>
          (a['distance_km'] as double).compareTo(b['distance_km'] as double),
    );
    return withDistance.take(limit).toList();
  }

  /// Exact, case-insensitive match on an item name, then on an alias.
  ///
  /// Kept only until the `Lookup` tier replaces `_searchLocalDb`.
  static Future<List<Map<String, dynamic>>> searchWasteItems(
    String query,
  ) async {
    final db = await database;
    final key = query.trim();
    final byName = await db.query(
      'items',
      where: 'name = ?',
      whereArgs: [key],
    );
    if (byName.isNotEmpty) return byName;
    return db.rawQuery(
      'SELECT items.* FROM aliases JOIN items ON items.id = aliases.item_id '
      'WHERE aliases.alias = ?',
      [key],
    );
  }
}
