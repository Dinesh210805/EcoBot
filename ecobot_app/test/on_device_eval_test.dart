import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/eval/on_device_eval.dart';

/// Pins the arithmetic behind the on-device baseline, the number that decides fine-tuning.
void main() {
  EvalOutcome outcome(
    String gold,
    String? predicted, {
    bool parsed = true,
    int latencyMs = 100,
  }) =>
      EvalOutcome(
        golden: GoldenCase(
          item: 'item',
          category: gold,
          confidence: 'high',
          expectsQuestion: false,
        ),
        predictedCategory: predicted,
        predictedConfidence: parsed ? 'high' : null,
        askedQuestion: false,
        parsed: parsed,
        schemaValid: parsed,
        latencyMs: latencyMs,
        usedRag: true,
      );

  group('accuracy', () {
    test('counts exact category matches over all outcomes', () {
      final summary = EvalSummary([
        outcome('dry_waste', 'dry_waste'),
        outcome('wet_waste', 'wet_waste'),
        outcome('hazardous', 'dry_waste'),
        outcome('e_waste', null, parsed: false),
      ]);
      expect(summary.correct, 2);
      expect(summary.accuracy, 0.5);
    });

    test('is zero on an empty summary', () {
      expect(EvalSummary(const []).accuracy, 0);
    });
  });

  group('critical miss', () {
    test('hazardous or e-waste into a general stream is critical', () {
      expect(outcome('hazardous', 'dry_waste').isCriticalMiss, isTrue);
      expect(outcome('e_waste', 'wet_waste').isCriticalMiss, isTrue);
      expect(outcome('hazardous', 'non_recyclable').isCriticalMiss, isTrue);
    });

    test('a cautious or non-hazard mistake is not critical', () {
      expect(outcome('hazardous', 'unknown').isCriticalMiss, isFalse);
      expect(outcome('e_waste', 'hazardous').isCriticalMiss, isFalse);
      expect(outcome('dry_waste', 'wet_waste').isCriticalMiss, isFalse);
      expect(outcome('hazardous', null, parsed: false).isCriticalMiss, isFalse);
    });
  });

  test('jsonValidity counts unparsed outcomes as invalid', () {
    final summary = EvalSummary([
      outcome('dry_waste', 'dry_waste'),
      outcome('dry_waste', null, parsed: false),
    ]);
    expect(summary.jsonValidity, 0.5);
  });

  group('unknownRate', () {
    test('is the share of answers that came back unknown', () {
      final summary = EvalSummary([
        outcome('dry_waste', 'unknown'),
        outcome('dry_waste', 'dry_waste'),
        outcome('dry_waste', 'dry_waste'),
        outcome('dry_waste', null, parsed: false),
      ]);
      expect(summary.unknownRate, 0.25);
    });

    test('is zero on an empty summary', () {
      expect(EvalSummary(const []).unknownRate, 0);
    });
  });

  group('latencyPercentile', () {
    test('picks the nearest-rank value from sorted latencies', () {
      final summary = EvalSummary([
        for (final ms in [400, 100, 300, 200])
          outcome('dry_waste', 'dry_waste', latencyMs: ms),
      ]);
      expect(summary.latencyPercentile(50), 300);
      expect(summary.latencyPercentile(95), 400);
    });

    test('is null with no outcomes', () {
      expect(EvalSummary(const []).latencyPercentile(50), isNull);
    });
  });

  test('macroF1 averages per-class F1 (worked by hand: 2/3 each)', () {
    // A: tp 1, fn 1, fp 0 -> P 1, R 0.5, F1 2/3.
    // B: tp 1, fn 0, fp 1 -> P 0.5, R 1, F1 2/3.
    final summary = EvalSummary([
      outcome('dry_waste', 'dry_waste'),
      outcome('dry_waste', 'wet_waste'),
      outcome('wet_waste', 'wet_waste'),
    ]);
    expect(summary.macroF1, closeTo(2 / 3, 1e-9));
  });

  test('formatReport carries the device label, n, unknown rate and critical misses', () {
    final summary = EvalSummary([
      outcome('hazardous', 'dry_waste'),
      outcome('dry_waste', 'unknown'),
    ]);
    final report =
        OnDeviceEvaluator.formatReport(summary, 'Test Phone X', 'Gemma 4 E2B', 'hybrid (ran as bm25)');
    expect(report, contains('Test Phone X'));
    expect(report, contains('n:         2'));
    expect(report, contains('unknown rate    50.0%'));
    expect(report, contains('critical misses 1'));
    expect(report, contains('retrieval: hybrid (ran as bm25)'));
  });
}
