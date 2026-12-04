/// The prompt that asks Gemma to name the item in a photo, and the parser
/// that turns its reply into a name the user can confirm.
///
/// - Contract: [itemNameFromReply] returns a short lowercase name, or null
///   when the reply is not a usable name. Null means "ask the user to type
///   it", never a guess.
/// - Change together: `GemmaService.describe` sends [photoNamePrompt].
library;

/// User-turn text sent with the photo. No system turn: the classification
/// system prompt demands JSON, and here the answer is a plain name.
const String photoNamePrompt =
    'What is the main item in this photo that someone wants to throw away? '
    'Reply with its everyday name in 2 to 6 words, for example '
    '"plastic water bottle" or "used AA battery". Reply with the name only. '
    'If you cannot tell, reply "unknown".';

const int _maxWords = 6;
const int _maxChars = 60;

final RegExp _edgeJunk = RegExp(r'''^[\s"'`*\-•.:]+|[\s"'`*.!?:,]+$''');
final RegExp _article = RegExp(r'^(a|an|the)\s+');
final RegExp _spaces = RegExp(r'\s+');

/// The item name in [reply], cleaned, or null if there is none.
String? itemNameFromReply(String reply) {
  final line = reply
      .split('\n')
      .map((part) => part.trim())
      .firstWhere((part) => part.isNotEmpty, orElse: () => '');
  final name = line
      .replaceAll(_edgeJunk, '')
      .toLowerCase()
      .replaceFirst(_article, '')
      .replaceAll(_spaces, ' ')
      .trim();
  if (name.isEmpty || name == 'unknown') return null;
  if (name.length > _maxChars) return null;
  if (name.split(' ').length > _maxWords) return null;
  return name;
}
