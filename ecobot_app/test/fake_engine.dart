import 'package:flutter_gemma/flutter_gemma.dart';

/// A stand-in for the LiteRT-LM engine: writes [pieces], reports [numbers],
/// and remembers how each session was asked to sample.
class FakeEngine extends InferenceModel {
  FakeEngine({
    this.pieces = const ['ok'],
    this.numbers,
    this.hang = false,
    this.backend = PreferredBackend.gpu,
    this.broken = false,
  });

  final PreferredBackend backend;

  /// Throws an `Error`, not an `Exception`, from every call, as the plugin can.
  final bool broken;

  final List<String> pieces;
  final SessionMetrics? numbers;

  /// Never finishes after the last piece, until it is told to stop.
  final bool hang;
  final sampling = <({double temperature, int topK, int? maxOutputTokens})>[];
  bool closed = false;

  @override
  InferenceModelSession? session;

  @override
  int get maxTokens => 2048;

  @override
  ModelFileType get fileType => ModelFileType.litertlm;

  @override
  PreferredBackend? get activeBackend => backend;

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
  }) async {
    if (broken) throw StateError('broken');
    sampling.add((
      temperature: temperature,
      topK: topK,
      maxOutputTokens: maxOutputTokens,
    ));
    return session = _FakeSession(this);
  }

  @override
  Future<void> close() async {
    if (broken) throw StateError('broken');
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSession extends InferenceModelSession {
  _FakeSession(this.engine);

  final FakeEngine engine;
  bool _stopped = false;

  @override
  Future<void> addQueryChunk(Message message) async {}

  @override
  Stream<String> getResponseAsync() async* {
    for (final piece in engine.pieces) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      yield piece;
    }
    while (engine.hang && !_stopped) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  @override
  Future<void> stopGeneration() async => _stopped = true;

  @override
  SessionMetrics getSessionMetrics() =>
      engine.numbers ?? (throw UnimplementedError());

  @override
  Future<int> sizeInTokens(String text) async => text.length;

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
