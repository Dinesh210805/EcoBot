import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/rag/bm25.dart';
import 'package:ecobot_app/core/rag/retriever.dart';

/// An embedder that returns a fixed vector per exact text. Unknown texts get
/// [0, 0, 1]. Stands in for EmbeddingGemma, which cannot run on the phone yet.
EmbedTexts fakeEmbedder(Map<String, List<double>> vectors) {
  return (texts, {required asQuery}) async => [
    for (final text in texts) vectors[text] ?? const [0.0, 0.0, 1.0],
  ];
}

const _corpus = ['alpha beta gamma', 'delta epsilon', 'zeta eta theta'];

const _vectors = <String, List<double>>{
  'alpha beta gamma': [1.0, 0.0, 0.0],
  'delta epsilon': [0.0, 1.0, 0.0],
  'zeta eta theta': [0.0, 0.0, 1.0],
  'omega': [0.0, 1.0, 0.0],
};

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
      jsonDecode(File('assets/pack/pack.json').readAsStringSync())
          as Map<String, dynamic>,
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

  group('retrieve without vectors', () {
    final retriever = Retriever()
      ..load(const [
        'alpha beta gamma',
        'beta beta delta',
        'epsilon zeta',
        'gamma gamma gamma',
      ]);

    test('off returns nothing', () async {
      expect(
        await retriever.retrieve('beta', mode: RetrievalMode.off),
        isEmpty,
      );
    });

    test('an unloaded retriever returns nothing', () async {
      expect(await Retriever().retrieve('beta'), isEmpty);
    });

    test('a blank query returns nothing', () async {
      expect(await retriever.retrieve('   '), isEmpty);
    });

    test(
      'a query with no hits returns nothing, not zero-score passages',
      () async {
        expect(await retriever.retrieve('omega'), isEmpty);
      },
    );

    test('bm25 returns the best passages first, at most three', () async {
      expect(await retriever.retrieve('beta', mode: RetrievalMode.bm25), [
        'beta beta delta',
        'alpha beta gamma',
      ]);
    });

    test('hybrid without vectors is BM25', () async {
      expect(retriever.effectiveMode(RetrievalMode.hybrid), RetrievalMode.bm25);
      expect(
        await retriever.retrieve('beta'),
        await retriever.retrieve('beta', mode: RetrievalMode.bm25),
      );
    });
  });

  group('hybrid with vectors', () {
    late Retriever retriever;

    setUp(() async {
      retriever = Retriever()..load(_corpus);
      await retriever.addVectors(fakeEmbedder(_vectors));
    });

    test('vectors are ready and hybrid runs as hybrid', () {
      expect(retriever.hasVectors, isTrue);
      expect(
        retriever.effectiveMode(RetrievalMode.hybrid),
        RetrievalMode.hybrid,
      );
    });

    test('finds a passage with no keyword hit, which BM25 cannot', () async {
      expect(
        await retriever.retrieve('omega', mode: RetrievalMode.bm25),
        isEmpty,
      );
      final hybrid = await retriever.retrieve('omega');
      expect(hybrid.first, 'delta epsilon');
    });

    test('keeps the keyword hit at the top when vectors disagree', () async {
      final hybrid = await retriever.retrieve('beta');
      expect(hybrid.first, 'alpha beta gamma');
      expect(hybrid, hasLength(3));
    });

    test('off still returns nothing', () async {
      expect(
        await retriever.retrieve('omega', mode: RetrievalMode.off),
        isEmpty,
      );
    });

    test('a failing query embedding falls back to BM25', () async {
      Future<List<List<double>>> embed(
        List<String> texts, {
        required bool asQuery,
      }) async {
        if (asQuery) throw const FormatException('no query model');
        return [
          for (final _ in texts) const [1.0, 0.0, 0.0],
        ];
      }

      final fallback = Retriever()..load(_corpus);
      await fallback.addVectors(embed);
      expect(await fallback.retrieve('beta'), ['alpha beta gamma']);
    });

    test('a failing passage embedding keeps BM25 only', () async {
      final failing = Retriever()..load(_corpus);
      await failing.addVectors(
        (texts, {required asQuery}) async =>
            throw const FormatException('embedder missing'),
      );
      expect(failing.hasVectors, isFalse);
      expect(failing.effectiveMode(RetrievalMode.hybrid), RetrievalMode.bm25);
      expect(await failing.retrieve('omega'), isEmpty);
    });

    test('a short embedding result is not published', () async {
      final short = Retriever()..load(_corpus);
      await short.addVectors(
        (texts, {required asQuery}) async => const <List<double>>[],
      );
      expect(short.hasVectors, isFalse);
    });

    test('passages are embedded in batches of 16', () async {
      final batches = <int>[];
      final many = Retriever()
        ..load([for (var i = 0; i < 20; i++) 'passage number $i']);
      await many.addVectors((texts, {required asQuery}) async {
        if (!asQuery) batches.add(texts.length);
        return [
          for (final _ in texts) const [1.0, 0.0],
        ];
      });
      expect(batches, [16, 4]);
      expect(many.hasVectors, isTrue);
    });
  });

  group('rrfFuse', () {
    test(
      'a document ranked high in both lists beats one ranked high in one',
      () {
        expect(
          rrfFuse([
            [0, 1, 2],
            [2, 0, 3],
          ]),
          [0, 2, 1],
        );
      },
    );

    test('a tie goes to the lower index', () {
      expect(
        rrfFuse([
          [0, 1],
          [1, 0],
        ], top: 2),
        [0, 1],
      );
    });

    test('an empty list contributes nothing', () {
      expect(
        rrfFuse([
          [],
          [4, 2],
        ], top: 3),
        [4, 2],
      );
    });
  });

  group('cosineRanking', () {
    test('orders by cosine, ignoring the query length', () {
      expect(
        cosineRanking(
          const [2.0, 0.0],
          const [
            [1.0, 0.0],
            [0.0, 1.0],
            [0.6, 0.8],
          ],
          3,
        ),
        [0, 2, 1],
      );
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
