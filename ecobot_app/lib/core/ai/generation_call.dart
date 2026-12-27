import 'package:flutter/foundation.dart';
import 'package:flutter_gemma/flutter_gemma.dart';

import 'package:ecobot_app/core/ai/engine_settings.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/partial_answer.dart';

/// One generation's state, shared by the gate's action and its timeout.
class GenerationCall {
  GenerationCall(
    this.kind, {
    this.onPartial,
    this.onText,
    this.onRun,
    this.sampling = greedySampling,
    this.maxOutputTokens,
    this.withImage = false,
  });

  final RunKind kind;
  final void Function(PartialAnswer partial)? onPartial;
  final void Function(String soFar)? onText;

  /// Hears the measured run once, before the caller gets its answer.
  final void Function(InferenceRun run)? onRun;
  final Sampling sampling;
  final int? maxOutputTokens;
  final bool withImage;
  final StringBuffer text = StringBuffer();

  /// From the call, queue time included: what the person waits.
  final Stopwatch clock = Stopwatch()..start();
  bool timedOut = false;
  InferenceChat? chat;
  PartialAnswer? _lastPartial;

  /// Appends [token] and tells [onPartial] when a field it reads changed.
  void add(String token) {
    text.write(token);
    if (!timedOut) onText?.call(text.toString());
    final listener = onPartial;
    if (listener == null || timedOut) return;
    final partial = PartialAnswer.parse(text.toString());
    if (_sameFields(partial, _lastPartial)) return;
    if (partial.category != null && _lastPartial?.category == null) {
      // Read from logcat to time the early card on a phone.
      debugPrint('[GemmaService] early answer ${clock.elapsedMilliseconds} ms');
    }
    _lastPartial = partial;
    try {
      listener(partial);
    } on Exception catch (error) {
      // A display problem must not cost the answer still being written.
      debugPrint('[GemmaService] onPartial failed: $error');
    }
  }

  static bool _sameFields(PartialAnswer a, PartialAnswer? b) =>
      b != null &&
      a.item == b.item &&
      a.category == b.category &&
      a.confidence == b.confidence &&
      a.replySoFar == b.replySoFar &&
      a.replyClosed == b.replyClosed;
}
