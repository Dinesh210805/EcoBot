import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// On-device retrieval over EcoBot's bundled knowledge base.
///
/// Replaces the server-side ChromaDB from the FastAPI era. Everything here runs
/// locally: EmbeddingGemma-300M produces the vectors and `flutter_gemma_rag_sqlite`
/// stores them in a `vec0` table inside the app's own SQLite file. No network,
/// no API key, works on a train with no signal — which is the point of the
/// whole on-device rewrite.
///
/// Retrieved passages are injected into the model prompt through
/// [PromptContract.buildUserTurn]'s context slot. The fine-tuning corpus
/// contains rows in that exact shape — including rows where the retrieved notes
/// are deliberately irrelevant — so the model is trained to use good retrieval
/// and ignore bad retrieval rather than parrot whatever it is handed.
class KnowledgeBase {
  KnowledgeBase({this.topK = 3, this.threshold = 0.55});

  /// How many passages to put in front of the model. Three is a deliberate
  /// ceiling: on a phone every extra note is prefill tokens burned on CPU, and
  /// beyond three the marginal note is usually noise that dilutes the signal.
  final int topK;

  /// Cosine similarity floor. Below this the hit is worse than nothing — the
  /// model does better from its own weights than from a misleading passage.
  final double threshold;

  static const _seedVersionKey = 'ecobot.kb.seed_version';

  /// Bump when the asset JSON or the document rendering changes; the store is
  /// then rebuilt on next launch. Without a version marker, edits to the
  /// knowledge base silently never reach users who already ran the app.
  static const _seedVersion = 2;

  static const _sources = <_Source>[
    _Source('assets/data/india_specific.json', 'india_specific'),
    _Source('assets/data/disposal_guides.json', 'disposal_guides'),
    _Source('assets/data/env_facts.json', 'env_facts'),
    _Source('assets/data/product_kb.json', 'product_kb'),
  ];

  bool _ready = false;
  bool get isReady => _ready;

  /// Embeds and indexes the bundled knowledge base. Idempotent.
  ///
  /// Roughly 226 documents across the four files. Embedding them takes a few
  /// seconds on a mid-range phone, so this runs once behind the splash/onboard
  /// screen rather than on every launch.
  Future<void> seed({bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!force && prefs.getInt(_seedVersionKey) == _seedVersion) {
      _ready = true;
      return;
    }

    var indexed = 0;
    for (final source in _sources) {
      try {
        final raw = await rootBundle.loadString(source.assetPath);
        final entries = jsonDecode(raw);
        if (entries is! List) continue;
        for (var i = 0; i < entries.length; i++) {
          final entry = entries[i];
          if (entry is! Map<String, dynamic>) continue;
          final document = _toDocument(entry, source.name, i);
          if (document == null) continue;
          await FlutterGemma.rag.addDocument(
            id: document.id,
            content: document.content,
            metadata: jsonEncode(document.metadata),
          );
          indexed++;
        }
      } catch (error, stack) {
        // One malformed asset must not stop the app from starting. A partially
        // seeded index still beats no index — retrieval degrades, it does not
        // break, because the model answers from its weights when nothing hits.
        debugPrint(
          '[KnowledgeBase] failed to seed ${source.assetPath}: $error',
        );
        debugPrintStack(stackTrace: stack);
      }
    }

    await prefs.setInt(_seedVersionKey, _seedVersion);
    _ready = true;
    debugPrint('[KnowledgeBase] indexed $indexed documents (v$_seedVersion)');
  }

  /// Returns passages to inject as `Reference notes:` in the prompt.
  ///
  /// Returns an empty list rather than throwing on any failure. Retrieval is an
  /// enhancement; classification must still work when it is unavailable.
  Future<List<String>> retrieve(String query) async {
    if (!_ready || query.trim().isEmpty) return const [];
    try {
      final results = await FlutterGemma.rag.searchSimilar(
        query: query.trim(),
        topK: topK,
        threshold: threshold,
      );
      return results
          .map((result) => result.content.trim())
          .where((content) => content.isNotEmpty)
          .toList(growable: false);
    } catch (error) {
      debugPrint('[KnowledgeBase] retrieval failed: $error');
      return const [];
    }
  }

  /// Renders one knowledge-base entry into a passage worth embedding.
  ///
  /// The two file families have different shapes: the disposal guides are
  /// structured records keyed by `item`, while env_facts and product_kb are
  /// already free text under `text`. Both are flattened into a single sentence
  /// block, because embedding a JSON blob embeds its punctuation as much as its
  /// meaning and retrieval quality drops noticeably.
  _Document? _toDocument(Map<String, dynamic> entry, String source, int index) {
    final text = entry['text']?.toString().trim();
    if (text != null && text.isNotEmpty) {
      final metadata = <String, dynamic>{'source': source};
      final extra = entry['metadata'];
      if (extra is Map<String, dynamic>) {
        metadata.addAll(extra.map((k, v) => MapEntry(k, v?.toString())));
      }
      return _Document('$source-${entry['id'] ?? index}', text, metadata);
    }

    final item = entry['item']?.toString().trim();
    final category = entry['category']?.toString().trim();
    if (item == null || item.isEmpty || category == null || category.isEmpty) {
      return null;
    }

    final aliases =
        (entry['aliases'] as List?)
            ?.map((a) => a.toString())
            .where((a) => a.isNotEmpty)
            .toList() ??
        const <String>[];
    final steps =
        (entry['preparation_steps'] as List?)
            ?.map((s) => s.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[];

    final buffer = StringBuffer('$item: ');
    // Aliases are embedded alongside the canonical name so a user typing
    // "raddi" or "PMMA" retrieves the same record as "newspaper" or "acrylic".
    if (aliases.isNotEmpty) buffer.write('(also ${aliases.join(', ')}) ');
    buffer.write('goes to the ${entry['bin_color']} bin as $category. ');
    final reason = entry['reason']?.toString().trim();
    if (reason != null && reason.isNotEmpty) buffer.write('$reason ');
    if (steps.isNotEmpty) buffer.write('Steps: ${steps.join('; ')}. ');
    final safety = entry['safety_notes']?.toString().trim();
    if (safety != null && safety.isNotEmpty && safety != 'null') {
      buffer.write('Safety: $safety');
    }

    return _Document(
      '$source-${_slug(item)}',
      buffer.toString().trim(),
      <String, dynamic>{
        'source': source,
        'item': item,
        'category': category,
        'recyclable': entry['recyclable'] == true,
      },
    );
  }

  static String _slug(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
}

class _Source {
  const _Source(this.assetPath, this.name);
  final String assetPath;
  final String name;
}

class _Document {
  const _Document(this.id, this.content, this.metadata);
  final String id;
  final String content;
  final Map<String, dynamic> metadata;
}
