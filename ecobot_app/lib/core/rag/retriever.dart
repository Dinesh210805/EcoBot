import 'dart:convert';

import 'package:ecobot_app/core/rag/bm25.dart';

/// Reads the passage texts out of the bundled data pack.
///
/// - Contract: returns the `text` of each entry in the pack's `documents`, in
///   pack order. The order is what `scripts/eval/retrieval_eval.py` scores.
/// - Fails: throws a [TypeError] or [FormatException] on a malformed pack. The
///   pack is validated by `scripts/build_pack.py` before it ships.
/// - Reads: nothing; takes the JSON string already loaded for `PackLoader`.
List<String> passagesFromPack(String packJson) {
  final pack = jsonDecode(packJson) as Map<String, dynamic>;
  final documents = pack['documents'] as List<dynamic>;
  return [
    for (final document in documents)
      (document as Map<String, dynamic>)['text'] as String,
  ];
}

/// Which retrieval path a caller wants. [hybrid] uses vectors when they are
/// ready and falls back to BM25 otherwise (vectors arrive in P3.2b).
enum RetrievalMode { off, bm25, hybrid }

/// Passages for a query, from the pack, best first.
///
/// - Contract: [retrieve] never throws. It returns [] when the mode is off,
///   the retriever is not loaded, or the query is blank. Only passages with a
///   score above zero are returned, so nothing irrelevant reaches the prompt.
/// - Reads: nothing on its own; [load] is given the passages.
/// - Change together: `GemmaService` and `bootstrapOnDeviceAi` (providers.dart).
class Retriever {
  static const _topK = 3;

  List<String> _passages = const [];
  Bm25Index? _index;

  bool get isLoaded => _index != null;

  /// Indexes [passages]. Cheap: a few milliseconds for 226 passages. A second
  /// call replaces the index.
  void load(List<String> passages) {
    _passages = List.unmodifiable(passages);
    _index = Bm25Index(_passages);
  }

  List<String> retrieve(
    String query, {
    RetrievalMode mode = RetrievalMode.hybrid,
  }) {
    final index = _index;
    final text = query.trim();
    if (mode == RetrievalMode.off || index == null || text.isEmpty) {
      return const [];
    }
    final scores = index.scores(text);
    return [
      for (final i in index.ranking(text))
        if (scores[i] > 0) _passages[i],
    ].take(_topK).toList(growable: false);
  }
}
