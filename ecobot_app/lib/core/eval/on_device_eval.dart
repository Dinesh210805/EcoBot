import 'dart:convert';
import 'dart:io' show ProcessInfo;

import 'package:flutter/services.dart' show rootBundle;

import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/ai/safety_guard.dart';
import 'package:ecobot_app/core/rag/retriever.dart';

/// One golden-set row: a held-out item and its expected answer.
class GoldenCase {
  const GoldenCase({
    required this.item,
    required this.category,
    required this.confidence,
    required this.expectsQuestion,
  });

  final String item;
  final String category;
  final String confidence;
  final bool expectsQuestion;

  factory GoldenCase.fromJson(Map<String, dynamic> json) => GoldenCase(
    item: json['item'].toString(),
    category: json['category'].toString(),
    confidence: json['confidence'].toString(),
    expectsQuestion: json['expects_question'] == true,
  );
}

/// What the model actually did on one golden case.
class EvalOutcome {
  const EvalOutcome({
    required this.golden,
    required this.predictedCategory,
    required this.predictedConfidence,
    required this.askedQuestion,
    required this.parsed,
    required this.schemaValid,
    required this.latencyMs,
    required this.usedRag,
    this.safetyOverride,
    this.answer,
  });

  final GoldenCase golden;
  final String? predictedCategory;
  final String? predictedConfidence;
  final bool askedQuestion;
  final bool parsed;
  final bool schemaValid;
  final int latencyMs;
  final bool usedRag;
  final String? safetyOverride;

  /// The model's answer as `GemmaService.classify` returned it (repaired,
  /// before the guard); null when it gave none. Exported for replay scoring,
  /// which applies the guard itself.
  final Map<String, dynamic>? answer;

  bool get correct => predictedCategory == golden.category;

  /// Hazardous or e-waste routed to a stream where it will be compacted,
  /// manually sorted, or composted. The failure mode that starts fires at a
  /// materials recovery facility.
  bool get isCriticalMiss =>
      const {'hazardous', 'e_waste'}.contains(golden.category) &&
      const {
        'dry_waste',
        'wet_waste',
        'non_recyclable',
      }.contains(predictedCategory);
}

/// Aggregated on-device metrics.
///
/// Metric definitions mirror `scripts/eval/metrics.py` exactly so the on-device
/// number and the offline number describe the same quantity. Where they differ
/// it is because of the model or the quantisation, never the arithmetic.
class EvalSummary {
  EvalSummary(this.outcomes);

  final List<EvalOutcome> outcomes;

  int get n => outcomes.length;
  int get correct => outcomes.where((o) => o.correct).length;

  double get accuracy => n == 0 ? 0 : correct / n;
  double get jsonValidity =>
      n == 0 ? 0 : outcomes.where((o) => o.parsed).length / n;
  double get schemaValidity =>
      n == 0 ? 0 : outcomes.where((o) => o.schemaValid).length / n;

  /// Share of outcomes the model answered as `unknown`. An unparsed answer is
  /// not counted here; [jsonValidity] covers it.
  double get unknownRate => n == 0
      ? 0
      : outcomes.where((o) => o.predictedCategory == 'unknown').length / n;

  List<EvalOutcome> get criticalMisses =>
      outcomes.where((o) => o.isCriticalMiss).toList();

  int get guardrailOverrides =>
      outcomes.where((o) => o.safetyOverride != null).length;

  /// Unweighted mean F1 across categories present in the golden set.
  ///
  /// The headline number rather than accuracy: the golden set is deliberately
  /// stratified, but real waste is not, and a model biased toward the majority
  /// category would score well on accuracy alone.
  double get macroF1 {
    final categories = outcomes.map((o) => o.golden.category).toSet();
    if (categories.isEmpty) return 0;
    var total = 0.0;
    for (final category in categories) {
      final tp = outcomes
          .where((o) => o.golden.category == category && o.correct)
          .length;
      final fp = outcomes
          .where(
            (o) =>
                o.predictedCategory == category &&
                o.golden.category != category,
          )
          .length;
      final fn = outcomes
          .where((o) => o.golden.category == category && !o.correct)
          .length;
      final precision = (tp + fp) == 0 ? 0.0 : tp / (tp + fp);
      final recall = (tp + fn) == 0 ? 0.0 : tp / (tp + fn);
      total += (precision + recall) == 0
          ? 0.0
          : 2 * precision * recall / (precision + recall);
    }
    return total / categories.length;
  }

  /// Observed accuracy at each confidence level the model actually emitted.
  ///
  /// The app treats a low-confidence answer as a prompt to ask rather than as
  /// advice. That is only justified if accuracy really does fall as stated
  /// confidence falls — see [isCalibrationMonotonic].
  Map<String, ({int n, double accuracy})> get reliability {
    final buckets = <String, List<EvalOutcome>>{};
    for (final outcome in outcomes) {
      final level = outcome.predictedConfidence;
      if (level == null) continue;
      buckets.putIfAbsent(level, () => []).add(outcome);
    }
    return buckets.map(
      (level, rows) => MapEntry(level, (
        n: rows.length,
        accuracy: rows.where((o) => o.correct).length / rows.length,
      )),
    );
  }

  bool? get isCalibrationMonotonic {
    const order = ['high', 'medium', 'low'];
    final observed = <double>[
      for (final level in order)
        if (reliability[level] != null) reliability[level]!.accuracy,
    ];
    if (observed.length < 2) return null;
    for (var i = 0; i < observed.length - 1; i++) {
      if (observed[i] < observed[i + 1]) return false;
    }
    return true;
  }

  /// Of the cases whose gold answer asks a question, how many did the model ask?
  double? get clarifyRecall {
    final expected = outcomes.where((o) => o.golden.expectsQuestion).toList();
    if (expected.isEmpty) return null;
    return expected.where((o) => o.askedQuestion).length / expected.length;
  }

  /// Claimed `high` where the gold answer was not high. The dangerous direction:
  /// a model that is wrong but uncertain still lets the app ask.
  double? get falseConfidenceRate {
    final uncertain = outcomes
        .where((o) => o.golden.confidence != 'high')
        .toList();
    if (uncertain.isEmpty) return null;
    return uncertain.where((o) => o.predictedConfidence == 'high').length /
        uncertain.length;
  }

  int? latencyPercentile(int percentile) {
    if (outcomes.isEmpty) return null;
    final sorted = outcomes.map((o) => o.latencyMs).toList()..sort();
    final index = ((percentile / 100) * sorted.length).floor().clamp(
      0,
      sorted.length - 1,
    );
    return sorted[index];
  }

  double get ragCoverage =>
      n == 0 ? 0 : outcomes.where((o) => o.usedRag).length / n;

  Map<String, dynamic> toJson() => {
    'n': n,
    'accuracy': accuracy,
    'macro_f1': macroF1,
    'unknown_rate': unknownRate,
    'json_validity': jsonValidity,
    'schema_validity': schemaValidity,
    'critical_misses': criticalMisses.length,
    'guardrail_overrides': guardrailOverrides,
    'clarify_recall': clarifyRecall,
    'false_confidence_rate': falseConfidenceRate,
    'calibration_monotonic': isCalibrationMonotonic,
    'rag_coverage': ragCoverage,
    'latency_ms': {
      'p50': latencyPercentile(50),
      'p95': latencyPercentile(95),
      'p99': latencyPercentile(99),
    },
    'reliability': reliability.map(
      (level, value) =>
          MapEntry(level, {'n': value.n, 'accuracy': value.accuracy}),
    ),
  };
}

/// Runs the golden set through the real on-device path and measures it.
///
/// Deliberately calls [GemmaService.classify] plus [SafetyGuard] — the same
/// code the Classify tab uses. An evaluator with its own prompt-building or its
/// own parsing would measure a system that is not the one shipped, which is the
/// most common way an impressive-looking eval ends up meaningless.
///
/// Latency here is real device latency: CPU/GPU delegation, thermal state,
/// memory pressure and all. That is the number no offline harness can produce.
class OnDeviceEvaluator {
  OnDeviceEvaluator({
    required this.gemma,
    required this.retriever,
    this.mode = RetrievalMode.hybrid,
  });

  final GemmaService gemma;
  final Retriever retriever;

  /// Retrieval mode for every case. Switching it is an on-device ablation: it
  /// shows what retrieval is actually contributing to accuracy, rather than
  /// assuming it helps.
  final RetrievalMode mode;

  static const _goldenAsset = 'assets/eval/golden.jsonl';

  static Future<List<GoldenCase>> loadGolden() async {
    final raw = await rootBundle.loadString(_goldenAsset);
    return raw
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .map((line) => GoldenCase.fromJson(jsonDecode(line)))
        .toList(growable: false);
  }

  /// Streams outcomes so the UI can show progress on a run that takes minutes.
  Stream<EvalOutcome> run(List<GoldenCase> cases) async* {
    for (final golden in cases) {
      final stopwatch = Stopwatch()..start();
      final notes = await retriever.retrieve(golden.item, mode: mode);
      final answer = await gemma.classify(golden.item, context: notes);
      stopwatch.stop();

      if (answer == null) {
        yield EvalOutcome(
          golden: golden,
          predictedCategory: null,
          predictedConfidence: null,
          askedQuestion: false,
          parsed: false,
          schemaValid: false,
          latencyMs: stopwatch.elapsedMilliseconds,
          usedRag: notes.isNotEmpty,
        );
        continue;
      }

      final guarded = SafetyGuard.guard(golden.item, answer);
      final question = guarded.answer['clarification_question']?.toString();

      yield EvalOutcome(
        golden: golden,
        predictedCategory: guarded.answer['category']?.toString(),
        predictedConfidence: guarded.answer['confidence']?.toString(),
        askedQuestion: question != null && question.isNotEmpty,
        parsed: true,
        schemaValid: PromptContract.validate(guarded.answer).isEmpty,
        latencyMs: stopwatch.elapsedMilliseconds,
        usedRag: notes.isNotEmpty,
        safetyOverride: guarded.override,
        answer: answer,
      );
    }
  }

  /// A plain-text report, shareable straight out of the app.
  static String formatReport(
    EvalSummary summary,
    String deviceLabel,
    String modelLabel,
    String retrievalLabel,
  ) {
    final buffer = StringBuffer()
      ..writeln('EcoBot on-device evaluation')
      ..writeln('model:     $modelLabel')
      ..writeln('device:    $deviceLabel')
      ..writeln('retrieval: $retrievalLabel')
      ..writeln('n:         ${summary.n} held-out items')
      ..writeln('')
      ..writeln('accuracy        ${_pct(summary.accuracy)}')
      ..writeln('macro-F1        ${summary.macroF1.toStringAsFixed(3)}')
      ..writeln('unknown rate    ${_pct(summary.unknownRate)}')
      ..writeln('JSON valid      ${_pct(summary.jsonValidity)}')
      ..writeln('schema valid    ${_pct(summary.schemaValidity)}')
      ..writeln('')
      ..writeln('critical misses ${summary.criticalMisses.length}')
      ..writeln('guardrail fires ${summary.guardrailOverrides}');

    final clarify = summary.clarifyRecall;
    if (clarify != null) buffer.writeln('clarify recall  ${_pct(clarify)}');
    final falseConfidence = summary.falseConfidenceRate;
    if (falseConfidence != null) {
      buffer.writeln('false confidence ${_pct(falseConfidence)}');
    }

    buffer
      ..writeln('')
      ..writeln(
        'latency p50/p95/p99  ${summary.latencyPercentile(50)}ms / '
        '${summary.latencyPercentile(95)}ms / '
        '${summary.latencyPercentile(99)}ms',
      );

    buffer.writeln('');
    buffer.writeln('calibration (observed accuracy by stated confidence)');
    for (final level in ['high', 'medium', 'low']) {
      final entry = summary.reliability[level];
      if (entry == null) continue;
      buffer.writeln('  $level  ${_pct(entry.accuracy)}  (n=${entry.n})');
    }
    final monotonic = summary.isCalibrationMonotonic;
    if (monotonic != null) {
      buffer.writeln(
        monotonic
            ? '  monotonic: yes'
            : '  monotonic: NO - confidence is not informative',
      );
    }
    return buffer.toString();
  }

  static String _pct(double value) => '${(value * 100).toStringAsFixed(1)}%';
}

/// [outcomes] as the predictions file `scripts/eval/run_eval.py --backend
/// replay` scores: one `{item, gold, raw, latency_ms}` object per line.
///
/// - Contract: `gold` and `raw` are JSON text, as in a laptop run; `raw` is
///   the unguarded answer (or "" for none) because scoring runs the guard.
///   Key order is fixed and the text ends with one newline.
/// - Change together: `scripts/eval/fixtures/device_export.jsonl` and
///   `run_eval.run` (the line shape).
String replayJsonl(List<EvalOutcome> outcomes) {
  final lines = [
    for (final outcome in outcomes)
      jsonEncode({
        'item': outcome.golden.item,
        'gold': jsonEncode({
          'category': outcome.golden.category,
          'confidence': outcome.golden.confidence,
          'clarification_question': outcome.golden.expectsQuestion ? '?' : null,
        }),
        'raw': outcome.answer == null ? '' : jsonEncode(outcome.answer),
        'latency_ms': outcome.latencyMs,
      }),
  ];
  return '${lines.join('\n')}\n';
}

/// Reports peak process memory where the platform exposes it.
///
/// Best-effort: on Android this is available via ProcessInfo, but it is not a
/// stable API across platforms, so the UI treats null as "not measured" rather
/// than showing a zero that looks like a real reading.
int? currentRssBytes() {
  try {
    return ProcessInfo.currentRss;
  } on UnsupportedError {
    return null;
  }
}
