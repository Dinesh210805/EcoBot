"""Generate the Dart side of the prompt contract from `schema.py`.

Run:  python scripts/finetune/emit_dart_contract.py

Why generate instead of copy-paste
----------------------------------
The system prompt, the bin table and the JSON schema have to be byte-identical
between the training corpus and the Flutter app. If they drift, the app feeds
the model a prompt it was never trained on, and a 4B model degrades sharply
and silently. The previous fine-tune died of exactly this class of bug.

`schema.py` is the single source of truth. This script emits
`ecobot_app/lib/core/ai/prompt_contract.dart` from it. Re-run it whenever the
prompt changes, and re-run `build_dataset.py` too — a prompt change invalidates
the corpus.
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))

from schema import BIN_TABLE, CONFIDENCES, REPLY_TEMPLATES, SYSTEM_PROMPT  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "ecobot_app" / "lib" / "core" / "ai" / "prompt_contract.dart"


def dart_string(text: str) -> str:
    """Escape a Python string into a Dart raw-safe single-quoted literal."""
    escaped = (
        text.replace("\\", "\\\\")
        .replace("'", "\\'")
        .replace("$", "\\$")
        .replace("\n", "\\n")
    )
    # Wrap for readability: Dart concatenates adjacent string literals.
    chunks, line = [], ""
    for part in escaped.split("\\n"):
        piece = part + "\\n"
        if len(line) + len(piece) > 90 and line:
            chunks.append(line)
            line = piece
        else:
            line += piece
    if line:
        chunks.append(line.removesuffix("\\n"))
    body = "\n    ".join(f"'{chunk}'" for chunk in chunks)
    return body


def main() -> None:
    bins = "\n".join(
        f"    '{cat}': BinSpec('{color}', '{label}'),"
        for cat, (color, label) in BIN_TABLE.items()
    )
    confidences = ", ".join(f"'{c}'" for c in CONFIDENCES)
    templates = "\n".join(
        f"    '{cat}': [\n"
        + "".join(f"      {dart_string(line)},\n" for line in lines)
        + "    ],"
        for cat, lines in REPLY_TEMPLATES.items()
    )

    dart = f"""// GENERATED FILE — DO NOT EDIT BY HAND.
//
// Emitted by scripts/finetune/emit_dart_contract.py from scripts/finetune/schema.py,
// which is also what builds the fine-tuning corpus. Editing this file by hand
// silently desynchronises the app's prompt from the prompt the on-device model
// was trained on, which degrades a 4B model badly and without any error.
//
// To change the prompt:
//   1. edit scripts/finetune/schema.py
//   2. python scripts/finetune/emit_dart_contract.py
//   3. python scripts/finetune/build_dataset.py   (a prompt change invalidates the corpus)
//   4. retrain

import 'dart:convert';

class BinSpec {{
  final String color;
  final String label;
  const BinSpec(this.color, this.label);
}}

class PromptContract {{
  /// Byte-identical to the system turn every training row was built with.
  static const String systemPrompt =
    {dart_string(SYSTEM_PROMPT)};

  /// Canonical category -> (bin colour, bin label). The model is trained to
  /// derive these from the category, and [repair] re-derives them defensively
  /// so a hallucinated colour can never reach the UI.
  static const Map<String, BinSpec> binTable = {{
{bins}
  }};

  static const List<String> confidences = [{confidences}];

  static const String unknownCategory = 'unknown';

  /// Builds the user turn. Must match `schema.build_user_turn` exactly.
  ///
  /// [context] carries on-device RAG hits. The corpus contains rows both with
  /// and without a context block, and rows where the notes are deliberately
  /// irrelevant, so passing retrieved notes here is in-distribution and the
  /// model has been trained to ignore poor retrieval rather than parrot it.
  ///
  /// [earlierItem] is the item discussed just before, for a follow-up like
  /// "and the lid?"; the model uses it only when the new message points back.
  static String buildUserTurn(
    String item, {{
    List<String>? context,
    String? earlierItem,
  }}) {{
    final trimmed = item.trim();
    final earlier = earlierItem?.trim() ?? '';
    final asked = earlier.isEmpty
        ? 'Item: $trimmed'
        : 'Earlier item: $earlier\\nItem: $trimmed';
    // Last, because a small model answers in the language it read last.
    final turn = '$asked\\nAnswer in English.';
    if (context == null || context.isEmpty) {{
      return turn;
    }}
    final notes = <String>[];
    for (var i = 0; i < context.length; i++) {{
      notes.add('${{i + 1}}. ${{context[i].trim()}}');
    }}
    final joined = notes.join('\\n');
    return 'Reference notes:\\n$joined\\n\\n$turn';
  }}

  /// Warm lines per category for answers no model wrote. Mirrors
  /// `schema.REPLY_TEMPLATES`; each names only its own category's bin.
  static const Map<String, List<String>> replyTemplates = {{
{templates}
  }};

  /// FNV-1a, 32 bit, over UTF-8. Mirrors `schema.stable_hash`.
  static int stableHash(String text) {{
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(text)) {{
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }}
    return hash;
  }}

  /// The warm line for [category]; the same [seed] always picks the same one.
  /// With [question] set it asks instead, so it never names a bin before the
  /// answer is known. Mirrors `schema.default_reply`.
  static String fallbackReply(
    String category,
    String seed, {{
    bool question = false,
  }}) {{
    final key = question || !replyTemplates.containsKey(category)
        ? unknownCategory
        : category;
    final lines = replyTemplates[key]!;
    return lines[stableHash(seed.trim().toLowerCase()) % lines.length];
  }}

  /// Whether [text] has letters of an Indian script (Devanagari to Sinhala).
  ///
  /// - Why: rule 10 asks for English, yet a small model still answers a Hindi
  ///   question in Hindi; [repair] drops such text so the user, who may not
  ///   read it, never sees it. Romanized Hinglish is left to the prompt: a
  ///   word list would misfire on English.
  static bool hasIndicScript(String text) => _indicScript.hasMatch(text);

  static final _indicScript = RegExp(r'[\\u0900-\\u0DFF]');

  static String _english(String text) => hasIndicScript(text) ? '' : text;

  /// The turn markers the Gemma 4 template renders, for reference and tests
  /// only. **Never concatenate these into a prompt.**
  ///
  /// Cell 5 of `fine_tuning/ecobot_gemma4_unsloth.ipynb` probes the live
  /// tokenizer template and prints exactly these. They are recorded here so a
  /// base-model or template change shows up as a failing test rather than as
  /// quietly worse answers on the phone.
  static const String turnHead = '<|turn>system\\n';
  static const String turnMid = '<turn|>\\n<|turn>user\\n';
  static const String turnTail = '<turn|>\\n<|turn>model\\n';

  /// What a correctly-prompted turn looks like once the runtime has templated
  /// it. Used by tests to document the target; the app never builds this
  /// string itself.
  static String renderedPrompt(String item, {{List<String>? context}}) =>
      '$turnHead$systemPrompt$turnMid'
      '${{buildUserTurn(item, context: context)}}$turnTail';

  /// Gemma 4 has a real `system` role — it does NOT fold system content into
  /// the first user turn the way Gemma 3 did. The corpus is built with two
  /// separate messages, so the app must deliver them as two separate things.
  ///
  /// On Android/Desktop the LiteRT-LM SDK owns the chat template: it renders
  /// the turn markers itself from the session's system message plus the query
  /// chunk. So the app passes [systemPrompt] to `createChat(systemInstruction:)`
  /// and [buildUserTurn] as the message text — and must NOT hand-build turn
  /// markers, which the SDK would then wrap a second time.
  ///
  /// Verified against flutter_gemma 1.5.2 `_chatFormatModeFor`: for
  /// `ModelFileType.litertlm` off iOS the mode is `raw`, i.e. message text is
  /// passed through untouched and the SDK templates it.
  ///
  /// iOS is the exception — flutter_gemma formats `.litertlm` manually there
  /// with Gemma 3 `<start_of_turn>` markers, which this model was not trained
  /// on. Re-check before shipping an iOS build.

  /// Extracts the first JSON object from raw model output.
  ///
  /// Mirrors `schema.extract_json`. Tolerates markdown fences and leading
  /// prose because a quantised model occasionally emits them even when trained
  /// not to — being strict here would turn a recoverable answer into a failure.
  static Map<String, dynamic>? extractJson(String raw) {{
    var cleaned = raw.trim();
    if (cleaned.startsWith('```json')) {{
      cleaned = cleaned.substring(7);
    }} else if (cleaned.startsWith('```')) {{
      cleaned = cleaned.substring(3);
    }}
    if (cleaned.endsWith('```')) {{
      cleaned = cleaned.substring(0, cleaned.length - 3);
    }}

    final start = cleaned.indexOf('{{');
    final end = cleaned.lastIndexOf('}}');
    if (start < 0 || end <= start) return null;

    try {{
      final decoded = jsonDecode(cleaned.substring(start, end + 1));
      return decoded is Map<String, dynamic> ? decoded : null;
    }} on FormatException {{
      return null;
    }}
  }}

  /// Returns the contract violations in [answer]. Empty means valid.
  static List<String> validate(Map<String, dynamic> answer) {{
    final errors = <String>[];
    final category = answer['category'];
    final spec = binTable[category];
    if (spec == null) return ['category_not_in_enum'];

    // The model no longer writes the bin; a stored answer does, and must be right.
    if (answer.containsKey('bin_color') && answer['bin_color'] != spec.color) {{
      errors.add('bin_color_mismatch');
    }}
    if (answer.containsKey('bin_label') && answer['bin_label'] != spec.label) {{
      errors.add('bin_label_mismatch');
    }}
    if (!confidences.contains(answer['confidence'])) {{
      errors.add('confidence_not_in_enum');
    }}
    if (answer['recyclable'] is! bool) errors.add('recyclable_not_bool');
    if (answer['preparation_steps'] is! List) errors.add('steps_not_list');
    if (answer['confidence'] == 'high' &&
        (answer['clarification_question']?.toString().isNotEmpty ?? false)) {{
      errors.add('high_confidence_with_question');
    }}
    final hasQuestion =
        answer['clarification_question']?.toString().isNotEmpty ?? false;
    if (category == unknownCategory && !hasQuestion) {{
      errors.add('unknown_without_question');
    }}
    if (answer['reply']?.toString().trim().isEmpty ?? true) {{
      errors.add('reply_empty');
    }}
    final quick = answer['quick_replies'];
    if (quick is! List || (quick.isNotEmpty && !hasQuestion)) {{
      errors.add('quick_replies_mismatch');
    }}
    return errors;
  }}

  /// Forces a model answer onto the contract, or returns null if unsalvageable.
  ///
  /// The bin colour and label are always re-derived from the category rather
  /// than trusted. A model that emits `category: hazardous` with `bin_color:
  /// blue` would otherwise send a battery to the recycling bin — the schema is
  /// the last line of defence between a token sampler and a real-world action.
  static Map<String, dynamic>? repair(Map<String, dynamic> answer) {{
    final category = answer['category']?.toString().trim().toLowerCase();
    final spec = binTable[category];
    if (spec == null) return null;

    final confidence = answer['confidence']?.toString().trim().toLowerCase();
    final steps = answer['preparation_steps'];
    final question = answer['clarification_question']?.toString().trim();
    final hasQuestion = question != null && question.isNotEmpty;

    // Rule 5: a confident answer must not also be asking a question. If the
    // model does both, trust the question — it means it was not actually sure.
    final resolvedConfidence = confidences.contains(confidence)
        ? (confidence == 'high' && hasQuestion ? 'medium' : confidence!)
        : 'medium';

    final item = answer['item']?.toString().trim() ?? '';
    // Text not in English becomes the template line, or nothing (rule 10).
    final reply = _english(answer['reply']?.toString().trim() ?? '');
    final quick = answer['quick_replies'];
    final reason = _english(answer['reason']?.toString() ?? '');
    final notes = answer['safety_notes']?.toString();

    return <String, dynamic>{{
      'item': item,
      'category': category,
      'bin_color': spec.color,
      'bin_label': spec.label,
      'recyclable': answer['recyclable'] is bool
          ? answer['recyclable']
          : category == 'dry_waste',
      'confidence': resolvedConfidence,
      'reply': reply.isNotEmpty
          ? reply
          : fallbackReply(
              category!,
              item.isNotEmpty ? item : reason,
              question: hasQuestion,
            ),
      'reason': reason,
      'preparation_steps': steps is List
          ? steps
                .map((s) => s.toString())
                .where((s) => !hasIndicScript(s))
                .toList()
          : <String>[],
      'safety_notes': notes == null || hasIndicScript(notes) ? null : notes,
      'special_facility_required': answer['special_facility_required'] == true,
      'clarification_question': hasQuestion ? question : null,
      'quick_replies': hasQuestion && quick is List
          ? quick.map((q) => q.toString()).take(4).toList()
          : <String>[],
    }};
  }}

  /// The honest answer when nothing could classify the item.
  ///
  /// Deliberately NOT `dry_waste`/blue. The previous cascade defaulted every
  /// failure — offline, no provider, parse error — to the blue recycling bin,
  /// which is how an unidentified battery or medicine bottle ends up in
  /// household recycling. Unknown must look unknown.
  static Map<String, dynamic> unknownAnswer(
    String question, {{
    List<String> quickReplies = const [],
  }}) {{
    final spec = binTable[unknownCategory]!;
    return <String, dynamic>{{
      'item': '',
      'category': unknownCategory,
      'bin_color': spec.color,
      'bin_label': spec.label,
      'recyclable': false,
      'confidence': 'low',
      'reply': fallbackReply(unknownCategory, question, question: true),
      'reason': 'Not enough information to route this item safely.',
      'preparation_steps': const <String>[],
      'safety_notes': null,
      'special_facility_required': false,
      'clarification_question': question,
      'quick_replies': quickReplies,
    }};
  }}
}}
"""
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(dart, encoding="utf-8", newline="\n")

    verify_round_trip(dart)
    format_output()
    # Re-verify after formatting: `dart format` rewraps string concatenations,
    # so parity has to hold against the file that actually ships, not the one
    # we generated a moment ago.
    verify_round_trip(OUT.read_text(encoding="utf-8"))
    print(f"wrote {OUT} ({len(OUT.read_text(encoding='utf-8').splitlines())} lines)")
    print("verified: Dart systemPrompt is byte-identical to schema.SYSTEM_PROMPT")


def format_output() -> None:
    """Run `dart format` on the emitted file.

    The project enforces `dart format --set-exit-if-changed`. If the generator
    emitted unformatted Dart, formatting it would make the file differ from
    generator output and every subsequent regeneration would show a spurious
    diff. Formatting here makes generate-then-format idempotent.
    """
    # `dart` is frequently not on PATH even when Flutter is; `flutter dart`
    # proxies to the bundled SDK, so try both before giving up.
    for command in (["dart", "format"], ["flutter", "dart", "format"]):
        try:
            subprocess.run(
                [*command, str(OUT)],
                check=True,
                capture_output=True,
                text=True,
                shell=sys.platform == "win32",
            )
            return
        except FileNotFoundError:
            continue
        except subprocess.CalledProcessError as error:
            raise SystemExit(
                f"{' '.join(command)} failed:\n{error.stderr}"
            ) from error
    print("note: no Dart formatter found — skipped formatting")


def verify_round_trip(dart: str) -> None:
    """Parse the emitted Dart literal back and assert it equals the source.

    The escaping in `dart_string` is the one place a silent corruption could
    enter — a mangled quote or a dropped newline would change the prompt the
    app sends without changing the prompt the model was trained on, and nothing
    downstream would report an error. Cheap to check, so check it.
    """
    lines = dart.splitlines()
    anchor = next(
        i for i, line in enumerate(lines)
        if line.strip().startswith("static const String systemPrompt =")
    )

    # Scan line by line to the statement terminator. Searching for the next ';'
    # in the raw text does not work: the prompt itself contains a semicolon
    # ("A clean paper cup is dry_waste; one with chai in it ..."), which
    # truncated the literal and produced a false mismatch.
    rebuilt: list[str] = []
    for line in lines[anchor + 1:]:
        stripped = line.strip()
        terminal = stripped.endswith("';")
        if terminal:
            stripped = stripped[:-1]
        if stripped.startswith("'") and stripped.endswith("'"):
            rebuilt.append(stripped[1:-1])
        if terminal:
            break

    decoded = (
        "".join(rebuilt)
        .replace("\\n", "\n")
        .replace("\\$", "$")
        .replace("\\'", "'")
        .replace("\\\\", "\\")
    )
    if decoded != SYSTEM_PROMPT:
        for index, (a, b) in enumerate(zip(decoded, SYSTEM_PROMPT)):
            if a != b:
                raise SystemExit(
                    f"FATAL: Dart/Python prompt drift at char {index}: "
                    f"{a!r} != {b!r}\n  ...{decoded[max(0, index - 40):index + 20]!r}"
                )
        raise SystemExit(
            f"FATAL: prompt length differs — Dart {len(decoded)}, "
            f"Python {len(SYSTEM_PROMPT)}"
        )


if __name__ == "__main__":
    main()
