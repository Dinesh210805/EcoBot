import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ecobot_app/core/ai/engine_settings.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';
import 'package:ecobot_app/core/ui/glass_card.dart';
import 'package:ecobot_app/features/engine/run_line.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

/// Everything a person can tune, each with what it changes.
///
/// - Contract: writes only through `EngineSettingsNotifier.change`. A slider
///   saves when it is let go, not while it moves.
class EngineControls extends ConsumerWidget {
  const EngineControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final now = ref.watch(engineSettingsProvider);
    void change(EngineSettings next) =>
        unawaited(ref.read(engineSettingsProvider.notifier).change(next));
    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.tune,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => change(EngineSettings()),
                  icon: const Icon(EcoIcons.reset, size: 18),
                  label: Text(l10n.tuneReset),
                ),
              ],
            ),
            MetricText(l10n.tuneBinsNote),
            // On Windows only the CPU works, so there is nothing to pick.
            if (!Platform.isWindows)
              _Choice(
                title: l10n.tuneChip,
                note: l10n.tuneReloads,
                value: now.backend,
                options: {
                  EngineBackend.auto: l10n.tuneAuto,
                  EngineBackend.gpu: 'GPU',
                  EngineBackend.cpu: 'CPU',
                },
                onPick: (value) => change(now.copyWith(backend: value)),
              ),
            _Choice(
              title: l10n.tuneSpeculative,
              note: l10n.tuneSpeculativeNote,
              value: now.speculative,
              options: {
                null: l10n.tuneAuto,
                true: l10n.tuneOn,
                false: l10n.tuneOff,
              },
              onPick: (value) => change(now.copyWith(speculative: () => value)),
            ),
            _Choice(
              title: l10n.tuneContext,
              note: l10n.tuneContextNote,
              value: now.contextTokens,
              options: const {2048: '2048', 4096: '4096'},
              onPick: (value) => change(now.copyWith(contextTokens: value)),
            ),
            _Choice(
              title: l10n.tuneNotes,
              note: l10n.tuneNotesNote,
              value: now.notes,
              options: {for (var i = 0; i <= 5; i++) i: '$i'},
              onPick: (value) => change(now.copyWith(notes: value)),
            ),
            _Dial(
              title: l10n.tuneTemperature,
              note: l10n.tuneTemperatureNote,
              value: now.temperature,
              min: 0,
              max: 1,
              steps: 10,
              onSet: (value) => change(now.copyWith(temperature: value)),
            ),
            if (now.temperature > 0) ...[
              _Dial(
                title: 'Top-K',
                note: l10n.tuneTopKNote,
                value: now.topK.toDouble(),
                min: 1,
                max: 64,
                steps: 63,
                whole: true,
                onSet: (value) => change(now.copyWith(topK: value.round())),
              ),
              _Dial(
                title: 'Top-P',
                note: l10n.tuneTopPNote,
                value: now.topP,
                min: 0.1,
                max: 1,
                steps: 18,
                onSet: (value) => change(now.copyWith(topP: value)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A title, what it does, and a few values to tap.
class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.title,
    required this.note,
    required this.value,
    required this.options,
    required this.onPick,
  });

  final String title;
  final String note;
  final T value;
  final Map<T, String> options;
  final void Function(T value) onPick;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.labelLarge),
          MetricText(note),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              for (final option in options.entries)
                ChoiceChip(
                  label: Text(option.value),
                  tooltip: '$title: ${option.value}',
                  selected: option.key == value,
                  onSelected: (_) => onPick(option.key),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A title, what it does, and a slider with its value.
class _Dial extends StatefulWidget {
  const _Dial({
    required this.title,
    required this.note,
    required this.value,
    required this.min,
    required this.max,
    required this.steps,
    required this.onSet,
    this.whole = false,
  });

  final String title;
  final String note;
  final double value;
  final double min;
  final double max;
  final int steps;
  final bool whole;
  final void Function(double value) onSet;

  @override
  State<_Dial> createState() => _DialState();
}

class _DialState extends State<_Dial> {
  /// The value under the finger; null when it is not moving.
  double? _moving;

  String _words(double value) =>
      widget.whole ? '${value.round()}' : value.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    final value = _moving ?? widget.value;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.title}  ${_words(value)}',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          MetricText(widget.note),
          Slider(
            value: value,
            min: widget.min,
            max: widget.max,
            divisions: widget.steps,
            semanticFormatterCallback: (v) => '${widget.title} ${_words(v)}',
            onChanged: (v) => setState(() => _moving = v),
            onChangeEnd: (v) {
              setState(() => _moving = null);
              widget.onSet(v);
            },
          ),
        ],
      ),
    );
  }
}
