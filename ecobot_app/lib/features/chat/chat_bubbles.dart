import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ecobot_app/core/ai/engine_status.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/guides/guide.dart';
import 'package:ecobot_app/core/guides/guide_chat.dart';
import 'package:ecobot_app/core/guides/guide_match.dart';
import 'package:ecobot_app/core/ui/glass_card.dart';
import 'package:ecobot_app/features/chat/chat_message.dart';
import 'package:ecobot_app/core/ui/numbered_steps.dart';
import 'package:ecobot_app/features/engine/run_line.dart';
import 'package:ecobot_app/features/guides/guide_screen.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/features/scan/result_card.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';

/// One message of the thread: the person's on the right, EcoBot's on the
/// left. [latest] shows the message's chips; older chips are history.
class MessageView extends StatelessWidget {
  const MessageView({
    super.key,
    required this.message,
    required this.latest,
    required this.onChip,
    this.onCorrect,
    this.onFindDropOff,
    this.guides = const [],
  });

  final ChatMessage message;
  final bool latest;
  final void Function(String chip) onChip;
  final Future<CorrectionOutcome> Function(String category)? onCorrect;
  final void Function(String category)? onFindDropOff;

  /// Offered under an answer when one fits its item.
  final List<Guide> guides;

  @override
  Widget build(BuildContext context) {
    final body = switch (message) {
      UserText(:final text) => _UserBubble(child: Text(text)),
      UserPhoto(:final path) => _UserBubble(child: _Photo(path: path)),
      BotNote(:final text, :final run) => _BotBubble(
        child: _WithRun(run: run, child: Text(text)),
      ),
      BotAnswer() => _answer(context, message as BotAnswer),
      BotGuide(:final guide, :final text, :final run) => _GuideAnswer(
        guide: guide,
        text: text,
        run: run,
        onFindDropOff: onFindDropOff,
      ),
    };
    final chips = switch (message) {
      BotNote(:final chips) => chips,
      BotAnswer(:final result) => result.classification.quickReplies,
      UserText() || UserPhoto() || BotGuide() => const <String>[],
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          body,
          if (latest && chips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final chip in chips)
                    ActionChip(
                      label: Text(chip),
                      onPressed: () => onChip(chip),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// One card with the bin first, or a bubble when EcoBot asks or can't tell.
  Widget _answer(BuildContext context, BotAnswer answer) {
    final classification = answer.result.classification;
    final question = classification.clarificationQuestion;
    final asks = question?.isNotEmpty ?? false;
    if (asks || classification.category == PromptContract.unknownCategory) {
      return _words(context, answer, asks ? question : null);
    }
    final drop = onFindDropOff;
    final guide = answer.provisional
        ? null
        : guideForItem(
            classification.itemName,
            classification.category,
            guides,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ResultCard(
          result: answer.result,
          provisional: answer.provisional,
          onCorrect: onCorrect,
          onFindDropOff: drop == null
              ? null
              : () => drop(classification.category),
        ),
        if (guide != null)
          GuideLink(guide: guide, onFindDropOff: onFindDropOff),
      ],
    );
  }

  Widget _words(BuildContext context, BotAnswer answer, String? question) {
    final reply = replyWithoutQuestion(
      answer.result.classification.reply,
      question,
    );
    return _BotBubble(
      child: _WithRun(
        run: answer.result.run,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (reply.isNotEmpty) Text(reply),
            if (question != null)
              Text(question, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}

/// [child] with the model's measurements under it, once there are any.
class _WithRun extends StatelessWidget {
  const _WithRun({required this.run, required this.child});

  final InferenceRun? run;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final measured = run;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        child,
        if (measured != null) ...[
          const SizedBox(height: 10),
          RunLine(measured),
        ],
      ],
    );
  }
}

/// A how-to answer: the model's words, or the guide's own summary and steps.
class _GuideAnswer extends StatelessWidget {
  const _GuideAnswer({
    required this.guide,
    required this.text,
    required this.run,
    required this.onFindDropOff,
  });

  final Guide guide;
  final String? text;
  final InferenceRun? run;
  final void Function(String category)? onFindDropOff;

  @override
  Widget build(BuildContext context) {
    final written = text;
    final parts = written == null
        ? (lead: guide.summary, steps: guide.steps)
        : answerParts(written);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BotBubble(
          child: _WithRun(
            run: run,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (parts.lead.isNotEmpty) Text(parts.lead),
                if (parts.steps.isNotEmpty) NumberedSteps(parts.steps),
                if (written != null)
                  Text(
                    AppLocalizations.of(context).guideFromModel,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ),
        GuideLink(guide: guide, onFindDropOff: onFindDropOff),
      ],
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: scheme.onPrimaryContainer),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// EcoBot's side: a glass card, full width like the bin card.
class _BotBubble extends StatelessWidget {
  const _BotBubble({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      margin: EdgeInsets.zero,
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final label = AppLocalizations.of(context).yourPhoto;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(
        File(path),
        width: 160,
        height: 160,
        fit: BoxFit.cover,
        semanticLabel: label,
        errorBuilder: (_, _, _) => SizedBox.square(
          dimension: 64,
          child: Icon(EcoIcons.photo, semanticLabel: label),
        ),
      ),
    );
  }
}

/// Shown at the bottom of the thread while EcoBot works on an answer.
class ThinkingBubble extends ConsumerWidget {
  const ThinkingBubble({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: ValueListenableBuilder(
              valueListenable: ref.watch(gemmaServiceProvider).status,
              builder: (context, engine, _) => Text(
                engine is EngineLoading ? l10n.loadingFirst : l10n.chatThinking,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The one place to type: text, a photo button, and send.
class InputBar extends StatelessWidget {
  const InputBar({
    super.key,
    required this.controller,
    required this.enabled,
    required this.hint,
    required this.onSend,
    required this.onPhoto,
  });

  final TextEditingController controller;
  final bool enabled;
  final String hint;
  final VoidCallback onSend;
  final VoidCallback onPhoto;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: TextField(
          controller: controller,
          textInputAction: TextInputAction.send,
          onSubmitted: enabled ? (_) => onSend() : null,
          minLines: 1,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: hint,
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: l10n.takePhoto,
                  onPressed: enabled ? onPhoto : null,
                  icon: const Icon(EcoIcons.camera),
                ),
                IconButton(
                  tooltip: l10n.send,
                  onPressed: enabled ? onSend : null,
                  icon: const Icon(EcoIcons.send),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
