import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart' as share_plus;

import 'package:ecobot_app/core/ai/safety_guard.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/eval/on_device_eval.dart';
import 'package:ecobot_app/core/rag/retriever.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';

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
  RetrievalMode _retrieval = RetrievalMode.hybrid;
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

  /// The mode asked for, and the mode that actually ran (hybrid is BM25 without vectors).
  String _retrievalLabel() {
    final ran = ref.read(retrieverProvider).effectiveMode(_retrieval);
    return '${_retrieval.name} (ran as ${ran.name})';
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
      mode: _retrieval,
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

  /// Shares the run as `eval-<date>.jsonl` (scored on the laptop by
  /// `scripts/eval/run_eval.py --backend replay`) and the user's corrections
  /// as `corrections-<date>.jsonl`.
  ///
  /// - Writes: both files to the app's temp directory.
  /// - Fails: a write or share error shows a snackbar; nothing is retried.
  Future<void> _export() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final stamp = DateTime.now().toIso8601String().substring(0, 10);
      final dir = await getTemporaryDirectory();
      final evalFile = File('${dir.path}/eval-$stamp.jsonl');
      final correctionsFile = File('${dir.path}/corrections-$stamp.jsonl');
      await evalFile.writeAsString(replayJsonl(_outcomes));
      final corrections = await ref.read(correctionStoreProvider).all();
      await correctionsFile.writeAsString(correctionsJsonl(corrections));
      await share_plus.Share.shareXFiles([
        share_plus.XFile(evalFile.path),
        share_plus.XFile(correctionsFile.path),
      ]);
    } on Exception catch (error) {
      debugPrint('[EvaluationScreen] export failed: $error');
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $error')));
    }
  }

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
            retrieval: _retrieval,
            canRun: total > 0,
            onRetrieval: (mode) => setState(() => _retrieval = mode),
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
              retrieval: _retrieval,
              retrievalLabel: _retrievalLabel(),
              modelId: ref.read(gemmaServiceProvider).modelId ?? 'no model',
              onExport: _export,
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
    required this.retrieval,
    required this.canRun,
    required this.onRetrieval,
    required this.onRun,
  });

  final bool running;
  final RetrievalMode retrieval;
  final bool canRun;
  final ValueChanged<RetrievalMode> onRetrieval;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        // Each mode is a separate run. The delta between them is what retrieval
        // contributes, measured rather than assumed.
        SegmentedButton<RetrievalMode>(
          segments: const [
            ButtonSegment(value: RetrievalMode.off, label: Text('Off')),
            ButtonSegment(value: RetrievalMode.bm25, label: Text('BM25')),
            ButtonSegment(value: RetrievalMode.hybrid, label: Text('Hybrid')),
          ],
          selected: {retrieval},
          onSelectionChanged: running
              ? null
              : (selection) => onRetrieval(selection.first),
        ),
        const SizedBox(height: 6),
        Text(switch (retrieval) {
          RetrievalMode.off => 'Ablation: the model answers unaided',
          RetrievalMode.bm25 => 'Pack passages matched on keywords',
          RetrievalMode.hybrid =>
            'Keywords plus vectors. Without the embedder this runs as BM25',
        }, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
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
                : const Icon(EcoIcons.play),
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
    required this.retrieval,
    required this.retrievalLabel,
    required this.modelId,
    required this.onExport,
  });
  final EvalSummary summary;
  final RetrievalMode retrieval;
  final String retrievalLabel;
  final String modelId;
  final VoidCallback onExport;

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
          note: retrieval == RetrievalMode.off
              ? 'ablation: off'
              : 'items with ≥1 passage retrieved',
        ),

        const SizedBox(height: 20),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: () => _share(context),
              icon: const Icon(EcoIcons.share, size: 18),
              label: const Text('Share report'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => _copy(context),
              icon: const Icon(EcoIcons.copy, size: 18),
              label: const Text('Copy'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onExport,
          icon: const Icon(EcoIcons.download, size: 18),
          label: const Text('Export JSONL'),
        ),
      ],
    );
  }

  String _report() => OnDeviceEvaluator.formatReport(
    summary,
    'this device',
    '$modelId (${SafetyGuard.lexiconTermCount}-term guardrail)',
    retrievalLabel,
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
