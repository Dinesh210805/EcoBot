import 'dart:convert';

import 'package:sqflite/sqflite.dart';

/// The user's own answers for items EcoBot got wrong, kept on the phone.
///
/// - Contract: keys are `LookupIndex.canonicalKey` values, so an item and its
///   aliases share one correction. Saving a key again replaces it.
/// - Reads/Writes: the `corrections` table (schema v4). `PackLoader` never
///   touches it, so corrections survive a pack update.
class CorrectionStore {
  CorrectionStore(this._open);

  final Future<Database> Function() _open;

  /// The corrected category for [key], or null when there is none.
  Future<String?> categoryFor(String key) async {
    final rows = await (await _open()).query(
      'corrections',
      columns: ['category'],
      where: 'item = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.first['category'] as String;
  }

  /// Stores [category] for [key], replacing any earlier correction.
  Future<void> save(String key, String category) async {
    await (await _open()).insert('corrections', {
      'item': key,
      'category': category,
      'created_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Every correction, oldest first, as `{item, category, created_at}` rows.
  Future<List<Map<String, Object?>>> all() async {
    return (await _open()).query(
      'corrections',
      columns: ['item', 'category', 'created_at'],
      orderBy: 'created_at',
    );
  }
}

/// [rows] from [CorrectionStore.all] as JSONL, one correction per line, for
/// the Diagnostics export. Empty rows give an empty string.
String correctionsJsonl(List<Map<String, Object?>> rows) {
  return rows.map((row) => '${jsonEncode(row)}\n').join();
}

/// What happened to a correction the user asked for.
sealed class CorrectionOutcome {
  const CorrectionOutcome();
}

/// The correction is stored and answers this item from now on.
final class CorrectionSaved extends CorrectionOutcome {
  const CorrectionSaved();
}

/// The safety guard would not let this item go to the chosen bin; nothing was
/// stored. [reason] is the guard's explanation, for the user.
final class CorrectionRefused extends CorrectionOutcome {
  const CorrectionRefused({required this.keptCategory, required this.reason});

  final String keptCategory;
  final String reason;
}
