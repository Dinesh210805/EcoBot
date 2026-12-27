import 'package:flutter/foundation.dart';

/// What a generation was for.
enum RunKind { bin, guide, chat, photo, speedTest }

/// A generation in progress, for the live display.
@immutable
class LiveRun {
  const LiveRun({
    required this.kind,
    required this.startedAt,
    this.pieces = 0,
    this.firstPieceAt,
  });

  final RunKind kind;
  final DateTime startedAt;

  /// Text pieces heard so far; about one token each.
  final int pieces;

  /// Null while the model is still reading the prompt.
  final DateTime? firstPieceAt;

  bool get isWriting => firstPieceAt != null;

  LiveRun withPiece(DateTime now) => LiveRun(
    kind: kind,
    startedAt: startedAt,
    pieces: pieces + 1,
    firstPieceAt: firstPieceAt ?? now,
  );

  /// Pieces per second so far; null until there are two.
  double? speedAt(DateTime now) {
    final first = firstPieceAt;
    if (first == null || pieces < 2) return null;
    final ms = now.difference(first).inMilliseconds;
    return ms <= 0 ? null : (pieces - 1) * 1000 / ms;
  }
}

/// The numbers the engine reports for one generation; zero or null = not told.
typedef EngineNumbers = ({
  int promptTokens,
  int outputTokens,
  double? tokensPerSecond,
});

/// One finished (or cut-off) generation, measured.
@immutable
class InferenceRun {
  const InferenceRun({
    required this.kind,
    required this.at,
    required this.promptTokens,
    required this.outputTokens,
    required this.firstTokenMs,
    required this.tokensPerSecond,
    required this.totalMs,
    required this.backend,
    required this.estimated,
    required this.cutOff,
  });

  /// Uses the engine's own [numbers]; where it gave none, the clock and the
  /// pieces counted in [live], and then [estimated] is true.
  ///
  /// - Why the first token comes from the clock: it is what the person
  ///   waited, with the session set-up in it.
  factory InferenceRun.measured({
    required LiveRun live,
    required DateTime end,
    required EngineNumbers? numbers,
    required String? backend,
    required bool cutOff,
  }) {
    final told =
        numbers != null &&
        numbers.outputTokens > 0 &&
        (numbers.tokensPerSecond ?? 0) > 0;
    return InferenceRun(
      kind: live.kind,
      at: live.startedAt,
      promptTokens: told && numbers.promptTokens > 0
          ? numbers.promptTokens
          : null,
      outputTokens: told ? numbers.outputTokens : live.pieces,
      firstTokenMs: live.firstPieceAt
          ?.difference(live.startedAt)
          .inMilliseconds,
      tokensPerSecond: told ? numbers.tokensPerSecond : live.speedAt(end),
      totalMs: end.difference(live.startedAt).inMilliseconds,
      backend: backend,
      estimated: !told,
      cutOff: cutOff,
    );
  }

  final RunKind kind;
  final DateTime at;

  /// Null when the engine did not say; never guessed.
  final int? promptTokens;
  final int outputTokens;
  final int? firstTokenMs;
  final double? tokensPerSecond;
  final int totalMs;
  final String? backend;
  final bool estimated;

  /// True when the wait limit stopped it.
  final bool cutOff;

  /// For the log, read on a phone with `adb logcat`.
  @override
  String toString() =>
      'run ${kind.name}: prompt ${promptTokens ?? '?'} tok, '
      'first word ${firstTokenMs ?? '?'} ms, $outputTokens tok at '
      '${tokensPerSecond?.toStringAsFixed(1) ?? '?'} tok/s, total $totalMs ms, '
      '${backend ?? '?'}${estimated ? ', estimated' : ''}'
      '${cutOff ? ', cut off' : ''}';
}
