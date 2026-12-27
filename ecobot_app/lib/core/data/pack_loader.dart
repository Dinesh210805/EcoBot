import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:ecobot_app/core/data/content_store.dart';
import 'package:ecobot_app/core/db/app_database.dart';

/// Copies the data pack `ContentStore` chose into SQLite when its version
/// differs from the installed one.
///
/// - Contract: [ensureSeeded] replaces `items`, `aliases`, `keywords` and
///   `facilities` and sets `meta.pack_version` in one transaction; it never
///   touches `history`. A lower pack version also re-seeds: the shipped pack is
///   the truth.
/// - Fails: a malformed pack (it can only happen if `scripts/build_pack.py`
///   validation was bypassed) throws; the transaction rolls back, so the old
///   rows and version stay and the next launch tries again.
/// - Change together: `scripts/build_pack.py` defines the pack's shape.
class PackLoader {
  /// Seeds [db] from [pack]; returns the version seeded, or null when the
  /// installed pack is already this version.
  static Future<int?> ensureSeeded(Database db, Pack pack) async {
    final version = pack['version'] as int;
    if (await AppDatabase.packVersion(db) == version) return null;

    await db.transaction((txn) async {
      for (final table in ['keywords', 'aliases', 'items', 'facilities']) {
        await txn.delete(table);
      }
      final itemIds = await _insertItems(txn, pack['items'] as List);
      final batch = txn.batch();
      for (final alias in pack['aliases'] as List) {
        batch.insert('aliases', {
          'alias': alias['alias'],
          'item_id': _itemId(itemIds, alias['item'] as String),
        });
      }
      for (final keyword in pack['keywords'] as List) {
        batch.insert('keywords', {
          'pattern': keyword['pattern'],
          'item_id': _itemId(itemIds, keyword['item'] as String),
        });
      }
      for (final facility in pack['facilities'] as List) {
        batch.insert('facilities', _facilityRow(facility));
      }
      batch.insert('meta', {
        'key': 'pack_version',
        'value': '$version',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await batch.commit(noResult: true);
    });
    return version;
  }

  /// Inserts items and returns lower-cased name → row id.
  static Future<Map<String, int>> _insertItems(
    Transaction txn,
    List items,
  ) async {
    final ids = <String, int>{};
    for (final item in items) {
      final name = item['name'] as String;
      ids[name.toLowerCase()] = await txn.insert('items', {
        'name': name,
        'category': item['category'],
        'reason': item['reason'],
        'recyclable': item['recyclable'] == true ? 1 : 0,
        'safety_notes': item['safety_notes'],
        'steps_json': jsonEncode(item['steps'] ?? const []),
        'special_facility': item['special_facility_required'] == true ? 1 : 0,
      });
    }
    return ids;
  }

  static int _itemId(Map<String, int> itemIds, String name) {
    final id = itemIds[name.toLowerCase()];
    if (id == null) throw FormatException('pack names unknown item "$name"');
    return id;
  }

  static Map<String, Object?> _facilityRow(Map<String, dynamic> facility) {
    return {
      'name': facility['name'],
      'lat': facility['lat'],
      'lng': facility['lng'],
      'accepts_json': jsonEncode(facility['accepts']),
      'address': facility['address'],
      'city': facility['city'],
      'pincode': facility['pincode'],
      'hours': facility['hours'],
      'phone': facility['phone'],
      'source': facility['source'],
      'source_date': facility['source_date'],
      'exact': facility['exact'] == true ? 1 : 0,
    };
  }
}
