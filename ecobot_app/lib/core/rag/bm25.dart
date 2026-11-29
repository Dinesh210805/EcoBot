import 'dart:math' as math;

/// Okapi BM25 over passage texts, ported from `scripts/eval/retrieval_eval.py`.
///
/// - Contract: [Bm25Index.scores] and [Bm25Index.ranking] reproduce the Python
///   baseline's arithmetic and tie-break (score descending, then lower index),
///   so the phone and the laptop rank identically. Pinned by `retriever_test.dart`.
/// - Fails: nothing; an empty document list scores nothing and ranks nothing.
/// - Change together: `scripts/eval/retrieval_eval.py` (tokeniser, k1, b, idf).
const double bm25K1 = 1.5;
const double bm25B = 0.75;

final RegExp _termPattern = RegExp(r'[a-z0-9]+');

/// Lower-cases [text] and keeps runs of `[a-z0-9]`, as the Python tokeniser does.
List<String> tokenise(String text) => _termPattern
    .allMatches(text.toLowerCase())
    .map((match) => match.group(0)!)
    .toList(growable: false);

/// A BM25 index over a fixed list of documents. Build once, then query many times.
class Bm25Index {
  Bm25Index._(
    this._termCounts,
    this._lengths,
    this._averageLength,
    this._documentFrequency,
  );

  factory Bm25Index(List<String> documents) {
    final tokenised = documents.map(tokenise).toList(growable: false);
    final documentFrequency = <String, int>{};
    for (final terms in tokenised) {
      for (final term in terms.toSet()) {
        documentFrequency[term] = (documentFrequency[term] ?? 0) + 1;
      }
    }
    final lengths = tokenised
        .map((terms) => terms.length)
        .toList(growable: false);
    final totalLength = lengths.fold<int>(0, (sum, length) => sum + length);
    return Bm25Index._(
      tokenised.map(_countTerms).toList(growable: false),
      lengths,
      documents.isEmpty ? 0.0 : totalLength / documents.length,
      documentFrequency,
    );
  }

  final List<Map<String, int>> _termCounts;
  final List<int> _lengths;
  final double _averageLength;
  final Map<String, int> _documentFrequency;

  int get documentCount => _lengths.length;

  static Map<String, int> _countTerms(List<String> terms) {
    final counts = <String, int>{};
    for (final term in terms) {
      counts[term] = (counts[term] ?? 0) + 1;
    }
    return counts;
  }

  /// One BM25 score per document, in document order. Repeated query terms
  /// count each time, as in Python.
  List<double> scores(String query) {
    final result = List<double>.filled(documentCount, 0.0);
    for (final term in tokenise(query)) {
      final df = _documentFrequency[term] ?? 0;
      if (df == 0) continue;
      final idf = math.log(1 + (documentCount - df + 0.5) / (df + 0.5));
      for (var i = 0; i < documentCount; i++) {
        final tf = _termCounts[i][term] ?? 0;
        if (tf == 0) continue;
        final norm = 1 - bm25B + bm25B * _lengths[i] / _averageLength;
        result[i] += idf * tf * (bm25K1 + 1) / (tf + bm25K1 * norm);
      }
    }
    return result;
  }

  /// Every document index, best first. Dart's `List.sort` is not stable, so the
  /// tie-break on the lower index is written out to match Python.
  List<int> ranking(String query) {
    final byScore = scores(query);
    final order = List<int>.generate(documentCount, (i) => i);
    order.sort((a, b) {
      final scoreOrder = byScore[b].compareTo(byScore[a]);
      return scoreOrder != 0 ? scoreOrder : a.compareTo(b);
    });
    return order;
  }
}
