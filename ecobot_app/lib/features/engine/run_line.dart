import 'package:flutter/material.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';

/// `340 ms`, `1.9 s`.
String formatMs(int ms) =>
    ms < 1000 ? '$ms ms' : '${(ms / 1000).toStringAsFixed(1)} s';

/// `11.2 tok/s`; a "~" in front when it was counted, not told by the engine.
String formatSpeed(InferenceRun run) {
  final speed = run.tokensPerSecond;
  if (speed == null) return '– tok/s';
  return '${run.estimated ? '~' : ''}${speed.toStringAsFixed(1)} tok/s';
}

/// `GPU`; empty when the runtime does not say.
String formatBackend(String? backend) => (backend ?? '').toUpperCase();

/// The measurements under a model answer, in one small mono line.
class RunLine extends StatelessWidget {
  const RunLine(this.run, {super.key});

  final InferenceRun run;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final first = run.firstTokenMs;
    return MetricText(
      [
        if (first != null) l10n.runFirstWord(formatMs(first)),
        formatSpeed(run),
        '${run.estimated ? '~' : ''}${run.outputTokens} tok',
        formatMs(run.totalMs),
        if (run.backend != null) formatBackend(run.backend),
        if (run.cutOff) l10n.runCutOff,
      ].join(' · '),
    );
  }
}

/// Small muted mono text for measurements.
class MetricText extends StatelessWidget {
  const MetricText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.labelSmall?.copyWith(color: GlassStyle.of(context).muted),
    );
  }
}
