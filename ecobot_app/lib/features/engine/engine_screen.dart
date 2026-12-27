import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ai/engine_status.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';
import 'package:ecobot_app/core/ui/glass_card.dart';
import 'package:ecobot_app/features/engine/engine_controls.dart';
import 'package:ecobot_app/features/engine/engine_strip.dart';
import 'package:ecobot_app/features/engine/run_line.dart';
import 'package:ecobot_app/features/evaluation/evaluation_screen.dart';
import 'package:ecobot_app/features/models/models_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

void openEngine(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const EngineScreen()));

/// The on-device model, measured: speed now and before, memory, what it runs
/// on, the controls that tune it, and a speed test.
///
/// - Contract: every number is measured on this phone in this session; one
///   that is not known is shown as "–".
class EngineScreen extends ConsumerWidget {
  const EngineScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final gemma = ref.watch(gemmaServiceProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.engine)),
      body: Backdrop(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            const _Speed(),
            const _Facts(),
            ValueListenableBuilder(
              valueListenable: gemma.runs,
              builder: (context, runs, _) => _Runs(runs),
            ),
            const _SpeedTest(),
            const EngineControls(),
            GlassCard(
              child: Column(
                children: [
                  _LinkRow(
                    icon: EcoIcons.chip,
                    title: l10n.engineModelFiles,
                    open: (_) => const ModelsScreen(),
                  ),
                  _LinkRow(
                    icon: EcoIcons.target,
                    title: l10n.diagnostics,
                    subtitle: l10n.diagnosticsExplain,
                    open: (_) => const EvaluationScreen(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The big number: tokens per second now, else of the last run.
class _Speed extends ConsumerWidget {
  const _Speed();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gemma = ref.watch(gemmaServiceProvider);
    final text = Theme.of(context).textTheme;
    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: EngineLineBuilder(
          builder: (context, line) {
            final live = gemma.live.value;
            final last = gemma.runs.value.firstOrNull;
            final speed =
                live?.speedAt(DateTime.now()) ??
                (live == null ? last?.tokensPerSecond : null);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.state, style: text.labelLarge),
                MetricText(line.detail),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    Text(
                      speed?.toStringAsFixed(1) ?? '–',
                      style: text.displayMedium,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('tok/s', style: text.labelLarge),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Four measurements side by side. Memory is read once a second while the
/// screen is open.
class _Facts extends ConsumerStatefulWidget {
  const _Facts();

  @override
  ConsumerState<_Facts> createState() => _FactsState();
}

class _FactsState extends ConsumerState<_Facts> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final gemma = ref.watch(gemmaServiceProvider);
    final model = entryOf(ref.watch(modelManagerProvider));
    return ListenableBuilder(
      listenable: Listenable.merge([gemma.status, gemma.runs]),
      builder: (context, _) {
        final engine = gemma.status.value;
        final ready = engine is EngineReady ? engine : null;
        final first = gemma.runs.value.firstOrNull?.firstTokenMs;
        final memory = ProcessInfo.currentRss / (1024 * 1024 * 1024);
        final facts = [
          (l10n.factLoad, ready == null ? '–' : formatMs(ready.loadMs)),
          (l10n.factFirstWord, first == null ? '–' : formatMs(first)),
          (l10n.factMemory, '${memory.toStringAsFixed(2)} GB'),
          (l10n.factChip, ready == null ? '–' : formatBackend(ready.backend)),
          (
            l10n.factModelSize,
            model == null
                ? '–'
                : '${(model.sizeInBytes / 1e9).toStringAsFixed(1)} GB',
          ),
          (l10n.factContext, '${gemma.settings.contextTokens} tok'),
        ];
        return LayoutBuilder(
          builder: (context, box) {
            final wide = MediaQuery.textScalerOf(context).scale(1) < 1.4;
            final width = wide ? (box.maxWidth - 8) / 2 : box.maxWidth;
            return Wrap(
              spacing: 8,
              children: [
                for (final (label, value) in facts)
                  SizedBox(
                    width: width,
                    child: GlassCard(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MetricText(label),
                            const SizedBox(height: 4),
                            Text(
                              value,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// The last runs: a bar for each one's speed, then the newest in numbers.
class _Runs extends StatelessWidget {
  const _Runs(this.runs);

  final List<InferenceRun> runs;
  static const _listed = 5;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final top = runs.fold(0.1, (best, r) => max(best, r.tokensPerSecond ?? 0));
    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.engineRuns, style: text.titleSmall),
            const SizedBox(height: 10),
            if (runs.isEmpty)
              MetricText(l10n.engineNoRuns)
            else
              ExcludeSemantics(
                child: SizedBox(
                  height: 56,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final run in runs.reversed)
                        Flexible(
                          child: FractionallySizedBox(
                            heightFactor: max(
                              0.04,
                              (run.tokensPerSecond ?? 0) / top,
                            ),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              constraints: const BoxConstraints(maxWidth: 18),
                              decoration: BoxDecoration(
                                color: run == runs.first
                                    ? Theme.of(context).colorScheme.primary
                                    : GlassStyle.of(context).hairline,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            for (final run in runs.take(_listed))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        l10n.runKind(run.kind.name),
                        if (run.promptTokens != null)
                          l10n.runRead('${run.promptTokens}'),
                      ].join(' · '),
                      style: text.labelMedium,
                    ),
                    RunLine(run),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Writes one fixed answer, so runs with different settings compare.
class _SpeedTest extends ConsumerWidget {
  const _SpeedTest();

  static const _tokens = 128;

  Future<void> _run(WidgetRef ref) => ref
      .read(gemmaServiceProvider)
      .explain(
        kind: RunKind.speedTest,
        systemPrompt: 'You are a helpful assistant. Write plain sentences.',
        prompt:
            'Explain in about 120 words why homes should keep wet, dry, '
            'sanitary and special care waste apart.',
        maxOutputTokens: _tokens,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final gemma = ref.watch(gemmaServiceProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: ListenableBuilder(
        listenable: Listenable.merge([gemma.status, gemma.live]),
        builder: (context, _) {
          final free =
              gemma.status.value is EngineReady && gemma.live.value == null;
          return FilledButton.icon(
            onPressed: free ? () => unawaited(_run(ref)) : null,
            icon: const Icon(EcoIcons.speed),
            label: Text(l10n.engineSpeedTest),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          );
        },
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.title,
    required this.open,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final WidgetBuilder open;

  @override
  Widget build(BuildContext context) {
    final detail = subtitle;
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: detail == null ? null : Text(detail),
      trailing: const Icon(EcoIcons.next, size: 18),
      onTap: () =>
          Navigator.of(context).push(MaterialPageRoute<void>(builder: open)),
    );
  }
}
