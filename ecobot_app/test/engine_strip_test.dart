import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/engine_status.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/model_catalog.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/features/engine/engine_strip.dart';
import 'package:ecobot_app/features/engine/run_line.dart';
import 'package:ecobot_app/l10n/app_localizations_en.dart';

import 'result_card_test.dart' show inApp;

void main() {
  final l10n = AppLocalizationsEn();
  final entry = ModelCatalog.parse(
    File('assets/models.json').readAsStringSync(),
  ).entries.first;
  final now = DateTime(2026, 12, 27, 12);
  final ready = ModelReady(entry, '/m.litertlm');

  EngineLine line(
    ModelState model, {
    EngineStatus engine = const EngineOff(),
    LiveRun? live,
  }) => engineLine(l10n, model: model, engine: engine, live: live, now: now);

  test('without a file it says so, whatever the engine says', () {
    final shown = line(ModelAbsent(entry, lowMemory: false));
    expect(shown.state, 'NO MODEL');
    expect(shown.problem, isTrue);
    expect(line(ModelDownloading(entry, 41)).detail, '${entry.name} · 41%');
  });

  test('loading shows a running clock', () {
    final shown = line(
      ready,
      engine: EngineLoading(now.subtract(const Duration(milliseconds: 3200))),
    );
    expect(shown.state, 'LOADING');
    expect(shown.detail, '${entry.name} · 3.2 s');
    expect(shown.busy, isTrue);
    final warming = line(ready, engine: EngineLoading(now, warming: true));
    expect(warming.state, 'WARMING UP');
  });

  test('ready shows the chip and the load time, and stands still', () {
    final shown = line(
      ready,
      engine: const EngineReady(backend: 'gpu', loadMs: 5400),
    );
    expect(shown.state, 'READY');
    expect(shown.detail, '${entry.name} · GPU · load 5.4 s');
    expect(shown.busy, isFalse);
  });

  test('a run is reading until the first word, then writing', () {
    const engine = EngineReady(backend: 'gpu', loadMs: 5400);
    final started = now.subtract(const Duration(seconds: 3));
    final reading = LiveRun(kind: RunKind.bin, startedAt: started);
    expect(line(ready, engine: engine, live: reading).state, 'READING');

    final writing = LiveRun(
      kind: RunKind.bin,
      startedAt: started,
      pieces: 21,
      firstPieceAt: now.subtract(const Duration(seconds: 2)),
    );
    final shown = line(ready, engine: engine, live: writing);
    expect(shown.state, 'WRITING');
    expect(shown.detail, '21 tok · 10.0 tok/s · 3.0 s');
  });

  test('a failed load is a problem', () {
    expect(line(ready, engine: const EngineFailed('x')).problem, isTrue);
  });

  testWidgets('a counted run is marked "~", a stopped one says so', (
    tester,
  ) async {
    final run = InferenceRun(
      kind: RunKind.guide,
      at: now,
      promptTokens: null,
      outputTokens: 40,
      firstTokenMs: 340,
      tokensPerSecond: 9.8,
      totalMs: 20000,
      backend: null,
      estimated: true,
      cutOff: true,
    );
    await tester.pumpWidget(inApp(RunLine(run)));
    expect(
      find.text(
        'first word 340 ms · ~9.8 tok/s · ~40 tok · 20.0 s · '
        'stopped at the time limit',
      ),
      findsOneWidget,
    );
  });
}
