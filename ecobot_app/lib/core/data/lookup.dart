import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/models/waste_classification.dart';

/// How a query matched the data pack.
enum LookupMatch { name, alias, keyword }

/// One pack item as the lookup tier needs it.
class LookupItem {
  const LookupItem({
    required this.name,
    required this.category,
    required this.reason,
    required this.recyclable,
    required this.safetyNotes,
    required this.steps,
    required this.specialFacility,
  });

  final String name;
  final String category;
  final String? reason;
  final bool recyclable;
  final String? safetyNotes;
  final List<String> steps;
  final bool specialFacility;
}

/// A pack item found for a query, and how it was found.
class LookupHit {
  const LookupHit(this.item, this.match);

  static int _sequence = 0;

  final LookupItem item;
  final LookupMatch match;

  /// High for an exact name or alias; medium for a keyword, which is a
  /// substring guess the model may overrule.
  String get confidence => match == LookupMatch.keyword ? 'medium' : 'high';

  /// The answer card for this hit, titled [query] when it was only a keyword.
  ///
  /// - Contract: bin colour and label come from the category in
  ///   `PromptContract.binTable`, never from the pack. The id is fresh each
  ///   time, so saving the same item twice never collides in `history`.
  WasteClassification toClassification(String query) {
    final spec = PromptContract.binTable[item.category]!;
    final now = DateTime.now();
    return WasteClassification(
      // The counter keeps ids unique when the clock is coarser than the calls.
      id: '${now.microsecondsSinceEpoch}-${_sequence++}',
      itemName: match == LookupMatch.keyword ? query.trim() : item.name,
      category: item.category,
      binColor: spec.color,
      binLabel: spec.label,
      recyclable: item.recyclable,
      confidence: confidence,
      reason: item.reason ?? '${item.name} is in the offline waste database.',
      preparationSteps: item.steps,
      safetyNotes: item.safetyNotes,
      specialFacilityRequired: item.specialFacility,
      source: ClassificationSource.local,
      timestamp: now,
    );
  }
}

/// The data pack's items, aliases and keyword rules, held in memory.
///
/// - Contract: [find] is pure and synchronous. Load once per process after
///   `PackLoader.ensureSeeded`; a re-seed only happens at startup, so the
///   index cannot go stale while the app runs.
/// - Reads: `items`, `aliases`, `keywords` (in `keywords.id` order).
class LookupIndex {
  LookupIndex._(this._byName, this._byAlias, this._keywords);

  final Map<String, LookupItem> _byName;
  final Map<String, LookupItem> _byAlias;
  final List<(String, LookupItem)> _keywords;

  static Future<LookupIndex> load(Database db) async {
    final byId = <int, LookupItem>{};
    for (final row in await db.query('items')) {
      byId[row['id'] as int] = LookupItem(
        name: row['name'] as String,
        category: row['category'] as String,
        reason: row['reason'] as String?,
        recyclable: row['recyclable'] == 1,
        safetyNotes: row['safety_notes'] as String?,
        steps: List<String>.unmodifiable(
          jsonDecode(row['steps_json'] as String) as List,
        ),
        specialFacility: row['special_facility'] == 1,
      );
    }
    final byName = {
      for (final item in byId.values) normalise(item.name): item,
    };
    final byAlias = {
      for (final row in await db.query('aliases'))
        normalise(row['alias'] as String): byId[row['item_id'] as int]!,
    };
    final keywords = [
      for (final row in await db.query('keywords', orderBy: 'id'))
        (row['pattern'] as String, byId[row['item_id'] as int]!),
    ];
    return LookupIndex._(byName, byAlias, keywords);
  }

  /// Trimmed, lower case, inner whitespace collapsed to one space.
  ///
  /// - Change together: `norm()` in `scripts/build_pack.py`.
  static String normalise(String text) =>
      text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// The key an item is stored under: its normalised pack name when [query]
  /// is an exact name or alias, otherwise the normalised query.
  ///
  /// Example: "dry cell" (an alias) and "AA battery" both give "aa battery".
  String canonicalKey(String query) {
    final key = normalise(query);
    final item = _byName[key] ?? _byAlias[key];
    return item == null ? key : normalise(item.name);
  }

  /// Exact name, then exact alias, then the longest keyword the query
  /// contains (the earliest one on a tie).
  ///
  /// Example: "pizza box with cheese" contains "box" (cardboard) and
  /// "pizza box"; the longer, more specific "pizza box" wins.
  LookupHit? find(String query) {
    final key = normalise(query);
    if (key.isEmpty) return null;

    final byName = _byName[key];
    if (byName != null) return LookupHit(byName, LookupMatch.name);

    final byAlias = _byAlias[key];
    if (byAlias != null) return LookupHit(byAlias, LookupMatch.alias);

    LookupItem? best;
    var bestLength = 0;
    for (final (pattern, item) in _keywords) {
      if (pattern.length > bestLength && key.contains(pattern)) {
        best = item;
        bestLength = pattern.length;
      }
    }
    return best == null ? null : LookupHit(best, LookupMatch.keyword);
  }
}
