import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/ui/bin_style.dart';
import 'package:ecobot_app/features/models/models_screen.dart';
import 'package:ecobot_app/features/scan/result_card.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/models/waste_classification.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/core/ui/retro_card.dart';

/// The home tab: one question, "What are you throwing away?", and its answer.
///
/// - Contract: every answer comes from `ClassificationService` (text, a reply
///   to its question, or a photo). An answer with a real category is saved to
///   history; a question is not.
/// - Reads/Writes: `history` through `HistoryService`; `corrections` through
///   `ClassificationService.correct`.
class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key, this.onFindDropOff});

  /// Called with the category when the user asks for a drop-off point.
  final void Function(String category)? onFindDropOff;

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  final _input = TextEditingController();
  final _reply = TextEditingController();

  /// What the user asked about, and their replies to its questions so far.
  String _item = '';
  List<String> _replies = const [];
  ClassificationResult? _result;

  /// The line under the input after a photo, and whether the input holds a
  /// name read from that photo (saved to history as a photo scan).
  String? _photoNote;
  bool _nameFromPhoto = false;
  bool _busy = false;
  bool _failed = false;
  List<WasteClassification> _recent = const [];

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  @override
  void dispose() {
    _input.dispose();
    _reply.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    final recent = await ref.read(historyServiceProvider).getHistory(limit: 3);
    if (mounted) setState(() => _recent = recent);
  }

  Future<void> _ask(String text) async {
    final item = text.trim();
    if (item.isEmpty || _busy) return;
    _input.text = item;
    _item = item;
    _replies = const [];
    final inputKind = _nameFromPhoto ? 'photo' : 'text';
    setState(() {
      _photoNote = null;
      _nameFromPhoto = false;
    });
    await _run(
      () => ref.read(classificationServiceProvider).classify(item),
      inputKind: inputKind,
    );
  }

  Future<void> _answerQuestion() async {
    final reply = _reply.text.trim();
    if (reply.isEmpty || _busy) return;
    _reply.clear();
    _replies = [..._replies, reply];
    await _run(
      () => ref
          .read(classificationServiceProvider)
          .classify(_item, replies: _replies),
      inputKind: 'text',
    );
  }

  /// Puts the photo's item name in the input for the user to confirm; no
  /// bin is shown until they tap the arrow.
  Future<void> _takePhoto() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final picker = ImagePicker();
    // Desktop builds have no camera picker; there the button opens a file.
    final picked = await picker.pickImage(
      source: picker.supportsImageSource(ImageSource.camera)
          ? ImageSource.camera
          : ImageSource.gallery,
      maxWidth: 1024,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _busy = true;
      _failed = false;
      _result = null;
      _photoNote = null;
    });
    String? name;
    try {
      name = await ref
          .read(classificationServiceProvider)
          .namePhoto(File(picked.path));
    } on Exception catch (error) {
      debugPrint('[ScanScreen] photo naming failed: $error');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _nameFromPhoto = name != null;
      _photoNote = name == null ? l10n.photoUnknown : l10n.photoConfirm;
      if (name != null) _input.text = name;
    });
  }

  /// Stores the user's bin for the answered item; a saved one is shown at once.
  Future<CorrectionOutcome> _correct(String category) async {
    final service = ref.read(classificationServiceProvider);
    final item = _result?.classification.itemName ?? _item;
    final outcome = await service.correct(item, category);
    if (outcome is CorrectionSaved) {
      _item = item;
      _replies = const [];
      await _run(() => service.classify(item), inputKind: 'text');
    }
    return outcome;
  }

  /// Runs one classification and shows it; saves a real answer to history.
  ///
  /// - Fails: an exception from a tier shows a "try again" line, never a bin.
  Future<void> _run(
    Future<ClassificationResult> Function() classify, {
    required String inputKind,
  }) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final result = await classify();
      if (!mounted) return;
      setState(() => _result = result);
      if (result.classification.category != PromptContract.unknownCategory) {
        await ref
            .read(historyServiceProvider)
            .saveClassification(result, inputKind: inputKind);
        await _loadRecent();
      }
    } on Exception catch (error) {
      debugPrint('[ScanScreen] classification failed: $error');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final result = _result;
    final question = result?.classification.clarificationQuestion;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Image.asset(
          'assets/images/ecobot_icon_foreground.png',
          height: 64,
          semanticLabel: 'EcoBot',
        ),
        const SizedBox(height: 8),
        Text(l10n.scanPrompt, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        TextField(
          controller: _input,
          textInputAction: TextInputAction.search,
          onSubmitted: _ask,
          decoration: InputDecoration(
            hintText: l10n.scanHint,
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: l10n.takePhoto,
                  onPressed: _takePhoto,
                  icon: const Icon(Icons.photo_camera_rounded),
                ),
                IconButton(
                  tooltip: l10n.send,
                  onPressed: () => _ask(_input.text),
                  icon: const Icon(Icons.arrow_forward_rounded),
                ),
              ],
            ),
          ),
        ),
        if (_photoNote != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_photoNote!),
          ),
        // Below the input, so large text never pushes the input off screen.
        const SizedBox(height: 12),
        const _ModelBanner(),
        if (_recent.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final item in _recent)
                ActionChip(
                  avatar: Icon(binStyleFor(item.category).icon),
                  label: Text(item.itemName),
                  onPressed: () => _ask(item.itemName),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        if (_busy)
          Row(
            children: [
              const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(width: 12),
              Text(l10n.checking),
            ],
          )
        else if (_failed)
          Text(
            l10n.classifyFailed,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          )
        else if (result != null && (question?.isNotEmpty ?? false))
          _QuestionBox(
            question: question!,
            controller: _reply,
            onAnswer: _answerQuestion,
          )
        else if (result != null)
          ResultCard(
            result: result,
            onCorrect: _correct,
            onFindDropOff: widget.onFindDropOff == null
                ? null
                : () => widget.onFindDropOff!(result.classification.category),
          ),
      ],
    );
  }
}

/// The one question EcoBot asks when it is not sure, with a reply box.
class _QuestionBox extends StatelessWidget {
  const _QuestionBox({
    required this.question,
    required this.controller,
    required this.onAnswer,
  });

  final String question;
  final TextEditingController controller;
  final VoidCallback onAnswer;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return RetroCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.help_outline_rounded),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    question,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              onSubmitted: (_) => onAnswer(),
              decoration: InputDecoration(hintText: l10n.replyHint),
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: onAnswer, child: Text(l10n.reply)),
          ],
        ),
      ),
    );
  }
}

/// Says when answers come from the built-in list only, with a way to fix it.
class _ModelBanner extends ConsumerWidget {
  const _ModelBanner();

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
      padding: const EdgeInsets.only(bottom: 4),
      child: RetroCard(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          // A column, not a row: at large text sizes a side-by-side button
          // squeezes the message into a sliver and pushes the input away.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(message),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ModelsScreen(),
                    ),
                  ),
                  child: Text(l10n.getModel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
