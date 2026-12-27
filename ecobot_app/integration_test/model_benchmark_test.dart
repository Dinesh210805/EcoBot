// Runs the real on-device model over the golden set on a desktop build and
// reports load time, latency and accuracy.
//
// Run from ecobot_app/ (Windows):
//   flutter test integration_test/model_benchmark_test.dart -d windows \
//     --dart-define=ECOBOT_MODEL=D:/ecobot-models/gemma-4-E2B-it.litertlm \
//     --dart-define=ECOBOT_OUT=D:/ecobot-models/e2b-cpu.jsonl \
//     --dart-define=ECOBOT_LIMIT=0
// ECOBOT_LIMIT=0 runs every case. The JSONL is the replay file
// `scripts/eval/run_eval.py --backend replay --predictions <file>` scores.
// Skipped (passes) when ECOBOT_MODEL is not set, so `flutter test` stays fast.
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:ecobot_app/core/ai/engine_settings.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/eval/on_device_eval.dart';
import 'package:ecobot_app/core/data/content_store.dart';
import 'package:ecobot_app/core/rag/retriever.dart';

const _modelPath = String.fromEnvironment('ECOBOT_MODEL');
const _outPath = String.fromEnvironment('ECOBOT_OUT');
const _limit = int.fromEnvironment('ECOBOT_LIMIT');
const _maxTokens = int.fromEnvironment('ECOBOT_MAX_TOKENS', defaultValue: 2048);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test(
    'model benchmark',
    () async {
      // A long cut-off, so the report shows how long the model really takes.
      final gemma = GemmaService(
        generationTimeout: const Duration(minutes: 3),
      )..settings = EngineSettings(contextTokens: _maxTokens);
      final load = Stopwatch()..start();
      expect(await gemma.loadFromFile(_modelPath, modelId: 'bench'), isTrue);
      load.stop();

      final retriever = Retriever()
        ..load(
          passagesFromPack(
            await decodePack(
              await rootBundle.loadString('assets/pack/pack.json'),
            ),
          ),
        );
      final all = await OnDeviceEvaluator.loadGolden();
      final cases = _limit > 0 ? all.take(_limit).toList() : all;

      final outcomes = <EvalOutcome>[];
      final evaluator = OnDeviceEvaluator(gemma: gemma, retriever: retriever);
      await for (final outcome in evaluator.run(cases)) {
        outcomes.add(outcome);
        // ignore: avoid_print
        print(
          '[bench] ${outcomes.length}/${cases.length} '
          '${outcome.latencyMs}ms ${outcome.golden.item} -> '
          '${outcome.predictedCategory} (gold ${outcome.golden.category})',
        );
      }

      final report = OnDeviceEvaluator.formatReport(
        EvalSummary(outcomes),
        '${Platform.operatingSystem} ${Platform.numberOfProcessors} threads',
        '${_modelPath.split('/').last} maxTokens=$_maxTokens '
            'backend=${preferredBackendFor(Platform.operatingSystem)?.name}',
        'bm25',
      );
      // ignore: avoid_print
      print('[bench] model load ${load.elapsedMilliseconds}ms\n$report');
      if (_outPath.isNotEmpty) {
        await File(_outPath).writeAsString(replayJsonl(outcomes));
      }
      await gemma.unload();
    },
    skip: _modelPath.isEmpty,
    timeout: Timeout.none,
  );
}
