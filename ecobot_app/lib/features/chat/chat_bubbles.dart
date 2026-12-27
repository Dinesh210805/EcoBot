import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/guides/guide.dart';
import 'package:ecobot_app/core/guides/guide_match.dart';
import 'package:ecobot_app/core/ui/retro_card.dart';
import 'package:ecobot_app/features/chat/chat_message.dart';
import 'package:ecobot_app/features/guides/guide_screen.dart';
import 'package:ecobot_app/features/models/models_screen.dart';
import 'package:ecobot_app/features/scan/result_card.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';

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
      BotNote(:final text) => _BotBubble(child: Text(text)),
      BotAnswer() => _answer(context, message as BotAnswer),
      BotGuide(:final guide, :final text) => _GuideAnswer(
        guide: guide,
        text: text,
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

  /// The reply first; then the question if it asks, else the bin card.
  Widget _answer(BuildContext context, BotAnswer answer) {
    final classification = answer.result.classification;
    final question = classification.clarificationQuestion;
    final asks = question?.isNotEmpty ?? false;
    final showCard =
        !asks && classification.category != PromptContract.unknownCategory;
    final drop = onFindDropOff;
    final guide = showCard && !answer.provisional
        ? guideForItem(classification.itemName, classification.category, guides)
        : null;
    final reply = asks
        ? replyWithoutQuestion(classification.reply, question)
        : classification.reply;
    // The words in a bubble, the bin card under it: one outline each.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Empty only while an early answer waits for its first words.
        if (reply.isNotEmpty || asks)
          _BotBubble(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (reply.isNotEmpty) Text(reply),
                if (asks) ...[
                  if (reply.isNotEmpty) const SizedBox(height: 8),
                  Text(
                    question!,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ],
            ),
          ),
        if (showCard) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 24),
            child: ResultCard(
              result: answer.result,
              compact: true,
              onCorrect: onCorrect,
              onFindDropOff: drop == null
                  ? null
                  : () => drop(classification.category),
            ),
          ),
          if (guide != null)
            GuideLink(guide: guide, onFindDropOff: onFindDropOff),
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
    required this.onFindDropOff,
  });

  final Guide guide;
  final String? text;
  final void Function(String category)? onFindDropOff;

  @override
  Widget build(BuildContext context) {
    final answer = text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BotBubble(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(answer ?? guide.summary),
              if (answer == null)
                for (final (index, step) in guide.steps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('${index + 1}. $step'),
                  )
              else ...[
                const SizedBox(height: 6),
                Text(
                  AppLocalizations.of(context).guideFromModel,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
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

/// EcoBot's side: the theme's card, full width so the bin card fits.
class _BotBubble extends StatelessWidget {
  const _BotBubble({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 24),
      child: RetroCard(
        margin: EdgeInsets.zero,
        child: Padding(padding: const EdgeInsets.all(12), child: child),
      ),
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
          child: Icon(Icons.photo_rounded, semanticLabel: label),
        ),
      ),
    );
  }
}

/// Shown at the bottom of the thread while EcoBot works on an answer.
class ThinkingBubble extends StatelessWidget {
  const ThinkingBubble({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          const SizedBox(width: 12),
          Flexible(child: Text(AppLocalizations.of(context).chatThinking)),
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
                  icon: const Icon(Icons.photo_camera_rounded),
                ),
                IconButton(
                  tooltip: l10n.send,
                  onPressed: enabled ? onSend : null,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Says when answers come from the built-in list only, with a way to fix it.
class ModelBanner extends ConsumerWidget {
  const ModelBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final message = switch (ref.watch(modelManagerProvider)) {
      ModelReady() => null,
      ModelChecking() ||
      ModelDownloading() ||
      ModelVerifying() => l10n.modelBusyBanner,
      ModelAbsent() ||
      ModelNeedsToken() ||
      ModelFailed() => l10n.modelMissingBanner,
    };
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: RetroCard(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          // Message and button side by side keep the thread tall; at large
          // text sizes they wrap instead of squeezing the message.
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(message),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ModelsScreen()),
                ),
                child: Text(l10n.getModel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
