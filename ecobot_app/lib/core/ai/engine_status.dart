/// Whether the on-device model can answer now: off, loading, ready or failed.
///
/// - Contract: published only by `GemmaService.status`. `ModelState` says
///   whether the file is on the phone; this says whether it is in memory.
sealed class EngineStatus {
  const EngineStatus();
}

/// No model in memory, and none on its way.
final class EngineOff extends EngineStatus {
  const EngineOff();
}

/// The model is being read into memory; [since] drives the clock on screen.
final class EngineLoading extends EngineStatus {
  const EngineLoading(this.since, {this.warming = false});
  final DateTime since;

  /// True once the file is in memory and the GPU prepares its programs.
  final bool warming;
}

final class EngineReady extends EngineStatus {
  const EngineReady({required this.backend, required this.loadMs});

  /// What the runtime really uses ('gpu', 'cpu'), after any fallback; null
  /// when it does not say.
  final String? backend;
  final int loadMs;
}

final class EngineFailed extends EngineStatus {
  const EngineFailed(this.message);
  final String message;
}
