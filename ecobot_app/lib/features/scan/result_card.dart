import 'package:flutter/material.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/ui/bin_style.dart';
import 'package:ecobot_app/core/ui/numbered_steps.dart';
import 'package:ecobot_app/features/engine/run_line.dart';
import 'package:ecobot_app/features/scan/answer_trace.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/models/waste_classification.dart';
import 'package:ecobot_app/core/ui/glass_card.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';

/// One answer, bin first: the bin block, EcoBot's words, the safety note, the
/// steps, the measurements, then "Trace" and "Wrong?".
///
/// - Contract: never shows a bin by colour alone (colour + icon + words), and
///   the safety note is always in view. [onCorrect] is called with the bin the
///   user picked and must return what happened; the card shows the outcome.
///   [readOnly] hides "Wrong?". A [provisional] card is still being written,
///   so it has no measurements, no trace and no "Wrong?".
class ResultCard extends StatelessWidget {
  const ResultCard({
    super.key,
    required this.result,
    this.onFindDropOff,
    this.onCorrect,
    this.readOnly = false,
    this.provisional = false,
  });

  final ClassificationResult result;
  final VoidCallback? onFindDropOff;
  final Future<CorrectionOutcome> Function(String category)? onCorrect;
  final bool readOnly;
  final bool provisional;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final answer = result.classification;
    final note = answer.safetyNotes ?? '';
    final steps = stepsBeyondNote(answer.preparationSteps, note);
    return GlassCard(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BinBlock(classification: answer),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                if (answer.reply.isNotEmpty) Text(answer.reply),
                if (note.isNotEmpty) _SafetyNote(text: note),
                if (steps.isNotEmpty)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.stepsTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      NumberedSteps(steps),
                    ],
                  ),
                if (answer.specialFacilityRequired && onFindDropOff != null)
                  OutlinedButton.icon(
                    onPressed: onFindDropOff,
                    icon: const Icon(EcoIcons.place),
                    label: Text(l10n.findDropOff),
                  ),
                if (!provisional) _measurements(l10n),
              ],
            ),
          ),
          if (!provisional) ...[
            const Divider(height: 1),
            AnswerTrace(result: result),
            _Footer(
              confidence: answer.confidence,
              onWrong: readOnly || onCorrect == null
                  ? null
                  : () => _pickRightBin(context),
            ),
          ],
        ],
      ),
    );
  }

  /// The model's run; without one, who answered and how long it took.
  Widget _measurements(AppLocalizations l10n) {
    final run = result.run;
    return run != null
        ? RunLine(run)
        : MetricText(
            '${l10n.sourceWords(result.method)} · '
            '${formatMs(result.responseTimeMs)}',
          );
  }

  Future<void> _pickRightBin(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final category = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => _BinPicker(l10n: l10n),
    );
    if (category == null || !context.mounted) return;
    final outcome = await onCorrect!(category);
    if (!context.mounted) return;
    switch (outcome) {
      case CorrectionSaved():
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.correctionSaved)));
      case CorrectionRefused(:final keptCategory, :final reason):
        await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(l10n.correctionRefused(l10n.binName(keptCategory))),
            content: Text(reason),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: Text(l10n.ok),
              ),
            ],
          ),
        );
    }
  }
}

/// The bin colour as a block, with the icon, the category and the bin.
class _BinBlock extends StatelessWidget {
  const _BinBlock({required this.classification});

  final WasteClassification classification;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final style = binStyleFor(classification.category);
    final text = Theme.of(context).textTheme;
    return Container(
      // The exact bin colour in every theme; the line under it keeps the black
      // bin apart from a black screen.
      decoration: BoxDecoration(
        color: style.color,
        border: Border(
          bottom: BorderSide(color: GlassStyle.of(context).hairline),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: MergeSemantics(
        child: Row(
          children: [
            Icon(style.icon, color: Colors.white, size: 48),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    classification.itemName,
                    style: text.bodyLarge?.copyWith(color: Colors.white),
                  ),
                  Text(
                    l10n.binName(classification.category),
                    style: text.headlineSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    // From the category, not the stored colour: saved history and
                    // cloud answers can carry another one.
                    l10n.binColourName(
                      PromptContract.binTable[classification.category]?.color ??
                          'unknown',
                    ),
                    style: text.titleMedium?.copyWith(color: Colors.white),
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

class _SafetyNote extends StatelessWidget {
  const _SafetyNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        border: Border.all(color: scheme.error),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(EcoIcons.danger, color: scheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.of(context).safetyNoteTitle,
                  style: TextStyle(
                    color: scheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(text, style: TextStyle(color: scheme.onErrorContainer)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.confidence, required this.onWrong});

  final String confidence;
  final VoidCallback? onWrong;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
      child: Row(
        children: [
          Expanded(child: MetricText(l10n.confidenceWords(confidence))),
          if (onWrong != null)
            TextButton.icon(
              onPressed: onWrong,
              icon: const Icon(EcoIcons.edit),
              label: Text(l10n.wrong),
            ),
        ],
      ),
    );
  }
}

/// The real bins (not `unknown`), each with its icon and words.
class _BinPicker extends StatelessWidget {
  const _BinPicker({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final bins = PromptContract.binTable.entries.where(
      (entry) => entry.key != PromptContract.unknownCategory,
    );
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              l10n.pickRightBin,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          for (final bin in bins)
            ListTile(
              leading: BinTile(bin.key),
              title: Text(l10n.binName(bin.key)),
              subtitle: Text(l10n.binColourName(bin.value.color)),
              onTap: () => Navigator.pop(context, bin.key),
            ),
        ],
      ),
    );
  }
}

/// [steps] without the ones the safety [note] already says.
List<String> stepsBeyondNote(List<String> steps, String note) {
  String plain(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), '').trim();
  final said = plain(note);
  return [
    for (final step in steps)
      if (step.trim().isNotEmpty && !said.contains(plain(step))) step,
  ];
}
