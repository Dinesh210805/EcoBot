import 'package:ecobot_app/core/ai/model_catalog.dart';

/// Where the on-device model is in its life: checking, absent, downloading,
/// needing a token, verifying, ready, or failed.
///
/// - Contract: produced only by `ModelManager`; the Models screen and the
///   model loader in `main.dart` render or react to it with an exhaustive
///   `switch`.
/// - Change together: `docs/LLD.md` §5 draws this state machine.
sealed class ModelState {
  const ModelState();
}

/// The entry a state is about; null while checking at startup.
ModelEntry? entryOf(ModelState state) => switch (state) {
  ModelChecking() => null,
  ModelAbsent(:final entry) ||
  ModelDownloading(:final entry) ||
  ModelNeedsToken(:final entry) ||
  ModelVerifying(:final entry) ||
  ModelReady(:final entry) ||
  ModelFailed(:final entry) => entry,
};

/// Startup: reading prefs and looking for the file.
final class ModelChecking extends ModelState {
  const ModelChecking();
}

/// No file. [lowMemory] means the phone has less RAM than the entry asks
/// for; the user is warned but may still download.
final class ModelAbsent extends ModelState {
  const ModelAbsent(this.entry, {required this.lowMemory});
  final ModelEntry entry;
  final bool lowMemory;
}

final class ModelDownloading extends ModelState {
  const ModelDownloading(this.entry, this.percent);
  final ModelEntry entry;

  /// 0–100, as reported by the downloader.
  final int percent;
}

/// Hugging Face answered 401 or 403: the user must accept the licence and
/// paste a token, then retry.
final class ModelNeedsToken extends ModelState {
  const ModelNeedsToken(this.entry);
  final ModelEntry entry;
}

/// Checking size and SHA-256 of a downloaded or imported file.
final class ModelVerifying extends ModelState {
  const ModelVerifying(this.entry);
  final ModelEntry entry;
}

/// A checked file at [path], ready to load.
final class ModelReady extends ModelState {
  const ModelReady(this.entry, this.path);
  final ModelEntry entry;
  final String path;
}

/// Something went wrong; [message] is shown to the user as is.
final class ModelFailed extends ModelState {
  const ModelFailed(this.entry, this.message);
  final ModelEntry entry;
  final String message;
}
