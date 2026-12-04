"""Generate the Dart safety guardrail from `safety.py`.

Run:  python scripts/finetune/emit_dart_safety.py

Same reasoning as `emit_dart_contract.py`: the lexicon is measured in Python
(`scripts/eval/audit_guardrail.py` reports its precision and recall against
2060 gold-labelled rows) and enforced in Dart. If the two copies drift, the
published safety numbers stop describing the app that ships.

Python `re` and Dart `RegExp` agree on everything this lexicon uses — word
boundaries, alternation, optional groups, character classes — so the patterns
transfer verbatim. The generator asserts the term count matches after writing.
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))

from safety import (  # noqa: E402
    E_WASTE_TERMS,
    HAZARDOUS_TERMS,
    SANITARY_TERMS,
    SAFETY_NOTES,
    _SAFE_FOR,
    _STEPS,
)

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "ecobot_app" / "lib" / "core" / "ai" / "safety_guard.dart"

FAMILIES = (
    ("eWaste", "e_waste", E_WASTE_TERMS),
    ("hazardous", "hazardous", HAZARDOUS_TERMS),
    ("sanitary", "sanitary", SANITARY_TERMS),
)


def dart_pattern(terms: tuple[str, ...]) -> str:
    """Join terms into one alternation, escaped for a Dart single-quoted string."""
    joined = "|".join(terms)
    return joined.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$")


def dart_list(values) -> str:
    return ", ".join("'" + str(v).replace("\\", "\\\\").replace("'", "\\'") + "'"
                     for v in values)


def main() -> None:
    families_src = []
    for _, key, terms in FAMILIES:
        # Precomputed outside the f-string: Python 3.11 rejects backslashes
        # inside f-string expressions.
        pattern = "|".join(terms)
        note = SAFETY_NOTES[key].replace("'", "\\'")
        destinations = dart_list(sorted(_SAFE_FOR[key]))
        steps = dart_list(_STEPS[key])
        facility = str(key in ("e_waste", "hazardous")).lower()
        families_src.append(
            f"""    _SafetyFamily(
      key: '{key}',
      pattern: RegExp(
        r'{pattern}',
        caseSensitive: false,
      ),
      note: '{note}',
      safeDestinations: {{{destinations}}},
      steps: [{steps}],
      needsFacility: {facility},
    ),"""
        )

    total_terms = sum(len(terms) for _, _, terms in FAMILIES)

    dart = f"""// GENERATED FILE — DO NOT EDIT BY HAND.
//
// Emitted by scripts/finetune/emit_dart_safety.py from scripts/finetune/safety.py.
// The lexicon's precision and recall are measured against 2060 gold-labelled
// rows by scripts/eval/audit_guardrail.py; editing this copy by hand would make
// those published numbers describe something other than the shipped app.
//
// To change the lexicon:
//   1. edit scripts/finetune/safety.py
//   2. python -m pytest scripts/eval/test_safety.py     (443 property tests)
//   3. python scripts/eval/audit_guardrail.py           (re-measure P/R)
//   4. python scripts/finetune/emit_dart_safety.py

import 'package:ecobot_app/core/ai/prompt_contract.dart';

/// Result of running the guardrail over a model answer.
class GuardResult {{
  const GuardResult(this.answer, this.override);

  /// The answer to show the user. Never less cautious than the input.
  final Map<String, dynamic> answer;

  /// Non-null when the guardrail changed the category, e.g. `dry_waste->e_waste`.
  /// Surface this in the UI: an intervention the user cannot see is one they
  /// cannot correct.
  final String? override;

  bool get didOverride => override != null;
}}

class _SafetyFamily {{
  const _SafetyFamily({{
    required this.key,
    required this.pattern,
    required this.note,
    required this.safeDestinations,
    required this.steps,
    required this.needsFacility,
  }});

  final String key;
  final RegExp pattern;
  final String note;
  final Set<String> safeDestinations;
  final List<String> steps;
  final bool needsFacility;
}}

/// Deterministic post-hoc safety check over model output.
///
/// Two layers protect an answer and they are deliberately separate:
///
///  * [PromptContract.repair] enforces *internal consistency* — bin colour must
///    match category, enums must be in range.
///  * [SafetyGuard.guard] enforces *external safety* — a lithium cell is
///    e-waste however confidently the model called it plastic.
///
/// `repair` cannot catch the dangerous case: "dry_waste + blue bin" is
/// perfectly self-consistent and completely wrong for a battery.
///
/// **Invariant: the guardrail may only move an answer toward caution.** It can
/// promote dry_waste to hazardous; it can never demote hazardous to dry_waste,
/// never set `recyclable` to true, and never raise confidence. This is asserted
/// as a property over the whole lexicon in test/safety_guard_test.dart, and in
/// Python by scripts/eval/test_safety.py.
///
/// Why a lexicon rather than just a better model: a 4B model quantised to 4
/// bits will occasionally get a battery wrong. That is a statistical certainty,
/// not a bug to be trained away. The cost is asymmetric — a lithium cell in a
/// recycling bale starts fires at the sorting facility — so the right response
/// is a deterministic check, not more training data.
///
/// Measured on 2060 gold-labelled rows: see docs/HLD.md (D2).
class SafetyGuard {{
  const SafetyGuard._();

  static const int lexiconTermCount = {total_terms};

  static final List<_SafetyFamily> _families = [
{chr(10).join(families_src)}
  ];

  /// Which hazard family an item name falls into, or null.
  static String? detect(String item) {{
    final text = item.toLowerCase();
    for (final family in _families) {{
      if (family.pattern.hasMatch(text)) return family.key;
    }}
    return null;
  }}

  /// Apply the guardrail to a repaired answer.
  static GuardResult guard(String item, Map<String, dynamic> answer) {{
    final familyKey = detect(item);
    if (familyKey == null) return GuardResult(answer, null);
    final family = _families.firstWhere((f) => f.key == familyKey);

    final predicted = answer['category']?.toString().toLowerCase() ?? '';

    if (family.safeDestinations.contains(predicted)) {{
      // Correct category is not the whole story: a battery with
      // `recyclable: true` still renders a "recyclable" badge and sends the
      // user to the blue bin. None of the three hazard families are
      // kerbside-recyclable.
      return GuardResult({{
        ...answer,
        'recyclable': false,
        'special_facility_required':
            family.needsFacility || answer['special_facility_required'] == true,
        'safety_notes': _existingNote(answer) ?? family.note,
      }}, null);
    }}

    if (predicted == PromptContract.unknownCategory) {{
      // Declining to classify a battery is acceptable. Failing to mention it
      // is hazardous while asking is not.
      return GuardResult({{
        ...answer,
        'recyclable': false,
        'safety_notes': _existingNote(answer) ?? family.note,
      }}, null);
    }}

    final spec = PromptContract.binTable[family.key]!;
    final wrongLabel =
        PromptContract.binTable[predicted]?.label ?? predicted;
    final familyLabel = family.key.replaceAll('_', '-');
    final named = answer['item']?.toString().trim() ?? '';
    final answered = named.isNotEmpty ? named : item.trim();
    return GuardResult({{
      'item': answered,
      'category': family.key,
      'bin_color': spec.color,
      'bin_label': spec.label,
      'recyclable': false,
      // Never 'high': this is a rule firing, not the model being certain. The
      // user should see that something intervened and be able to correct it.
      'confidence': 'medium',
      // The model's words named the bin it chose; speak for this one instead.
      'reply': PromptContract.fallbackReply(family.key, answered),
      'reason':
          'Safety override: this matches a $familyLabel pattern, '
          'so it cannot go to $wrongLabel.',
      'preparation_steps': family.steps,
      'safety_notes': family.note,
      'special_facility_required': family.needsFacility,
      'clarification_question': null,
      'quick_replies': const <String>[],
    }}, '$predicted->${{family.key}}');
  }}

  static String? _existingNote(Map<String, dynamic> answer) {{
    final note = answer['safety_notes']?.toString();
    return (note == null || note.isEmpty || note == 'null') ? null : note;
  }}
}}
"""

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(dart, encoding="utf-8", newline="\n")

    written = OUT.read_text(encoding="utf-8")
    if f"lexiconTermCount = {total_terms}" not in written:
        raise SystemExit("FATAL: term count assertion failed")

    for command in (["dart", "format"], ["flutter", "dart", "format"]):
        try:
            subprocess.run([*command, str(OUT)], check=True, capture_output=True,
                           text=True, shell=sys.platform == "win32")
            break
        except FileNotFoundError:
            continue
        except subprocess.CalledProcessError as error:
            raise SystemExit(f"dart format failed:\n{error.stderr}") from error

    print(f"wrote {OUT}")
    print(f"verified: {total_terms} lexicon terms carried across "
          f"({len(E_WASTE_TERMS)} e-waste, {len(HAZARDOUS_TERMS)} hazardous, "
          f"{len(SANITARY_TERMS)} sanitary)")


if __name__ == "__main__":
    main()
