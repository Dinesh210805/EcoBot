// ignore_for_file: invalid_use_of_visible_for_testing_member

// Plays the README demo in the app's real screens and records it.
//
// Run from ecobot_app/ (needs ffmpeg on the PATH):
//   flutter test tool/readme_demo_test.dart
// Writes docs/screenshots/demo.gif.
//
// The answers are the model's own words, saved from real runs, and they are
// written at the speeds measured on a phone (docs/eval/phone-engine.md). Only
// the model itself is replaced: retrieval, the safety guard, the chat and the
// Engine screen are the app's code.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/app_shell.dart';
import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/engine_status.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/data/content_store.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/data/lookup.dart';
import 'package:ecobot_app/core/data/pack_loader.dart';
import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/core/rag/retriever.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/features/engine/engine_strip.dart';

import '../test/accessibility_test.dart' show app;
import '../test/classification_service_test.dart' show FakeConnectivity;
import '../test/fake_engine.dart';
import 'readme_screenshots_test.dart' show ReadyModelManager, loadFonts;

/// One saved answer, and how fast a phone wrote an answer like it.
typedef _Take = ({
  String text,
  int promptTokens,
  int tokens,
  double speed,
  Duration firstWord,
});

const _question = 'pesticide ki bottle ko kaunse bin mein daalna chahiye?';

/// The benchmark's answer to [_question] (E2B on a laptop), at the speed of
/// the phone's battery answer.
const _bin = (
  text:
      '{"item":"pesticide ki bottle","category":"hazardous",'
      '"confidence":"high","reply":"Please put the pesticide bottle in the '
      'black bin for special care waste. This is important for safety.",'
      '"reason":"Pesticide bottles contain chemicals and must be treated as '
      'hazardous waste.","preparation_steps":["Seal the bottle tightly",'
      '"Wrap in newspaper","Hand over to hazardous waste collection"],'
      '"safety_notes":"Handle with care; avoid skin contact.",'
      '"special_facility_required":true,"clarification_question":null,'
      '"quick_replies":[]}',
  promptTokens: 964,
  tokens: 135,
  speed: 14.4,
  firstWord: Duration(milliseconds: 1293),
);

/// Asked and answered on the phone.
const _howTo = (
  text:
      'You can start composting by turning kitchen scraps into compost in a '
      'pot or bucket.\n'
      '- Take a pot or bucket with small holes for air, and a tray below it.\n'
      '- Put a layer of dry leaves, cocopeat or torn cardboard at the bottom.\n'
      '- Add your kitchen scraps in small pieces.\n'
      '- Cover the scraps with dry leaves or cocopeat every time.',
  promptTokens: 441,
  tokens: 80,
  speed: 16.0,
  firstWord: Duration(milliseconds: 905),
);

/// Writes the takes one after another, each at its own speed.
class _Player extends FakeEngine {
  _Player(this._takes);

  final List<_Take> _takes;
  int _next = 0;

  @override
  Future<InferenceModelSession> createSession({
    double temperature = .8,
    int randomSeed = 1,
    int topK = 1,
    double? topP,
    String? loraPath,
    bool? enableVisionModality,
    bool? enableAudioModality,
    String? systemInstruction,
    bool enableThinking = false,
    List<Tool> tools = const [],
    int? maxOutputTokens,
  }) async => session = _TakeSession(_takes[_next++]);
}

class _TakeSession extends InferenceModelSession {
  _TakeSession(this.take);

  final _Take take;

  @override
  Future<void> addQueryChunk(Message message) async {}

  @override
  Stream<String> getResponseAsync() async* {
    await Future<void>.delayed(take.firstWord);
    final gap = Duration(microseconds: 1000000 ~/ take.speed);
    final length = take.text.length;
    for (var i = 0; i < take.tokens; i++) {
      yield take.text.substring(
        length * i ~/ take.tokens,
        length * (i + 1) ~/ take.tokens,
      );
      await Future<void>.delayed(gap);
    }
  }

  @override
  SessionMetrics getSessionMetrics() => SessionMetrics(
    inputTokens: take.promptTokens,
    outputTokens: take.tokens,
    tokensPerSecond: take.speed,
  );

  @override
  Future<void> stopGeneration() async {}

  @override
  Future<int> sizeInTokens(String text) async => text.length;

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoCorrections extends CorrectionStore {
  _NoCorrections() : super(() => throw UnimplementedError());

  @override
  Future<String?> categoryFor(String key) async => null;
}

/// Films the app at [_fps] frames a second, in real time.
///
/// - Why real time: the clocks on screen read `DateTime.now()`, so the test's
///   own clock must move with it.
class _Camera {
  _Camera(this.tester, this.out);

  static const _fps = 10;
  static const size = '432x960';

  final WidgetTester tester;
  final RandomAccessFile out;
  final _clock = Stopwatch()..start();
  Duration _shown = Duration.zero;
  int _frames = 0;

  Future<void> film(Duration length) async {
    final end = _clock.elapsed + length;
    while (_clock.elapsed < end) {
      await _catchUp();
      await tester.runAsync(() async {
        final bytes = await _frame();
        // A slow frame stays on screen for the time it took.
        while (_frames * 1000 < _shown.inMilliseconds * _fps) {
          out.writeFromSync(bytes);
          _frames++;
        }
        final wait = Duration(milliseconds: _frames * 1000 ~/ _fps);
        if (wait > _clock.elapsed) {
          await Future<void>.delayed(wait - _clock.elapsed);
        }
      });
    }
  }

  Future<List<int>> _frame() async {
    final screen = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('screen')),
    );
    final image = await screen.toImage(pixelRatio: 1.2);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  Future<void> type(String text) async {
    for (var i = 2; i <= text.length + 1; i += 2) {
      final typed = text.substring(0, i.clamp(0, text.length));
      await tester.enterText(find.byType(TextField).first, typed);
      await film(const Duration(milliseconds: 90));
    }
    await tester.enterText(find.byType(TextField).first, text);
    await film(const Duration(milliseconds: 300));
    // Catch the test's clock up, or the answer would start a frame early.
    await _catchUp();
    await tester.tap(find.byTooltip('Get answer'));
  }

  Future<void> _catchUp() async {
    final now = _clock.elapsed;
    await tester.pump(now - _shown);
    _shown = now;
  }

  Future<void> scroll(Finder list, double by) async {
    const steps = 12;
    for (var i = 0; i < steps; i++) {
      await tester.drag(list, Offset(0, by / steps), touchSlopY: 0);
      await film(const Duration(milliseconds: 60));
    }
  }
}

void main() {
  late LookupIndex index;
  late Pack pack;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await loadFonts();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    pack = await decodePack(File('assets/pack/pack.json').readAsStringSync());
    final db = await AppDatabase.openAt(inMemoryDatabasePath);
    await PackLoader.ensureSeeded(db, pack);
    index = await LookupIndex.load(db);
  });

  testWidgets('demo', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final started = DateTime.now().subtract(const Duration(seconds: 6));
    final gemma = GemmaService();
    gemma.status.value = EngineLoading(started, warming: true);
    final service = ClassificationService(
      lookup: () async => index,
      corrections: _NoCorrections(),
      gemma: gemma,
      retriever: Retriever()..load(passagesFromPack(pack)),
      cloudClassifier: CloudClassifier(),
      connectivity: FakeConnectivity(online: false),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('screen'),
        child: app(
          const AppShell(),
          modelManager: ReadyModelManager.new,
          service: service,
          gemma: gemma,
        ),
      ),
    );

    final raw = File('${Directory.systemTemp.path}/ecobot_demo.rgba');
    final out = raw.openSync(mode: FileMode.write);
    final camera = _Camera(tester, out);

    await camera.film(const Duration(milliseconds: 900));
    await camera.type(_question);
    // Ready 9.9 s after the app opened, as on the phone.
    final left =
        const Duration(milliseconds: 9894) - DateTime.now().difference(started);
    if (!left.isNegative) await camera.film(left);
    gemma.useModel(_Player([_bin, _howTo]));
    gemma.status.value = const EngineReady(backend: 'gpu', loadMs: 9894);
    await camera.film(const Duration(seconds: 13));
    await camera.scroll(find.byType(ListView).first, -260);
    await camera.film(const Duration(milliseconds: 1800));

    await camera.type('How do I start composting?');
    await camera.film(const Duration(milliseconds: 9000));

    await tester.tap(find.byType(EngineStrip));
    await camera.film(const Duration(seconds: 4));

    out.closeSync();
    await tester.pumpWidget(const SizedBox());
    final made = await tester.runAsync(
      () => Process.run('ffmpeg', [
        '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba', //
        '-s', _Camera.size, '-r', '${_Camera._fps}', '-i', raw.path,
        '-vf',
        'split[a][b];[a]palettegen=max_colors=64[p];'
            '[b][p]paletteuse=dither=none:diff_mode=rectangle',
        '../docs/screenshots/demo.gif',
      ]),
    );
    raw.deleteSync();
    expect(made!.exitCode, 0, reason: '${made.stderr}');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
