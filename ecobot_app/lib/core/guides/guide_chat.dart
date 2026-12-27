import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/ai/safety_guard.dart';
import 'package:ecobot_app/core/guides/guide.dart';

/// Answers a how-to question from one guide, in the on-device model's words.
///
/// - Contract: [answer] returns null when there is no usable answer (no model,
///   an error, nothing written in time, or text [checkedAnswer] refuses). The
///   chat then shows the guide's own words, so a question that has a guide is
///   always answered. Nothing leaves the phone.
class GuideChat {
  const GuideChat(this._gemma);

  final GemmaService _gemma;

  static const systemPrompt =
      'You are EcoBot, a friendly waste helper for homes in India. Answer the '
      'question using only the guide you are given. Write 2 to 4 short '
      'sentences in simple English, as if talking to a neighbour. No lists, no '
      'headings, no markdown. Never invent a number, a law or a place. If the '
      'guide does not answer the question, say so and suggest asking the '
      'local body.';

  /// [onText] hears the checked answer so far, while it is written.
  Future<String?> answer(
    String question,
    Guide guide, {
    void Function(String soFar)? onText,
  }) async {
    final written = await _gemma.explain(
      systemPrompt: systemPrompt,
      prompt: 'Guide:\n${guide.asNotes}\n\nQuestion: ${question.trim()}',
      onText: onText == null
          ? null
          : (soFar) {
              final checked = checkedAnswer(question, soFar, guide);
              if (checked != null) onText(checked);
            },
    );
    if (written == null) return null;
    final text = written.finished ? written.text : wholeSentences(written.text);
    return checkedAnswer(question, text, guide);
  }
}

final _binColour = RegExp(
  r'\b(green|blue|red|black|gr[ea]y)\b(?:\W+\w+){0,2}?\W+(?:dust)?bin\b',
  caseSensitive: false,
);

/// [text] without markdown marks, or null when it must not be shown.
///
/// - Contract: refuses empty text, Indian script (replies are in English), a
///   bin colour the guide never names, and the everyday green or blue bin in
///   an answer about something the safety guard calls dangerous.
String? checkedAnswer(String question, String text, Guide guide) {
  final plain = text.replaceAll(RegExp(r'[*#`]+'), '').trim();
  if (plain.isEmpty || PromptContract.hasIndicScript(plain)) return null;
  final allowed = _binColours(guide.asNotes);
  final named = _binColours(plain);
  if (named.any((colour) => !allowed.contains(colour))) return null;
  final everyday = named.contains('green') || named.contains('blue');
  if (everyday && SafetyGuard.detect(question) != null) return null;
  return plain;
}

Set<String> _binColours(String text) => {
  for (final match in _binColour.allMatches(text))
    match.group(1)!.toLowerCase(),
};

/// [text] up to its last finished sentence; '' when there is none.
String wholeSentences(String text) {
  final end = text.lastIndexOf(RegExp(r'[.!?](?=\s|$)'));
  return end < 0 ? '' : text.substring(0, end + 1).trim();
}
