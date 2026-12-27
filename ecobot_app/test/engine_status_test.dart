import 'package:flutter_gemma/flutter_gemma.dart' show PreferredBackend;
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/engine_status.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';

import 'fake_engine.dart';

const _answer = '{"item":"cup","category":"dry_waste","confidence":"high"}';

/// Loading, waiting for it, and unloading.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a question asked while the model loads waits, then is answered',
    () async {
      final gemma = GemmaService()..expectLoad();
      var done = false;
      final answer = gemma.classify('cup').whenComplete(() => done = true);

      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(done, isFalse, reason: 'still loading');

      gemma.useModel(FakeEngine(pieces: const [_answer]));
      expect((await answer)?['category'], 'dry_waste');
    },
  );

  test('the wait for loading is not part of the time limit', () async {
    final gemma = GemmaService(
      generationTimeout: const Duration(milliseconds: 80),
    )..expectLoad();
    final answer = gemma.classify('cup');
    await Future<void>.delayed(const Duration(milliseconds: 150));
    gemma.useModel(FakeEngine(pieces: const [_answer]));

    expect((await answer)?['category'], 'dry_waste');
  });

  test('a load that fails lets the question go on without the model', () async {
    final gemma = GemmaService();
    final loaded = gemma.loadFromFile('/no/such/file', modelId: 'x');
    expect(gemma.status.value, isA<EngineLoading>());

    expect(await gemma.classify('cup'), isNull);
    expect(await loaded, isFalse);
    expect(gemma.status.value, isA<EngineFailed>());
  });

  test('with no model on its way nothing waits', () async {
    expect(await GemmaService().classify('cup'), isNull);
  });

  test('a delete during a load wins', () async {
    final gemma = GemmaService();
    final loaded = gemma.loadFromFile('/no/such/file', modelId: 'x');
    await gemma.unload();

    expect(await loaded, isFalse);
    expect(gemma.status.value, isA<EngineOff>());
    expect(gemma.isReady, isFalse);
  });

  test('the warm-up writes one greedy token and files no run', () async {
    final engine = FakeEngine();
    await GemmaService.warmUp(engine);
    expect(engine.sampling.single.maxOutputTokens, 1);
    expect(engine.sampling.single.topK, 1);

    final cpu = FakeEngine(backend: PreferredBackend.cpu);
    await GemmaService.warmUp(cpu);
    expect(cpu.sampling, isEmpty, reason: 'a CPU has nothing to prepare');
  });

  test('a warm-up that breaks leaves the model usable', () async {
    await GemmaService.warmUp(FakeEngine(broken: true));
  });

  test(
    'a load that breaks with an Error does not leave questions waiting',
    () async {
      final gemma = GemmaService()..useModel(FakeEngine(broken: true));
      final loaded = gemma.loadFromFile('/m', modelId: 'x');

      expect(await gemma.classify('cup'), isNull);
      expect(await loaded, isFalse);
      expect(gemma.status.value, isA<EngineFailed>());
    },
  );

  test('unload stops the running answer before it frees the model', () async {
    final engine = FakeEngine(pieces: const ['{'], hang: true);
    final gemma = GemmaService()..useModel(engine);
    final answer = gemma.explain(
      kind: RunKind.chat,
      systemPrompt: 's',
      prompt: 'p',
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await gemma.unload();

    expect(engine.closed, isTrue);
    await answer;
    expect(gemma.live.value, isNull);
  });
}
