import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart' as share_plus;

import 'package:ecobot_app/core/ai/safety_guard.dart';
import 'package:ecobot_app/core/eval/on_device_eval.dart';
import 'package:ecobot_app/providers.dart';

/// Runs the held-out golden set through the real on-device pipeline.
///
/// This exists because latency, thermal behaviour and quantisation loss cannot
/// be measured anywhere but the device. The offline harness in `scripts/eval/`
/// owns the accuracy story over the full 212-row test split; this screen owns
/// the numbers that only a phone can produce, and reports accuracy on its 40
/// stratified rows alongside them so the two can be compared.
class EvaluationScreen extends ConsumerStatefulWidget {
  const EvaluationScreen({super.key});

  @override
  ConsumerState<EvaluationScreen> createState() => _EvaluationScreenState();
}

class _EvaluationScreenState extends ConsumerState<EvaluationScreen> {
  List<GoldenCase> _cases = const [];
  final List<EvalOutcome> _outcomes = [];
  bool _running = false;
  bool _useRag = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCases();
  }

  Future<void> _loadCases() async {
    try {
      final cases = await OnDeviceEvaluator.loadGolden();
      if (mounted) setState(() => _cases = cases);
    } on Exception catch (error) {
      if (mounted) setState(() => _error = 'Could not load golden set: $error');
    }
  }

  Future<void> _run() async {
    final gemma = ref.read(gemmaServiceProvider);
    if (!gemma.isReady) {
      setState(
        () => _error =
            'The on-device model is not loaded. Load it in Settings first — '
            'this screen measures the model, so there is nothing to measure '
            'without it.',
      );
      return;
    }

    setState(() {
      _running = true;
      _error = null;
      _outcomes.clear();
    });

    final evaluator = OnDeviceEvaluator(
      gemma: gemma,
      retriever: ref.read(retrieverProvider),
      useRag: _useRag,
    );

    try {
      await for (final outcome in evaluator.run(_cases)) {
        if (!mounted) return;
        setState(() => _outcomes.add(outcome));
      }
    } on Exception catch (error) {
      if (mounted) setState(() => _error = 'Run failed: $error');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  EvalSummary get _summary => EvalSummary(_outcomes);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = _outcomes.length;
    final total = _cases.length;

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _Header(total: total),
          const SizedBox(height: 16),
          _RunControls(
            running: _running,
            useRag: _useRag,
            canRun: total > 0,
            onToggleRag: (value) => setState(() => _useRag = value),
            onRun: _run,
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            _Notice(text: _error!, tone: scheme.error),
          ],
          if (_running || done > 0) ...[
            const SizedBox(height: 16),
            _Progress(done: done, total: total, running: _running),
          ],
          if (done > 0) ...[
            const SizedBox(height: 20),
            _Results(
              summary: _summary,
              useRag: _useRag,
              modelId: ref.read(gemmaServiceProvider).modelId ?? 'no model',
            ),
            const SizedBox(height: 20),
            _PerItem(outcomes: _outcomes),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.total});
  final int total;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'On-device evaluation',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '$total held-out items from the test split, stratified across all 8 '
          'categories and all 3 confidence levels. Runs through the same '
          'prompt, parser and safety guardrail the Classify tab uses — an '
          'evaluator with its own code path would measure a system you do not '
          'ship.',
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _RunControls extends StatelessWidget {
  const _RunControls({
    required this.running,
    required this.useRag,
    required this.canRun,
    required this.onToggleRag,
    required this.onRun,
  });

  final bool running;
  final bool useRag;
  final bool canRun;
  final ValueChanged<bool> onToggleRag;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        // Toggling retrieval is a genuine ablation: run twice and the delta is
        // what the RAG layer contributes, measured rather than assumed.
        SwitchListTile(
          value: useRag,
          onChanged: running ? null : onToggleRag,
          contentPadding: EdgeInsets.zero,
          title: Text(
            'Retrieval enabled',
            style: TextStyle(fontSize: 14, color: scheme.onSurface),
          ),
          subtitle: Text(
            useRag
                ? 'Knowledge-base passages are injected into the prompt'
                : 'Ablation: model answers unaided',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: running || !canRun ? null : onRun,
            icon: running
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.play_arrow),
            label: Text(running ? 'Running…' : 'Run evaluation'),
          ),
        ),
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({
    required this.done,
    required this.total,
    required this.running,
  });
  final int done;
  final int total;
  final bool running;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: total == 0 ? 0 : done / total,
          backgroundColor: scheme.surfaceContainerHigh,
        ),
        const SizedBox(height: 6),
        Text(
          '$done / $total items${running ? "" : " — complete"}',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({
    required this.summary,
    required this.useRag,
    required this.modelId,
  });
  final EvalSummary summary;
  final bool useRag;
  final String modelId;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final criticals = summary.criticalMisses;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel('Accuracy  (n=${summary.n})'),
        _MetricRow(
          'macro-F1',
          summary.macroF1.toStringAsFixed(3),
          note: 'headline — accuracy alone flatters majority-class bias',
        ),
        _MetricRow('accuracy', _pct(summary.accuracy)),
        _MetricRow('JSON parseable', _pct(summary.jsonValidity)),
        _MetricRow('schema valid', _pct(summary.schemaValidity)),

        const SizedBox(height: 18),
        _SectionLabel('Safety'),
        // Counted, never averaged. "0.9%" hides that it happened at all.
        _MetricRow(
          'critical misses',
          '${criticals.length}',
          tone: criticals.isEmpty ? scheme.primary : scheme.error,
          note: criticals.isEmpty
              ? 'no hazardous or e-waste item sent to a general stream'
              : criticals
                    .map(
                      (o) =>
                          '${o.golden.item} (${o.golden.category} → ${o.predictedCategory})',
                    )
                    .join('; '),
        ),
        _MetricRow(
          'guardrail overrides',
          '${summary.guardrailOverrides}',
          note: 'deterministic lexicon corrected the model',
        ),

        const SizedBox(height: 18),
        _SectionLabel('Latency on this device'),
        _MetricRow('p50', '${summary.latencyPercentile(50)} ms'),
        _MetricRow('p95', '${summary.latencyPercentile(95)} ms'),
        _MetricRow('p99', '${summary.latencyPercentile(99)} ms'),
        if (currentRssBytes() case final rss?)
          _MetricRow(
            'process RSS',
            '${(rss / (1024 * 1024)).toStringAsFixed(0)} MB',
          ),

        const SizedBox(height: 18),
        _SectionLabel('Calibration'),
        for (final level in const ['high', 'medium', 'low'])
          if (summary.reliability[level] case final entry?)
            _MetricRow(
              'stated "$level"',
              _pct(entry.accuracy),
              note: 'n=${entry.n}',
            ),
        if (summary.isCalibrationMonotonic case final monotonic?)
          _MetricRow(
            'monotonic',
            monotonic ? 'yes' : 'NO',
            tone: monotonic ? scheme.primary : scheme.error,
            note: monotonic
                ? 'accuracy falls as stated confidence falls — the app can '
                      'trust confidence when deciding to ask a question'
                : 'confidence carries no information; the clarification '
                      'behaviour is not justified by the data',
          ),

        const SizedBox(height: 18),
        _SectionLabel('Behaviour'),
        if (summary.clarifyRecall case final recall?)
          _MetricRow(
            'clarify recall',
            _pct(recall),
            note: 'asked a question when the gold answer does',
          ),
        if (summary.falseConfidenceRate case final rate?)
          _MetricRow('false confidence', _pct(rate), note: 'lower is better'),
        _MetricRow(
          'retrieval coverage',
          _pct(summary.ragCoverage),
          note: useRag ? 'items with ≥1 passage retrieved' : 'ablation: off',
        ),

        const SizedBox(height: 20),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: () => _share(context),
              icon: const Icon(Icons.ios_share, size: 18),
              label: const Text('Share report'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => _copy(context),
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy'),
            ),
          ],
        ),
      ],
    );
  }

  String _report() => OnDeviceEvaluator.formatReport(
    summary,
    'this device',
    '$modelId (${SafetyGuard.lexiconTermCount}-term guardrail)',
    useRag,
  );

  void _share(BuildContext context) {
    share_plus.Share.share(_report());
  }

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: _report()));
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Report copied')));
    }
  }

  static String _pct(double value) => '${(value * 100).toStringAsFixed(1)}%';
}

class _PerItem extends StatelessWidget {
  const _PerItem({required this.outcomes});
  final List<EvalOutcome> outcomes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wrong = outcomes.where((o) => !o.correct).toList();
    if (wrong.isEmpty) {
      return Text(
        'Every item classified correctly.',
        style: TextStyle(fontSize: 13, color: scheme.primary),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('Misses'),
        // Showing the actual failures is the point. An eval screen that only
        // reports a headline number is a scoreboard, not a diagnostic.
        for (final outcome in wrong)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  outcome.golden.item,
                  style: TextStyle(fontSize: 13, color: scheme.onSurface),
                ),
                Text(
                  '${outcome.golden.category} → '
                  '${outcome.predictedCategory ?? "unparseable"}'
                  '${outcome.safetyOverride != null ? "  (guardrail: ${outcome.safetyOverride})" : ""}'
                  '  ·  ${outcome.latencyMs} ms',
                  style: TextStyle(
                    fontSize: 11,
                    color: outcome.isCriticalMiss
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow(this.label, this.value, {this.note, this.tone});
  final String label;
  final String value;
  final String? note;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 13, color: scheme.onSurface),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: tone ?? scheme.onSurface,
                ),
              ),
            ],
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                note!,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.tone});
  final String text;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.08),
        border: Border.all(color: tone.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, height: 1.5, color: tone),
      ),
    );
  }
}
