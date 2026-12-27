import 'dart:async';

/// Runs one on-device generation at a time, and stops waiting for one that
/// takes longer than [timeout].
///
/// - Contract: actions run strictly one after another, in call order. The
///   caller's future completes with null after [timeout]; the next action
///   still waits until the slow one has really finished, so the native model
///   is never entered twice.
/// - Fails: an action that throws gives its caller the error; the next action
///   runs normally.
class InferenceGate {
  InferenceGate({required this.timeout});

  /// How long a caller waits, counted from the call (queue time included).
  final Duration timeout;

  Future<void> _tail = Future.value();

  /// Completes when every action queued so far has ended.
  Future<void> get idle => _tail;

  /// Queues [action]; returns its result, or null after [timeout].
  ///
  /// [onTimeout] runs once when the caller gives up. It should ask the
  /// action to stop, so the gate frees up for the next caller.
  // ponytail: if the action never ends even after onTimeout, the gate stays
  // held and every later call times out to null until the app restarts. The
  // plugin offers no stronger cancel than stopGeneration.
  Future<T?> run<T>(
    Future<T?> Function() action, {
    void Function()? onTimeout,
  }) {
    final started = _tail.then((_) => action());
    _tail = started.then<void>((_) {}, onError: (Object _) {});
    return started.timeout(
      timeout,
      onTimeout: () {
        onTimeout?.call();
        return null;
      },
    );
  }
}
