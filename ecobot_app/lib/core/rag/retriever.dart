import 'dart:convert';

/// Reads the passage texts out of the bundled data pack.
///
/// - Contract: returns the `text` of each entry in the pack's `documents`, in
///   pack order. The order is what `scripts/eval/retrieval_eval.py` scores.
/// - Fails: throws a [TypeError] or [FormatException] on a malformed pack. The
///   pack is validated by `scripts/build_pack.py` before it ships.
/// - Reads: nothing; takes the JSON string already loaded for `PackLoader`.
List<String> passagesFromPack(String packJson) {
  final pack = jsonDecode(packJson) as Map<String, dynamic>;
  final documents = pack['documents'] as List<dynamic>;
  return [
    for (final document in documents)
      (document as Map<String, dynamic>)['text'] as String,
  ];
}
