import 'package:flutter_gemma/flutter_gemma.dart' show SessionMetrics;
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/engine_settings.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';

import 'fake_engine.dart';

const _answer = '{"item":"cup","category":"dry_waste","confidence":"high"}';

/// What is measured about each generation, and how it samples.
void main() {
  test("the engine's own numbers are used when it gives them", () async {
    final gemma = GemmaService()
      ..useModel(
        FakeEngine(
          pieces: const [_answer],
          numbers: SessionMetrics(
            inputTokens: 612,
            outputTokens: 143,
            tokensPerSecond: 11.2,
          ),
        ),
      );
    InferenceRun? heard;
    await gemma.classify('cup', onRun: (run) => heard = run);

    final run = gemma.runs.value.single;
    expect(heard, same(run));
    expect(run.kind, RunKind.bin);
    expect(run.promptTokens, 612);
    expect(run.outputTokens, 143);
    expect(run.tokensPerSecond, 11.2);
    expect(run.backend, 'gpu');
    expect(run.estimated, isFalse);
    expect(run.firstTokenMs, greaterThan(0));
    expect(gemma.live.value, isNull, reason: 'nothing runs any more');
  });

  test('without them the pieces are counted, and it says so', () async {
    final gemma = GemmaService()..useModel(FakeEngine(pieces: ['a', 'b', 'c']));
    await gemma.explain(kind: RunKind.guide, systemPrompt: '', prompt: 'x');

    final run = gemma.runs.value.single;
    expect(run.estimated, isTrue);
    expect(run.outputTokens, 3);
    expect(run.promptTokens, isNull, reason: 'never guessed');
  });

  test('a cut-off answer is measured up to the cut', () async {
    final gemma = GemmaService(
      generationTimeout: const Duration(milliseconds: 80),
    )..useModel(FakeEngine(pieces: ['a', 'b'], hang: true));
    final answer = await gemma.explain(
      kind: RunKind.guide,
      systemPrompt: '',
      prompt: 'x',
    );

    expect(answer?.finished, isFalse);
    expect(gemma.runs.value.single.cutOff, isTrue);
    expect(gemma.runs.value.single.outputTokens, 2);
  });

  test('only the last runs are kept, newest first', () async {
    final gemma = GemmaService()..useModel(FakeEngine());
    for (var i = 0; i < GemmaService.keptRuns + 3; i++) {
      await gemma.explain(kind: RunKind.chat, systemPrompt: '', prompt: '$i');
    }
    final runs = gemma.runs.value;
    expect(runs, hasLength(GemmaService.keptRuns));
    expect(runs.first.at.isAfter(runs.last.at), isTrue);
  });

  test('bin answers stay greedy whatever is tuned; talk follows it', () async {
    final engine = FakeEngine(pieces: const [_answer]);
    final gemma = GemmaService()
      ..settings = EngineSettings(temperature: 1, topK: 64)
      ..useModel(engine);
    await gemma.classify('cup');
    await gemma.explain(kind: RunKind.chat, systemPrompt: '', prompt: 'hi');

    expect(engine.sampling.first.topK, 1);
    expect(engine.sampling.last.topK, 64);
    expect(engine.sampling.last.temperature, 1);
  });
}
