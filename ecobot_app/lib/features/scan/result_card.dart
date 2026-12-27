import 'package:flutter/material.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/ui/bin_style.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/models/waste_classification.dart';
import 'package:ecobot_app/core/ui/retro_card.dart';

/// One answer, bin first: the bin block, a safety note, the steps, then
/// "Why?" and "Wrong?".
///
/// - Contract: never shows a bin by colour alone (colour + icon + words).
///   [onCorrect] is called with the bin the user picked and must return what
///   happened; the card shows the outcome. [readOnly] hides "Wrong?".
///   [compact] (the chat bubble) keeps the bin, the safety note and the steps
///   in view and folds the drop-off button, "Wrong?" and "Why?" under "More".
class ResultCard extends StatelessWidget {
  const ResultCard({
    super.key,
    required this.result,
    this.onFindDropOff,
    this.onCorrect,
    this.readOnly = false,
    this.compact = false,
  });

  final ClassificationResult result;
  final VoidCallback? onFindDropOff;
  final Future<CorrectionOutcome> Function(String category)? onCorrect;
  final bool readOnly;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final answer = result.classification;
    final dropOff = answer.specialFacilityRequired && onFindDropOff != null
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: OutlinedButton.icon(
              onPressed: onFindDropOff,
              icon: const Icon(Icons.place_rounded),
              label: Text(l10n.findDropOff),
            ),
          )
        : null;
    final details = <Widget>[
      ?dropOff,
      _Footer(
        confidence: answer.confidence,
        onWrong: readOnly || onCorrect == null
            ? null
            : () => _pickRightBin(context),
      ),
      _WhyPanel(result: result),
    ];
    return RetroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BinBlock(classification: answer),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (answer.safetyNotes?.isNotEmpty ?? false) ...[
                  _SafetyNote(text: answer.safetyNotes!),
                  const SizedBox(height: 16),
                ],
                if (answer.preparationSteps.isNotEmpty) ...[
                  Text(
                    l10n.stepsTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  _Steps(steps: answer.preparationSteps),
                ],
              ],
            ),
          ),
          if (compact)
            ExpansionTile(
              title: Text(l10n.more),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: details,
            )
          else
            ...details,
        ],
      ),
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
    final retro = RetroStyle.of(context);
    return Container(
      // The exact bin colour in every theme; only the rule under it follows
      // the theme's ink.
      decoration: BoxDecoration(
        color: style.color,
        border: retro.borderWidth > 0
            ? Border(
                bottom: BorderSide(color: retro.ink, width: retro.borderWidth),
              )
            : null,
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
                      PromptContract
                              .binTable[classification.category]
                              ?.color ??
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
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_rounded, color: scheme.onErrorContainer),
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

class _Steps extends StatelessWidget {
  const _Steps({required this.steps});

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 24, child: Text('${i + 1}.')),
                Expanded(child: Text(steps[i])),
              ],
            ),
          ),
      ],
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
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(
        children: [
          Expanded(child: Text(l10n.confidenceWords(confidence))),
          if (onWrong != null)
            TextButton.icon(
              onPressed: onWrong,
              icon: const Icon(Icons.edit_rounded),
              label: Text(l10n.wrong),
            ),
        ],
      ),
    );
  }
}

/// Which source answered, whether the safety check stepped in, and the
/// passages the model read.
class _WhyPanel extends StatelessWidget {
  const _WhyPanel({required this.result});

  final ClassificationResult result;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final reason = result.classification.reason;
    return ExpansionTile(
      title: Text(l10n.why),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Text(l10n.answeredBy(l10n.sourceWords(result.method))),
        const SizedBox(height: 8),
        Text(l10n.binColourNote),
        if (reason.isNotEmpty) ...[const SizedBox(height: 8), Text(reason)],
        if (result.safetyOverride != null) ...[
          const SizedBox(height: 8),
          Text(l10n.safetyChanged),
        ],
        const SizedBox(height: 8),
        Text(l10n.notesUsed, style: Theme.of(context).textTheme.titleSmall),
        if (result.retrievedNotes.isEmpty) Text(l10n.noNotes),
        for (final note in result.retrievedNotes)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('• $note'),
          ),
      ],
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
              leading: Icon(
                binStyleFor(bin.key).icon,
                color: binStyleFor(bin.key).color,
              ),
              title: Text(l10n.binName(bin.key)),
              subtitle: Text(l10n.binColourName(bin.value.color)),
              onTap: () => Navigator.pop(context, bin.key),
            ),
        ],
      ),
    );
  }
}
