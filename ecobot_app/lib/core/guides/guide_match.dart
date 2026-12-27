import 'package:ecobot_app/core/guides/guide.dart';

/// The guide that answers [message], or null when it is not a how-to question.
///
/// - Contract: pure, and decided by the pack's topics, never by the model, so
///   the same words always take the same path. A question about where an item
///   goes ("which bin", "how do I dispose of…") returns null: that is
///   `ClassificationService`'s job. `guide_match_test.dart` checks that no
///   item of the test set is taken away from it.
/// - [current] is the guide just discussed; a question naming no other topic
///   ("how long does it take?") stays with it.
/// - An accident ("my kid broke a thermometer") counts as a question when it
///   names a topic: the person needs the clean-up steps before the bin.
Guide? guideForQuestion(String message, List<Guide> guides, {Guide? current}) {
  final text = _plain(message);
  final isQuestion = _question.hasMatch(text);
  if (!isQuestion && !_accident.hasMatch(text)) return null;
  // "What goes in the black bin?" asks about the bin, not about an item.
  if (!text.startsWith('what goes in') && _asksForBin.hasMatch(text)) {
    return null;
  }
  return _byTopic(text, guides) ?? (isQuestion ? current : null);
}

/// The guide to offer under an answer: by the item's name, else by its bin.
Guide? guideForItem(String itemName, String category, List<Guide> guides) =>
    _byTopic(_plain(itemName), guides) ??
    guides.where((guide) => guide.category == category).firstOrNull;

final _question = RegExp(
  r'^((so|and|but|ok|okay|hi|hello|please) )*'
  r'(how|why|what is|what are|what does|what do i do|what should i do|'
  r'what can i|what if|what goes|what happens|when|can|could|should|do|does|'
  r'explain|tell me|teach me|help me|tips|guide)\b'
  r'|^(is|are) .*\b(safe|dangerous|harmful|bad|banned|allowed|legal|ok|okay|'
  r'necessary|compulsory|mandatory)\b',
);

/// Something just happened. "Broken" is left out: "broken laptop" names an item.
final _accident = RegExp(
  r'\b(broke|shattered|spilled|spilt|exploded|burst|leaked|'
  r'(toot|tut|phoot|phut) gay[ai])\b',
);

final _asksForBin = RegExp(
  r'\b(which|what) (colou?r )?(bin|dustbin|category)\b'
  r'|\bwhere\b'
  r'|\b(dispose|disposing|disposal|throw|throwing|discard|recycle|recyclable|'
  r'get rid|classify)\b'
  r'|\b(put|keep|go|goes|belong|belongs)\b.*\b(bin|dustbin)\b',
);

/// The guide with the longest topic in [text]. On a tie the later guide wins,
/// so a special guide ("Fix compost problems") follows its general one.
Guide? _byTopic(String text, List<Guide> guides) {
  Guide? best;
  var bestLength = 0;
  for (final guide in guides) {
    for (final topic in guide.topics) {
      final plain = _plain(topic);
      if (plain.length >= bestLength && ' $text '.contains(' $plain ')) {
        best = guide;
        bestLength = plain.length;
      }
    }
  }
  return best;
}

/// Lower case, with every run of other characters turned into one space.
String _plain(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
