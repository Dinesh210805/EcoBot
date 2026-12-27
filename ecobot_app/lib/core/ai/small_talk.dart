import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/ai/safety_guard.dart';

/// Whether [message] is only a greeting, thanks, or a question about EcoBot.
///
/// - Contract: the whole message must match, so "hi, where does a battery
///   go" is still an item. Anything the safety guard knows is never small
///   talk. `small_talk_test.dart` checks the test set against it.
bool isSmallTalk(String message) {
  final text = message
      .toLowerCase()
      .replaceAll(RegExp(r"[^a-z' ]+"), ' ')
      .replaceAll(RegExp(' +'), ' ')
      .trim();
  if (!_smallTalk.hasMatch(text)) return false;
  return SafetyGuard.detect(message) == null;
}

const _hello =
    r'(hi+|hello+|hey+|hai|yo|vanakkam|namaste|namaskaram|'
    r'good (morning|afternoon|evening|night))';
const _thanks =
    r'(thanks?( you)?( so much| a lot| very much)?|thank u|thx|ok(ay)?|cool|'
    r'nice|great|super|bye+|good ?bye|see you)';
const _about =
    r"(how (are|r) (you|u)( doing)?|(who|what) (are|r) (you|u)|"
    r"what('s| is) your name|(what|which) (ai |llm )?model (are|r) (you|u)"
    r'( using)?|what can (you|u) do|how can (you|u) help( me)?|'
    r'(introduce|tell me about) (yourself|urself)|are (you|u) (an? )?'
    r'(ai|bot|robot|human)|(do|are) (you|u) (work(ing)? )?offline)';
final _smallTalk = RegExp(
  '^(($_hello|$_thanks)( (there|ecobot|bro|friend|buddy|dude))?|$_about)'
  '( (and )?($_hello|$_thanks|$_about|ecobot|bro))*\$',
);

/// Answers small talk in the on-device model's words.
///
/// - Contract: null when there is no usable answer; the chat then says its
///   fixed line.
/// - Why its own prompt: the sorting prompt is hundreds of tokens the model
///   would read just to say hello.
class SmallTalk {
  const SmallTalk(this._gemma);

  final GemmaService _gemma;

  static const _maxTokens = 80;

  static const systemPrompt =
      'You are EcoBot, a friendly waste helper for homes in India. You run on '
      "the phone itself, with Google's Gemma 4 model, and work offline. You "
      'tell people which bin an item goes in, answer how-to questions such as '
      'how to start composting, and list places that take waste. Reply in one '
      'or two short sentences of simple English. Do not name a bin colour.';

  Future<String?> answer(
    String message, {
    void Function(String soFar)? onText,
    void Function(InferenceRun run)? onRun,
  }) async {
    final written = await _gemma.explain(
      kind: RunKind.chat,
      systemPrompt: systemPrompt,
      prompt: message.trim(),
      maxOutputTokens: _maxTokens,
      onText: onText,
      onRun: onRun,
    );
    final text = written?.text.replaceAll(RegExp(r'[*#`]+'), '').trim() ?? '';
    return text.isEmpty || PromptContract.hasIndicScript(text) ? null : text;
  }
}
