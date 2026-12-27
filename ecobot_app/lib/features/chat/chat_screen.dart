import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/ai/small_talk.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/guides/guide.dart';
import 'package:ecobot_app/core/guides/guide_match.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/features/chat/chat_bubbles.dart';
import 'package:ecobot_app/features/chat/chat_message.dart';
import 'package:ecobot_app/features/engine/engine_strip.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

/// The home tab: a chat with EcoBot about what you are throwing away.
///
/// - Contract: a how-to question with a guide ([guideForQuestion]) is answered
///   from that guide. Every other answer comes from `ClassificationService.classify`,
///   through [planTurn] (reply to a question, or a new item with the last
///   item as `earlierItem`). An answer with a real category is saved to
///   History; questions, notes and small talk are not. A fresh chat starts
///   with each launch.
/// - Reads/Writes: `history` through `HistoryService`; `corrections` through
///   `ClassificationService.correct`.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, this.onFindDropOff});

  /// Called with the category when the user asks for a drop-off point.
  final void Function(String category)? onFindDropOff;

  /// Real messages to tap after the greeting; each is answered at once.
  static const starters = [
    'Old phone charger',
    'Banana peel',
    'How do I start composting?',
  ];

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();

  /// On the newest message, to scroll to it.
  final _newest = GlobalKey();
  List<ChatMessage> _thread = const [];
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_thread.isEmpty) {
      _thread = [
        BotNote(
          NoteKind.greeting,
          AppLocalizations.of(context).chatGreeting,
          chips: ChatScreen.starters,
        ),
      ];
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _add(ChatMessage message) => _replace(null, message);

  /// Puts [next] where [old] is, or at the end when [old] is null or gone.
  void _replace(ChatMessage? old, ChatMessage next) {
    if (!mounted) return;
    final at = old == null ? -1 : _thread.indexWhere((m) => identical(m, old));
    setState(
      () => _thread = at < 0
          ? [..._thread, next]
          : [..._thread.take(at), next, ..._thread.skip(at + 1)],
    );
  }

  /// Ends the turn and shows the answer from its top, where the bin is.
  ///
  /// - Why: the list rests at its bottom, so an answer taller than the screen
  ///   would open on its last lines.
  void _finish() {
    if (!mounted) return;
    setState(() => _busy = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final newest = _newest.currentContext;
      if (newest == null) return;
      // The list is reversed, so 1 is the top of the screen.
      Scrollable.ensureVisible(newest, alignment: 1);
    });
  }

  /// Sends [text] as the person's message and adds EcoBot's answer.
  ///
  /// - Fails: an exception from the service adds a "try again" note, never a
  ///   bin.
  Future<void> _send(String text, {String inputKind = 'text'}) async {
    final message = text.trim();
    if (message.isEmpty || _busy) return;
    final replying = awaitsReply(_thread);
    final talk = !replying && isSmallTalk(message);
    final guide = replying || talk
        ? null
        : guideForQuestion(
            message,
            ref.read(guidesProvider),
            current: currentGuide(_thread),
          );
    final turn = planTurn(_thread, message);
    _input.clear();
    // An open keyboard leaves room for the steps but hides the bin above them.
    FocusManager.instance.primaryFocus?.unfocus();
    _add(UserText(message));
    if (talk) return _chat(message);
    if (guide != null) return _explain(message, guide);
    await _answer(
      (onEarly) => ref
          .read(classificationServiceProvider)
          .classify(
            turn.item,
            replies: turn.replies,
            earlierItem: turn.earlierItem,
            onEarly: onEarly,
          ),
      item: turn.item,
      replies: turn.replies,
      earlierItem: turn.earlierItem,
      inputKind: inputKind,
    );
  }

  /// Answers a how-to question from [guide], word by word as the model writes.
  ///
  /// - Fails: without a usable model answer the guide's own words are shown.
  Future<void> _explain(String question, Guide guide) async {
    setState(() => _busy = true);
    BotGuide? shown;
    InferenceRun? run;
    void show(String? text) {
      final next = BotGuide(guide, text: text, run: run);
      _replace(shown, next);
      shown = next;
    }

    try {
      final text = await ref
          .read(guideChatProvider)
          .answer(question, guide, onText: show, onRun: (r) => run = r);
      show(text);
    } on Exception catch (error) {
      debugPrint('[ChatScreen] guide answer failed: $error');
      show(null);
    } finally {
      _finish();
    }
  }

  /// Answers a greeting or a question about EcoBot in the model's words.
  ///
  /// - Fails: without a usable model answer, a fixed line.
  Future<void> _chat(String message) async {
    final fallback = AppLocalizations.of(context).smallTalkFallback;
    setState(() => _busy = true);
    BotNote? shown;
    InferenceRun? run;
    void show(String text) {
      final next = BotNote(NoteKind.smallTalk, text, run: run);
      _replace(shown, next);
      shown = next;
    }

    try {
      final text = await ref
          .read(smallTalkProvider)
          .answer(message, onText: show, onRun: (r) => run = r);
      show(text ?? fallback);
    } on Exception catch (error) {
      debugPrint('[ChatScreen] small talk failed: $error');
      show(fallback);
    } finally {
      _finish();
    }
  }

  /// Adds EcoBot's answer: an early bin while the model writes, if it gives
  /// one, then the finished answer in its place.
  Future<void> _answer(
    Future<ClassificationResult> Function(
      void Function(ClassificationResult early) onEarly,
    )
    classify, {
    required String item,
    required List<String> replies,
    required String? earlierItem,
    required String inputKind,
  }) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    BotAnswer? early;
    var answered = false;
    BotAnswer answerFor(
      ClassificationResult result, {
      bool provisional = false,
    }) => BotAnswer(
      result: result,
      item: item,
      replies: replies,
      earlierItem: earlierItem,
      provisional: provisional,
    );
    try {
      final result = await classify((result) {
        final next = answerFor(result, provisional: true);
        _replace(early, next);
        early = next;
      });
      _replace(early, answerFor(result));
      answered = true;
      if (result.classification.category != PromptContract.unknownCategory) {
        await ref
            .read(historyServiceProvider)
            .saveClassification(result, inputKind: inputKind);
      }
    } on Exception catch (error) {
      debugPrint('[ChatScreen] classification failed: $error');
      _replace(early, BotNote(NoteKind.failed, l10n.classifyFailed));
      answered = true;
    } finally {
      // Whatever went wrong, an unfinished card must not stay as the answer.
      if (!answered && early != null) {
        _replace(early, BotNote(NoteKind.failed, l10n.classifyFailed));
      }
      _finish();
    }
  }

  /// Shows the photo, then asks the person to confirm the name read from it.
  Future<void> _sendPhoto() async {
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
    _add(UserPhoto(picked.path));
    setState(() => _busy = true);
    String? name;
    try {
      name = await ref
          .read(classificationServiceProvider)
          .namePhoto(File(picked.path));
    } on Exception catch (error) {
      debugPrint('[ChatScreen] photo naming failed: $error');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _add(
      name == null
          ? BotNote(NoteKind.photoUnknown, l10n.photoUnknown)
          : BotNote(
              NoteKind.photoConfirm,
              l10n.chatPhotoConfirm(name),
              chips: [l10n.chatYes, l10n.chatNotIt],
              photoName: name,
            ),
    );
  }

  /// A tapped chip: an answer to EcoBot's question, a starter, or a photo
  /// check ("Yes" sends the photo's name; anything else asks them to type).
  void _onChip(ChatMessage source, String chip) {
    final l10n = AppLocalizations.of(context);
    if (source is BotNote && source.kind == NoteKind.photoConfirm) {
      final name = source.photoName;
      if (chip == l10n.chatYes && name != null) {
        _send(name, inputKind: 'photo');
      } else {
        _add(UserText(chip));
        _add(BotNote(NoteKind.photoUnknown, l10n.chatTypeIt));
      }
      return;
    }
    _send(chip);
  }

  /// Stores the person's bin for [answer]; a saved one is answered again.
  Future<CorrectionOutcome> _correct(BotAnswer answer, String category) async {
    final service = ref.read(classificationServiceProvider);
    final item = answer.result.classification.itemName;
    final outcome = await service.correct(item, category);
    if (outcome is CorrectionSaved) {
      await _answer(
        (onEarly) => service.classify(item, onEarly: onEarly),
        item: item,
        replies: const [],
        earlierItem: null,
        inputKind: 'text',
      );
    }
    return outcome;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final guides = ref.watch(guidesProvider);
    final newestFirst = _thread.reversed.toList();
    return Column(
      children: [
        const EngineStrip(),
        Expanded(
          // Reversed, so the newest message sits at the bottom and the list
          // follows it as the chat grows.
          child: ListView(
            reverse: true,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            children: [
              if (_busy) const ThinkingBubble(),
              for (final (index, message) in newestFirst.indexed)
                MessageView(
                  key: index == 0 ? _newest : null,
                  message: message,
                  latest: index == 0 && !_busy,
                  onChip: (chip) => _onChip(message, chip),
                  // A provisional card can't be corrected: its answer is not
                  // finished, and the finished one replaces it.
                  onCorrect: message is BotAnswer && !message.provisional
                      ? (category) => _correct(message, category)
                      : null,
                  onFindDropOff: widget.onFindDropOff,
                  guides: guides,
                ),
            ],
          ),
        ),
        InputBar(
          controller: _input,
          enabled: !_busy,
          hint: l10n.scanHint,
          onSend: () => _send(_input.text),
          onPhoto: _sendPhoto,
        ),
      ],
    );
  }
}
