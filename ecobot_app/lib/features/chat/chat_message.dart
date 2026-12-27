import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/guides/guide.dart';
import 'package:ecobot_app/core/services/classification_service.dart';

/// One message in the chat thread.
///
/// - Contract: immutable. The thread is a list the chat screen replaces,
///   never edits; it lives only while the screen does (a fresh chat each
///   launch; History keeps the answers).
sealed class ChatMessage {
  const ChatMessage();
}

/// What the person typed or tapped.
final class UserText extends ChatMessage {
  const UserText(this.text);
  final String text;
}

/// A photo the person sent, shown as a small picture.
final class UserPhoto extends ChatMessage {
  const UserPhoto(this.path);
  final String path;
}

/// EcoBot's answer to [item] after [replies] to its questions.
///
/// [earlierItem] is what the answer was a follow-up to, if anything.
/// A [provisional] answer is the model's bin while it is still writing; the
/// finished answer replaces it.
final class BotAnswer extends ChatMessage {
  const BotAnswer({
    required this.result,
    required this.item,
    this.replies = const [],
    this.earlierItem,
    this.provisional = false,
  });

  final ClassificationResult result;
  final String item;
  final List<String> replies;
  final String? earlierItem;
  final bool provisional;

  /// True when the answer is a question the next message should reply to.
  bool get asks =>
      (result.classification.clarificationQuestion?.isNotEmpty ?? false) &&
      replies.length < ClassificationService.maxReplies;
}

/// EcoBot's answer to a how-to question, from [guide].
///
/// - Contract: [text] is the model's checked answer; null shows the guide's
///   own summary and steps instead (no model, or no usable answer).
final class BotGuide extends ChatMessage {
  const BotGuide(this.guide, {this.text, this.run});

  final Guide guide;
  final String? text;

  /// Set once the model has finished; null while it writes, or without it.
  final InferenceRun? run;
}

/// What a [BotNote] is for; decides what its chips do.
enum NoteKind { greeting, smallTalk, photoConfirm, photoUnknown, failed }

/// A line from EcoBot that is not an answer: the greeting, small talk, a photo
/// check, or "something went wrong". [chips] are tap-able; [photoName] is the name read
/// from a photo, for [NoteKind.photoConfirm].
final class BotNote extends ChatMessage {
  const BotNote(
    this.kind,
    this.text, {
    this.chips = const [],
    this.photoName,
    this.run,
  });

  final NoteKind kind;
  final String text;
  final List<String> chips;
  final String? photoName;

  /// The model's run behind [NoteKind.smallTalk].
  final InferenceRun? run;
}

/// [reply] without [question] in it, so a bubble that shows the question on
/// its own line doesn't say it twice.
///
/// Example: ("Hi! What are you throwing away?", "What are you throwing
/// away?") gives "Hi!". A reply that is only the question gives "".
String replyWithoutQuestion(String reply, String? question) {
  if (question == null || question.isEmpty) return reply;
  final at = reply.indexOf(question);
  if (at < 0) return reply;
  return (reply.substring(0, at) + reply.substring(at + question.length))
      .trim();
}

/// What to ask `ClassificationService.classify` for after [text].
typedef ChatTurn = ({String item, List<String> replies, String? earlierItem});

/// Reads [text] against the [thread] so far (oldest first).
///
/// - After a question, [text] answers it: same item, one more reply.
/// - Otherwise [text] is a new item, and the last real answer's item rides
///   along as `earlierItem`, so "and the lid?" can be understood.
ChatTurn planTurn(List<ChatMessage> thread, String text) {
  final last = _lastAnswer(thread);
  if (last != null && last.asks) {
    return (
      item: last.item,
      replies: [...last.replies, text],
      earlierItem: last.earlierItem,
    );
  }
  final answered = last?.result.classification;
  final earlier =
      answered == null || answered.category == PromptContract.unknownCategory
      ? null
      : answered.itemName;
  return (item: text, replies: const <String>[], earlierItem: earlier);
}

/// The last bot answer, unless a note came after it (a note starts afresh).
BotAnswer? _lastAnswer(List<ChatMessage> thread) {
  for (final message in thread.reversed) {
    switch (message) {
      case BotAnswer():
        return message;
      case BotNote() || BotGuide():
        return null;
      case UserText() || UserPhoto():
        continue;
    }
  }
  return null;
}

/// The guide EcoBot spoke about last, if nothing else came after it.
Guide? currentGuide(List<ChatMessage> thread) {
  final last = thread.reversed
      .where((message) => message is! UserText && message is! UserPhoto)
      .firstOrNull;
  return last is BotGuide ? last.guide : null;
}

/// Whether the next message answers a question EcoBot asked.
bool awaitsReply(List<ChatMessage> thread) =>
    _lastAnswer(thread)?.asks ?? false;
