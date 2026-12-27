/// One how-to guide from the data pack, such as "Start composting at home".
///
/// - Contract: immutable; [topics] are lower case and belong to one guide only
///   (`scripts/build_pack.py` checks it).
/// - Change together: `data/guides/guides.json` and `load_guides` in
///   `scripts/build_pack.py` define the shape.
class Guide {
  const Guide({
    required this.id,
    required this.title,
    required this.summary,
    required this.steps,
    required this.avoid,
    required this.questions,
    required this.topics,
    required this.sources,
    required this.checked,
    this.category,
    this.dropoff,
  });

  /// - Fails: throws a [TypeError] or [FormatException] on a malformed guide.
  ///   `checkedPackVersion` then refuses the whole pack.
  factory Guide.fromJson(Map<String, dynamic> json) => Guide(
    id: json['id'] as String,
    title: json['title'] as String,
    summary: json['summary'] as String,
    steps: List<String>.from(json['steps'] as List),
    avoid: List<String>.from(json['avoid'] as List),
    questions: [
      for (final entry in json['questions'] as List)
        (question: entry['q'] as String, answer: entry['a'] as String),
    ],
    topics: List<String>.from(json['topics'] as List),
    sources: [
      for (final source in json['sources'] as List)
        (
          title: source['title'] as String,
          url: _webLink(source['url'] as String),
        ),
    ],
    checked: json['checked'] as String,
    category: json['category'] as String?,
    dropoff: json['dropoff'] as String?,
  );

  final String id;
  final String title;
  final String summary;
  final List<String> steps;
  final List<String> avoid;
  final List<({String question, String answer})> questions;

  /// Words that lead a question or an item to this guide.
  final List<String> topics;
  final List<({String title, Uri url})> sources;

  /// The day the text was last checked against [sources], YYYY-MM-DD.
  final String checked;

  /// The waste category whose answers link here when no topic matches.
  final String? category;

  /// The category to filter Nearby by; null when there is nowhere to go.
  final String? dropoff;

  /// Everything the guide says, as the notes the model answers from.
  String get asNotes => [
    '$title. $summary',
    'Steps: ${steps.join(' ')}',
    if (avoid.isNotEmpty) avoid.join(' '),
    for (final entry in questions) '${entry.question} ${entry.answer}',
  ].join('\n');
}

/// A source link. Only https: a downloaded pack must not be able to open
/// another app through a different scheme.
Uri _webLink(String text) {
  final url = Uri.parse(text);
  if (url.scheme != 'https' || url.host.isEmpty) {
    throw FormatException('a guide source must be an https link', text);
  }
  return url;
}

/// The guides of a decoded data pack, in pack order; [] when it has none.
List<Guide> guidesFromPack(Map<String, dynamic> pack) => [
  for (final guide in pack['guides'] as List? ?? const [])
    Guide.fromJson(guide as Map<String, dynamic>),
];
