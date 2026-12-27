import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:ecobot_app/core/rag/bm25.dart';

/// The passage texts of a decoded data pack.
///
/// - Contract: returns the `text` of each entry in the pack's `documents`, in
///   pack order. The order is what `scripts/eval/retrieval_eval.py` scores.
/// - Fails: throws a [TypeError] on a malformed pack. `ContentStore` hands out
///   only checked packs.
List<String> passagesFromPack(Map<String, dynamic> pack) {
  final documents = pack['documents'] as List<dynamic>;
  return [
    for (final document in documents)
      (document as Map<String, dynamic>)['text'] as String,
  ];
}

/// What to search for: [query], with [earlierItem] in front when [query] only
/// makes sense after it.
///
/// Example: "and the lid?" after "pizza box" searches "pizza box and the lid?";
/// alone it finds notes about metal lids.
String searchText(String query, String? earlierItem) =>
    earlierItem != null && _followUp.hasMatch(query)
    ? '$earlierItem $query'
    : query;

final _followUp = RegExp(
  r'^\s*(and|what about|how about)\b|\b(it|its|that|this|those|these)\b',
  caseSensitive: false,
);

/// Which retrieval path a caller wants. [hybrid] fuses BM25 with vectors when
/// vectors are ready, and is BM25 alone otherwise.
enum RetrievalMode { off, bm25, hybrid }

/// Embeds [texts], one vector per text in order. [asQuery] selects the query
/// or passage task of the embedding model. Wired to `GemmaService.embedTexts`.
typedef EmbedTexts =
    Future<List<List<double>>> Function(
      List<String> texts, {
      required bool asQuery,
    });

/// Reciprocal rank fusion: each document scores `1 / (k + rank)` in every
/// ranking it appears in, with ranks counted from 1. Returns the best [top]
/// document indices. Ties go to the lower index.
///
/// Example: `rrfFuse([[0, 1], [1, 0]], top: 2)` → `[0, 1]`, since both score `1/61 + 1/62`.
List<int> rrfFuse(List<List<int>> rankings, {int k = 60, int top = 3}) {
  final scores = <int, double>{};
  for (final ranking in rankings) {
    for (var position = 0; position < ranking.length; position++) {
      final document = ranking[position];
      scores[document] = (scores[document] ?? 0) + 1 / (k + position + 1);
    }
  }
  final order = scores.keys.toList()..sort(_byScoreThenIndex(scores));
  return order.take(top).toList(growable: false);
}

/// Indices of [vectors] by cosine similarity to [query], best first, at most
/// [limit]. [vectors] must already be unit length; [query] is normalised here.
/// Ties go to the lower index.
List<int> cosineRanking(
  List<double> query,
  List<List<double>> vectors,
  int limit,
) {
  final unitQuery = _unit(query);
  final scores = <int, double>{};
  for (var i = 0; i < vectors.length; i++) {
    var dot = 0.0;
    for (var d = 0; d < unitQuery.length; d++) {
      dot += unitQuery[d] * vectors[i][d];
    }
    scores[i] = dot;
  }
  final order = scores.keys.toList()..sort(_byScoreThenIndex(scores));
  return order.take(limit).toList(growable: false);
}

Comparator<int> _byScoreThenIndex(Map<int, double> scores) {
  return (a, b) {
    final byScore = (scores[b] ?? 0).compareTo(scores[a] ?? 0);
    return byScore != 0 ? byScore : a.compareTo(b);
  };
}

List<double> _unit(List<double> vector) {
  var squared = 0.0;
  for (final value in vector) {
    squared += value * value;
  }
  final length = math.sqrt(squared);
  if (length == 0) return vector;
  return [for (final value in vector) value / length];
}

/// Passages for a query, from the pack, best first.
///
/// - Contract: [retrieve] returns [] when the mode is off, the retriever is not
///   loaded, or the query is blank. An embedder that throws an [Exception]
///   falls back to BM25. BM25 candidates must score above zero, so a passage
///   with no lexical hit reaches the prompt only through the vectors (hybrid
///   mode, when vectors are ready).
/// - Reads: nothing on its own; [load] and [addVectors] are given the inputs.
/// - Change together: `GemmaService.embedTexts` and `bootstrapOnDeviceAi`
///   (providers.dart).
class Retriever {
  static const defaultTop = 3;
  static const _candidates = 10;
  static const _embedBatch = 16;

  List<String> _passages = const [];
  Bm25Index? _index;
  List<List<double>> _vectors = const [];
  EmbedTexts? _embed;

  bool get isLoaded => _index != null;

  /// True once [addVectors] has embedded every passage.
  bool get hasVectors => _vectors.isNotEmpty;

  /// What a request for [requested] actually runs: hybrid without vectors is BM25.
  RetrievalMode effectiveMode(RetrievalMode requested) {
    if (requested == RetrievalMode.hybrid && !hasVectors) {
      return RetrievalMode.bm25;
    }
    return requested;
  }

  /// Indexes [passages] for BM25. Cheap: a few milliseconds for 226 passages.
  /// A second call replaces the index and drops any vectors.
  void load(List<String> passages) {
    _passages = List.unmodifiable(passages);
    _index = Bm25Index(_passages);
    _vectors = const [];
    _embed = null;
  }

  /// Embeds every passage with [embed], in batches. Vectors are published only
  /// when every batch succeeds. On any error BM25 stays in use and the error is
  /// logged, so this never throws.
  ///
  /// Why it can run unawaited: the embedder runs in the plugin's worker isolate,
  /// so calling this from the bootstrap does not block the UI.
  Future<void> addVectors(EmbedTexts embed) async {
    try {
      final vectors = <List<double>>[];
      for (var start = 0; start < _passages.length; start += _embedBatch) {
        final end = math.min(start + _embedBatch, _passages.length);
        final batch = await embed(
          _passages.sublist(start, end),
          asQuery: false,
        );
        if (batch.length != end - start) {
          throw FormatException(
            'embedder returned ${batch.length} vectors for ${end - start} passages',
          );
        }
        vectors.addAll(batch.map(_unit));
      }
      _vectors = vectors;
      _embed = embed;
    } on Exception catch (error) {
      debugPrint('[Retriever] vectors not built, BM25 only: $error');
    }
  }

  /// Passages for [query] under [mode], best first, at most [top].
  Future<List<String>> retrieve(
    String query, {
    RetrievalMode mode = RetrievalMode.hybrid,
    int top = defaultTop,
  }) async {
    final index = _index;
    final text = query.trim();
    if (mode == RetrievalMode.off ||
        index == null ||
        text.isEmpty ||
        top == 0) {
      return const [];
    }
    final lexical = _lexicalRanking(index, text);
    if (effectiveMode(mode) == RetrievalMode.hybrid) {
      final dense = await _denseRanking(text);
      if (dense != null) {
        return _passagesAt(rrfFuse([lexical, dense], top: top));
      }
    }
    return _passagesAt(lexical.take(top).toList(growable: false));
  }

  /// BM25 candidates: the best [_candidates] passages with a score above zero.
  List<int> _lexicalRanking(Bm25Index index, String text) {
    final scores = index.scores(text);
    return index
        .ranking(text)
        .where((i) => scores[i] > 0)
        .take(_candidates)
        .toList(growable: false);
  }

  /// Vector candidates for [text], or null when the query cannot be embedded.
  Future<List<int>?> _denseRanking(String text) async {
    final embed = _embed;
    if (embed == null || !hasVectors) return null;
    try {
      final queryVectors = await embed([text], asQuery: true);
      if (queryVectors.isEmpty) return null;
      return cosineRanking(queryVectors.first, _vectors, _candidates);
    } on Exception catch (error) {
      debugPrint('[Retriever] query embedding failed, using BM25: $error');
      return null;
    }
  }

  List<String> _passagesAt(List<int> indices) => [
    for (final i in indices) _passages[i],
  ];
}
