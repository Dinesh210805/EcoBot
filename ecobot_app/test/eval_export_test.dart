import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/eval/on_device_eval.dart';

/// One outcome; [answer] null means the model gave no answer.
EvalOutcome outcome(
  String item,
  String goldCategory, {
  required String goldConfidence,
  bool expectsQuestion = false,
  Map<String, dynamic>? answer,
  required int latencyMs,
}) {
  return EvalOutcome(
    golden: GoldenCase(
      item: item,
      category: goldCategory,
      confidence: goldConfidence,
      expectsQuestion: expectsQuestion,
    ),
    predictedCategory: answer?['category'] as String?,
    predictedConfidence: answer?['confidence'] as String?,
    askedQuestion: false,
    parsed: answer != null,
    schemaValid: answer != null,
    latencyMs: latencyMs,
    usedRag: false,
    answer: answer,
  );
}

void main() {
  test('replayJsonl matches the fixture run_eval.py scores', () {
    final outcomes = [
      outcome(
        'used AA battery',
        'hazardous',
        goldConfidence: 'high',
        answer: {
          'category': 'hazardous',
          'confidence': 'high',
          'clarification_question': null,
        },
        latencyMs: 850,
      ),
      outcome(
        'banana peel',
        'wet_waste',
        goldConfidence: 'high',
        answer: {
          'category': 'dry_waste',
          'confidence': 'medium',
          'clarification_question': null,
        },
        latencyMs: 920,
      ),
      outcome(
        'mystery gadget',
        'e_waste',
        goldConfidence: 'medium',
        expectsQuestion: true,
        latencyMs: 20000,
      ),
    ];

    final fixture = File(
      '../scripts/eval/fixtures/device_export.jsonl',
    ).readAsStringSync();
    expect(replayJsonl(outcomes), fixture);
  });

  test('correctionsJsonl writes one object per correction', () {
    final rows = [
      {'item': 'tetra pak', 'category': 'dry_waste', 'created_at': '2026-12-01'},
      {'item': 'cfl bulb', 'category': 'hazardous', 'created_at': '2026-12-02'},
    ];

    final lines = const LineSplitter().convert(correctionsJsonl(rows));

    expect(lines, hasLength(2));
    expect(jsonDecode(lines.last), rows.last);
    expect(correctionsJsonl(const []), isEmpty);
  });
}
