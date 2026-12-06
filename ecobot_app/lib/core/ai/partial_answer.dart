import 'package:ecobot_app/core/ai/prompt_contract.dart';

/// What the model has written so far of its one JSON answer, read while it is
/// still being generated.
///
/// - Contract: [parse] never throws and never repairs. It reads only the first
///   top-level object and ignores anything after it (a stop marker the plugin
///   leaves in on Android). Top-level strings, `true`/`false`/`null` and
///   numbers appear in [fields] once their value is closed; lists and nested
///   objects are skipped. The one value still being written, if it is a
///   string, is in [openKey]/[openValue].
/// - Why our own parser: `dart:convert` rejects an unfinished document, and
///   `flutter_gemma`'s `FunctionCallParser` only detects where a call starts.
class PartialAnswer {
  const PartialAnswer._(this.fields, this.openKey, this.openValue);

  /// Closed top-level scalar values, by key.
  final Map<String, Object?> fields;

  /// The key whose string value is still open, if any.
  final String? openKey;

  /// The open string's text so far, unescaped; only whole characters.
  final String? openValue;

  String? get item => _string('item');
  String? get category => _string('category');
  String? get confidence => _string('confidence');

  /// The reply as far as the model has written it.
  String? get replySoFar =>
      _string('reply') ?? (openKey == 'reply' ? openValue : null);

  bool get replyClosed => _string('reply') != null;

  String? _string(String key) {
    final value = fields[key];
    return value is String ? value : null;
  }

  /// The answer to stand by if generation stops here, or null when it can't
  /// be decided yet.
  ///
  /// - Contract: non-null only when the category is closed, in the bin table
  ///   and not `unknown`, and the model is either sure (`confidence: high`)
  ///   or has finished asking its question. An unfinished reply is dropped
  ///   and `PromptContract.repair` writes its template line for the bin, so
  ///   half a sentence is never shown as the model's words.
  Map<String, dynamic>? toAnswer() {
    final category = this.category;
    if (category == null || category == PromptContract.unknownCategory) {
      return null;
    }
    final question = _string('clarification_question')?.trim() ?? '';
    if (confidence != 'high' && question.isEmpty) return null;
    return PromptContract.repair({
      // Written after the steps, so a cut-off answer often lacks it; a
      // hazard still needs its drop-off point.
      'special_facility_required':
          category == 'hazardous' || category == 'e_waste',
      ...fields,
      'reply': replyClosed ? replySoFar : '',
    });
  }

  /// Reads the JSON prefix [text]; see the class contract.
  static PartialAnswer parse(String text) {
    final fields = <String, Object?>{};
    var i = text.indexOf('{');
    if (i < 0) return PartialAnswer._(fields, null, null);
    i++;
    while (true) {
      i = _skipSeparators(text, i);
      if (i >= text.length || text[i] != '"') break; // end, `}` or junk
      final key = _readString(text, i);
      if (!key.closed) break;
      i = _skipSeparators(text, key.end, colon: true);
      if (i >= text.length) break;
      final start = text[i];
      if (start == '"') {
        final value = _readString(text, i);
        if (!value.closed) {
          return PartialAnswer._(fields, key.value, value.value);
        }
        fields[key.value] = value.value;
        i = value.end;
      } else if (start == '[' || start == '{') {
        final end = _skipNested(text, i);
        if (end == null) break;
        i = end;
      } else {
        final end = text.indexOf(RegExp(r'[,}\s]'), i);
        if (end < 0) break; // the literal may still be growing
        fields[key.value] = _literal(text.substring(i, end));
        i = end;
      }
    }
    return PartialAnswer._(fields, null, null);
  }

  /// Skips whitespace and commas, and a colon when [colon] is set.
  static int _skipSeparators(String text, int i, {bool colon = false}) {
    while (i < text.length) {
      final c = text[i];
      final skip = c == ',' || c.trim().isEmpty || (colon && c == ':');
      if (!skip) break;
      i++;
    }
    return i;
  }

  static Object? _literal(String literal) => switch (literal) {
    'true' => true,
    'false' => false,
    'null' => null,
    _ => num.tryParse(literal),
  };

  /// Reads the string starting at the quote at [start]. When it is not
  /// closed yet, [value] holds the whole characters read so far.
  static ({String value, int end, bool closed}) _readString(
    String text,
    int start,
  ) {
    final out = StringBuffer();
    var i = start + 1;
    while (i < text.length) {
      final c = text[i];
      if (c == '"') return (value: out.toString(), end: i + 1, closed: true);
      if (c != r'\') {
        out.write(c);
        i++;
        continue;
      }
      final escaped = _escape(text, i);
      if (escaped == null) break; // cut in half
      out.write(escaped.text);
      i = escaped.end;
    }
    return (value: _wholeCharacters(out.toString()), end: i, closed: false);
  }

  /// The escape at the backslash at [i], or null if it is not complete yet.
  static ({String text, int end})? _escape(String text, int i) {
    if (i + 1 >= text.length) return null;
    final kind = text[i + 1];
    if (kind == 'u') {
      if (i + 6 > text.length) return null;
      final hex = text.substring(i + 2, i + 6);
      // tryParse alone accepts a sign ("-001"), and fromCharCode throws on it.
      if (!_hex4.hasMatch(hex)) return null;
      return (text: String.fromCharCode(int.parse(hex, radix: 16)), end: i + 6);
    }
    final plain = switch (kind) {
      'n' => '\n',
      't' => '\t',
      'r' => '\r',
      'b' => '\b',
      'f' => '\f',
      _ => kind, // \" \\ \/
    };
    return (text: plain, end: i + 2);
  }

  static final _hex4 = RegExp(r'^[0-9a-fA-F]{4}$');

  /// [text] without a trailing lone high surrogate (half an emoji).
  static String _wholeCharacters(String text) {
    if (text.isEmpty) return text;
    final last = text.codeUnitAt(text.length - 1);
    final isHighSurrogate = last >= 0xD800 && last <= 0xDBFF;
    return isHighSurrogate ? text.substring(0, text.length - 1) : text;
  }

  /// The index after the list or object opening at [start], or null if it
  /// is not closed yet. Strings inside are skipped whole.
  static int? _skipNested(String text, int start) {
    var depth = 0;
    var i = start;
    while (i < text.length) {
      final c = text[i];
      if (c == '"') {
        final string = _readString(text, i);
        if (!string.closed) return null;
        i = string.end;
        continue;
      }
      if (c == '[' || c == '{') depth++;
      if (c == ']' || c == '}') depth--;
      i++;
      if (depth == 0) return i;
    }
    return null;
  }
}
