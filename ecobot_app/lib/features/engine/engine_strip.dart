import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ai/engine_status.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';
import 'package:ecobot_app/core/ui/glass_card.dart';
import 'package:ecobot_app/features/engine/engine_screen.dart';
import 'package:ecobot_app/features/engine/run_line.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

/// What the engine is doing, in words and numbers.
///
/// [busy] means the numbers move, so the reader must tick.
typedef EngineLine = ({String state, String detail, bool busy, bool problem});

/// Reads the three sources (file, memory, running answer) into one line.
///
/// - Contract: pure; [now] is passed in so the clock can be tested.
EngineLine engineLine(
  AppLocalizations l10n, {
  required ModelState model,
  required EngineStatus engine,
  required LiveRun? live,
  required DateTime now,
}) {
  EngineLine line(
    String state,
    String detail, {
    bool busy = false,
    bool problem = false,
  }) => (state: state, detail: detail, busy: busy, problem: problem);

  final name = entryOf(model)?.name ?? '';
  switch (model) {
    case ModelChecking():
      return line(l10n.engineChecking, '');
    case ModelDownloading(:final percent):
      return line(l10n.engineDownloading, '$name · $percent%');
    case ModelVerifying():
      return line(l10n.engineChecking, name);
    case ModelAbsent() || ModelNeedsToken() || ModelFailed():
      return line(l10n.engineNoModel, l10n.engineNoModelDetail, problem: true);
    case ModelReady():
      break;
  }
  if (live != null) {
    final waited = now.difference(live.startedAt).inMilliseconds;
    if (!live.isWriting) {
      return line(l10n.engineReading, formatMs(waited), busy: true);
    }
    final speed = live.speedAt(now);
    return line(
      l10n.engineWriting,
      [
        '${live.pieces} tok',
        if (speed != null) '${speed.toStringAsFixed(1)} tok/s',
        formatMs(waited),
      ].join(' · '),
      busy: true,
    );
  }
  return switch (engine) {
    EngineOff() => line(l10n.engineOff, name),
    EngineLoading(:final since, :final warming) => line(
      warming ? l10n.engineWarming : l10n.engineLoading,
      '$name · ${formatMs(now.difference(since).inMilliseconds)}',
      busy: true,
    ),
    EngineReady(:final backend, :final loadMs) => line(
      l10n.engineReady,
      [
        name,
        if (backend != null) formatBackend(backend),
        l10n.engineLoadedIn(formatMs(loadMs)),
      ].join(' · '),
    ),
    EngineFailed() => line(l10n.engineFailed, name, problem: true),
  };
}

/// Builds with the current [EngineLine], again on every change and 5 times a
/// second while the numbers move.
///
/// - Why its own widget: only this rebuilds while the model writes, not the
///   chat around it.
class EngineLineBuilder extends ConsumerStatefulWidget {
  const EngineLineBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, EngineLine line) builder;

  @override
  ConsumerState<EngineLineBuilder> createState() => _EngineLineBuilderState();
}

class _EngineLineBuilderState extends ConsumerState<EngineLineBuilder> {
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _setTicking(bool on) {
    if (on == (_tick != null)) return;
    _tick?.cancel();
    _tick = on
        ? Timer.periodic(
            const Duration(milliseconds: 200),
            (_) => setState(() {}),
          )
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final gemma = ref.watch(gemmaServiceProvider);
    final model = ref.watch(modelManagerProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([gemma.status, gemma.live]),
      builder: (context, _) {
        final line = engineLine(
          AppLocalizations.of(context),
          model: model,
          engine: gemma.status.value,
          live: gemma.live.value,
          now: DateTime.now(),
        );
        _setTicking(line.busy);
        return widget.builder(context, line);
      },
    );
  }
}

/// The engine's state on top of the chat; a tap opens [EngineScreen].
///
/// - Contract: a screen reader hears the state's name, not the moving numbers.
class EngineStrip extends StatelessWidget {
  const EngineStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: EngineLineBuilder(
        builder: (context, line) => Semantics(
          button: true,
          label: '${l10n.engine}: ${line.state}',
          excludeSemantics: true,
          onTap: () => openEngine(context),
          child: GlassCard(
            margin: EdgeInsets.zero,
            child: InkWell(
              onTap: () => openEngine(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    _StateDot(busy: line.busy, problem: line.problem),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            line.state,
                            style: text.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: line.problem
                                  ? scheme.error
                                  : scheme.onSurface,
                            ),
                          ),
                          MetricText(line.detail),
                        ],
                      ),
                    ),
                    Icon(
                      EcoIcons.next,
                      size: 16,
                      color: GlassStyle.of(context).muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full when ready, a ring while it works, red on a problem.
class _StateDot extends StatelessWidget {
  const _StateDot({required this.busy, required this.problem});

  final bool busy;
  final bool problem;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = problem ? scheme.error : scheme.onSurface;
    return Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: busy ? null : color,
        border: Border.all(color: color, width: 2),
      ),
    );
  }
}
