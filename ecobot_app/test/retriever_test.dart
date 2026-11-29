import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/rag/bm25.dart';
import 'package:ecobot_app/core/rag/retriever.dart';

/// Pins the Dart BM25 port to the Python baseline. The fixture is written by
/// `scripts/eval/retrieval_eval.py --parity-fixture`, and its freshness is
/// checked by `scripts/eval/test_retrieval_parity.py`.
void main() {
  group('BM25 parity with scripts/eval/retrieval_eval.py', () {
    final fixture =
        jsonDecode(
              File('test/fixtures/retrieval_parity.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final passages = passagesFromPack(
      File('assets/pack/pack.json').readAsStringSync(),
    );
    final index = Bm25Index(passages);

    test('shipped passages are the ones the fixture was scored on', () {
      expect(passages.length, fixture['documents']);
    });

    final queries = fixture['queries'] as List<dynamic>;
    for (final entry in queries) {
      final query = (entry as Map<String, dynamic>)['query'] as String;
      final top3 = (entry['top3'] as List<dynamic>).cast<int>();
      final scores = (entry['scores'] as List<dynamic>).cast<num>();

      test('ranks "$query" like Python', () {
        expect(index.ranking(query).take(3).toList(), top3);
        final actual = index.scores(query);
        for (var i = 0; i < top3.length; i++) {
          expect(actual[top3[i]], closeTo(scores[i].toDouble(), 1e-9));
        }
      });
    }
  });

  group('retrieve (BM25 only)', () {
    final retriever = Retriever()
      ..load(const [
        'alpha beta gamma',
        'beta beta delta',
        'epsilon zeta',
        'gamma gamma gamma',
      ]);

    test('off returns nothing', () {
      expect(retriever.retrieve('beta', mode: RetrievalMode.off), isEmpty);
    });

    test('an unloaded retriever returns nothing', () {
      expect(Retriever().retrieve('beta'), isEmpty);
    });

    test('a blank query returns nothing', () {
      expect(retriever.retrieve('   '), isEmpty);
    });

    test('a query with no hits returns nothing, not zero-score passages', () {
      expect(retriever.retrieve('omega'), isEmpty);
    });

    test('bm25 and hybrid return the best passages first, at most three', () {
      final bm25 = retriever.retrieve('beta', mode: RetrievalMode.bm25);
      expect(bm25, ['beta beta delta', 'alpha beta gamma']);
      expect(retriever.retrieve('beta'), bm25);
    });
  });

  group('tokenise', () {
    test('lower-cases and keeps only runs of a-z and 0-9', () {
      expect(tokenise('Lead-acid  batteries, 12V!'), [
        'lead',
        'acid',
        'batteries',
        '12v',
      ]);
    });
  });
}
