import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/models/waste_classification.dart';

/// Reads and writes the `history` table.
///
/// - Writes: `history`; reads `meta.pack_version` (via `AppDatabase.packVersion`).
class HistoryService {
  /// Saves one answer with how it was made, so a reported bad answer can be
  /// reproduced (method, model, pack version).
  ///
  /// [inputKind] is `text` or `photo`.
  Future<void> saveClassification(
    ClassificationResult result, {
    required String inputKind,
  }) async {
    final db = await AppDatabase.database;
    final classification = result.classification;
    await db.insert('history', {
      'id': classification.id,
      'item_name': classification.itemName,
      'category': classification.category,
      'bin_color': classification.binColor,
      'bin_label': classification.binLabel,
      'recyclable': classification.recyclable ? 1 : 0,
      'confidence': classification.confidence,
      'reason': classification.reason,
      'preparation_steps': classification.preparationSteps.join('|'),
      'safety_notes': classification.safetyNotes,
      'special_facility_required': classification.specialFacilityRequired
          ? 1
          : 0,
      'source': classification.source.name,
      'timestamp': classification.timestamp.toIso8601String(),
      'input_kind': inputKind,
      'method': result.method,
      'response_ms': result.responseTimeMs,
      'safety_override': result.safetyOverride,
      'model_id': result.modelId,
      'pack_version': await AppDatabase.packVersion(db),
    });
  }

  /// The newest [limit] answers, newest first. A non-empty [query] keeps
  /// only items whose name contains it, ignoring case.
  Future<List<WasteClassification>> getHistory({
    String query = '',
    int limit = 50,
  }) async {
    final db = await AppDatabase.database;
    final text = query.trim();
    final rows = await db.query(
      'history',
      where: text.isEmpty ? null : r"item_name LIKE ? ESCAPE '\'",
      whereArgs: text.isEmpty ? null : ['%${_escapeLike(text)}%'],
      orderBy: 'timestamp DESC',
      limit: limit,
    );

    return rows
        .map(
          (row) => WasteClassification(
            id: row['id'] as String,
            itemName: row['item_name'] as String,
            category: row['category'] as String,
            binColor: row['bin_color'] as String,
            binLabel: row['bin_label'] as String,
            recyclable: row['recyclable'] == 1,
            confidence: row['confidence'] as String? ?? 'medium',
            reason: row['reason'] as String? ?? '',
            preparationSteps:
                (row['preparation_steps'] as String?)?.split('|') ?? [],
            safetyNotes: row['safety_notes'] as String?,
            specialFacilityRequired: row['special_facility_required'] == 1,
            source: ClassificationSource.values.firstWhere(
              (e) => e.name == row['source'],
              orElse: () => ClassificationSource.local,
            ),
            timestamp: DateTime.parse(row['timestamp'] as String),
          ),
        )
        .toList();
  }

  /// Deletes the one answer with [id]; other rows are untouched.
  Future<void> deleteEntry(String id) async {
    final db = await AppDatabase.database;
    await db.delete('history', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearHistory() async {
    final db = await AppDatabase.database;
    await db.delete('history');
  }

  /// [text] with LIKE's wildcards (and the escape character) escaped.
  static String _escapeLike(String text) => text
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');
}
