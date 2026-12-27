import 'package:flutter/material.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/features/engine/run_line.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';

/// "Trace": every stage that made the answer with its time, then the reason
/// and the notes the model read.
///
/// - Contract: a stage that did not run, or was not measured (a saved
///   answer), is left out.
class AnswerTrace extends StatelessWidget {
  const AnswerTrace({super.key, required this.result});

  final ClassificationResult result;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final reason = result.classification.reason;
    final notes = result.retrievedNotes;
    return ExpansionTile(
      title: Text(l10n.trace, style: text.labelLarge),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        for (final (stage, detail) in _stages(l10n))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(
                      stage,
                      style: text.labelMedium?.copyWith(
                        color: GlassStyle.of(context).muted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(detail, style: text.labelMedium),
                  ),
                ],
              ),
            ),
          ),
        if (result.safetyOverride != null) ...[
          const SizedBox(height: 8),
          Text(l10n.safetyChanged),
        ],
        if (reason.isNotEmpty) ...[const SizedBox(height: 8), Text(reason)],
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(l10n.notesUsed, style: text.titleSmall),
          for (final note in notes)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• $note'),
            ),
        ],
        const SizedBox(height: 12),
        Text(l10n.binColourNote, style: text.bodySmall),
      ],
    );
  }

  List<(String, String)> _stages(AppLocalizations l10n) {
    final searchMs = result.searchMs;
    final run = result.run;
    final firstMs = run?.firstTokenMs;
    return [
      (l10n.traceSource, l10n.sourceWords(result.method)),
      if (searchMs != null)
        (
          l10n.traceSearch,
          l10n.traceSearchDetail(
            result.retrievedNotes.length,
            formatMs(searchMs),
          ),
        ),
      if (run != null && firstMs != null) ...[
        (
          l10n.traceRead,
          [
            if (run.promptTokens != null) '${run.promptTokens} tok',
            formatMs(firstMs),
          ].join(' · '),
        ),
        (
          l10n.traceWrite,
          '${run.outputTokens} tok · ${formatMs(run.totalMs - firstMs)}',
        ),
      ],
      (
        l10n.traceGuard,
        result.safetyOverride == null
            ? l10n.traceGuardPassed
            : l10n.traceGuardMoved,
      ),
      (l10n.traceTotal, formatMs(result.responseTimeMs)),
    ];
  }
}
