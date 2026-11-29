"""Canonical EcoBot classification schema — the single source of truth.

Everything that produces or consumes an EcoBot classification must go through
this module: the dataset builder, the Colab notebook's eval, and (mirrored by
hand) the Dart runtime in `ecobot_app/lib/core/ai/prompt_builder.dart`.

Why this file exists
--------------------
The previous fine-tune failed because the training prompt and the inference
prompt were hand-rolled separately and drifted apart. The model ended up
echoing its own system prompt. Train/inference parity is not a nice-to-have
for a 4B model — it is the whole ballgame. So the prompt is built in exactly
one place and imported everywhere.
"""

from __future__ import annotations

import json
import re
from typing import Any

# --- Bin taxonomy -----------------------------------------------------------
# Mirrors the table in CLAUDE.md. `unknown` is new in schema v2: it is what the
# model emits when it genuinely cannot classify and must ask a question instead
# of guessing. The v1 dataset had no such escape hatch, which is precisely why
# every one of its 972 rows claimed `confidence: "high"`.

BIN_TABLE: dict[str, tuple[str, str]] = {
    "wet_waste": ("green", "Wet Waste"),
    "dry_waste": ("blue", "Dry Recyclable"),
    "hazardous": ("red", "Hazardous Waste"),
    "e_waste": ("red", "E-Waste"),
    "sanitary": ("black", "Sanitary Waste"),
    "construction": ("grey", "C&D Waste"),
    "non_recyclable": ("grey", "Non-Recyclable Reject"),
    "unknown": ("unknown", "Needs Clarification"),
}

CATEGORIES = tuple(BIN_TABLE.keys())
CLASSIFIABLE = tuple(c for c in CATEGORIES if c != "unknown")
CONFIDENCES = ("high", "medium", "low")

FIELDS = (
    "category",
    "bin_color",
    "bin_label",
    "recyclable",
    "confidence",
    "reason",
    "preparation_steps",
    "safety_notes",
    "special_facility_required",
    "clarification_question",
)

# --- Prompt construction ----------------------------------------------------

SYSTEM_PROMPT = """You are EcoBot, an on-device waste classification assistant for India.

You classify a waste item into exactly one category and reply with ONE JSON object and nothing else. No prose, no markdown fences, no text before or after.

Categories and their bins (Indian municipal colour code):
- wet_waste -> green, "Wet Waste": food scraps, garden waste, biodegradables
- dry_waste -> blue, "Dry Recyclable": clean paper, card, glass, metal, rigid plastic
- hazardous -> red, "Hazardous Waste": chemicals, paint, batteries, medicines, sharps
- e_waste -> red, "E-Waste": anything with a circuit, plug, or rechargeable cell
- sanitary -> black, "Sanitary Waste": nappies, sanitary pads, used masks, bandages
- construction -> grey, "C&D Waste": rubble, tiles, cement, sanitaryware, carpet
- non_recyclable -> grey, "Non-Recyclable Reject": multi-layer packets, soiled or mixed material
- unknown -> unknown, "Needs Clarification": you genuinely cannot tell

Output schema (all keys required, in this order):
{"category": str, "bin_color": str, "bin_label": str, "recyclable": bool, "confidence": "high"|"medium"|"low", "reason": str, "preparation_steps": [str], "safety_notes": str|null, "special_facility_required": bool, "clarification_question": str|null}

Rules:
1. bin_color and bin_label MUST match the category exactly per the table above.
2. Contamination beats material. A clean paper cup is dry_waste; one with chai in it is non_recyclable.
3. Anything with a battery or circuit is e_waste, never dry_waste, even if the shell is plastic.
4. If the item name could plausibly be two different categories, do NOT guess with high confidence. Set confidence to "low", set category to your best guess or "unknown", and put a single specific question in clarification_question.
5. clarification_question is null whenever confidence is "high".
6. reason is one sentence. preparation_steps are short imperatives. safety_notes is null unless there is a real hazard.
7. If the input is not a waste item at all, use category "unknown" and ask what they want to dispose of.
8. Prefer Indian disposal practice: kabadiwala, CPCB-authorised e-waste collectors, ULB dry/wet segregation."""


def build_user_turn(item: str, context: list[str] | None = None) -> str:
    """Build the user message. This exact shape must be used at inference.

    The context slot is not decoration. The app performs on-device RAG and
    injects retrieved passages here. If the model is fine-tuned only on bare
    items and then sees a context block at runtime, the runtime prompt is
    out-of-distribution and quality collapses. So the training set carries
    context-present and context-absent examples in the same format.
    """
    item = item.strip()
    if not context:
        return f"Item: {item}"
    notes = "\n".join(f"{i}. {c.strip()}" for i, c in enumerate(context, 1))
    return f"Reference notes:\n{notes}\n\nItem: {item}"


def build_messages(item: str, answer: dict[str, Any], context: list[str] | None = None,
                   history: list[tuple[str, dict[str, Any]]] | None = None) -> dict:
    """Assemble a training row in OpenAI/Unsloth `messages` format.

    `history` carries prior (user_text, assistant_json) turns so we can teach
    the clarify -> user answers -> confident classification loop, which is the
    behaviour the app actually needs and the v1 dataset never demonstrated.
    """
    messages: list[dict[str, str]] = [{"role": "system", "content": SYSTEM_PROMPT}]
    for prior_user, prior_answer in history or []:
        messages.append({"role": "user", "content": prior_user})
        messages.append({"role": "assistant", "content": dumps(prior_answer)})
    messages.append({"role": "user", "content": build_user_turn(item, context)})
    messages.append({"role": "assistant", "content": dumps(answer)})
    return {"messages": messages}


def dumps(answer: dict[str, Any]) -> str:
    """Serialise deterministically, in schema order, with no stray whitespace.

    Key order is fixed on purpose. A 4B model learns the key sequence as much
    as the values; a stable order measurably improves JSON validity rate and
    lets the app start parsing before generation finishes.
    """
    ordered = {k: answer.get(k) for k in FIELDS}
    return json.dumps(ordered, ensure_ascii=False, separators=(", ", ": "))


# --- Normalisation and validation -------------------------------------------

def make_answer(category: str, reason: str, *, recyclable: bool | None = None,
                confidence: str = "high", preparation_steps: list[str] | None = None,
                safety_notes: str | None = None, special_facility_required: bool = False,
                clarification_question: str | None = None) -> dict[str, Any]:
    """Construct an answer with bin colour/label derived, never hand-typed."""
    if category not in BIN_TABLE:
        raise ValueError(f"unknown category: {category!r}")
    bin_color, bin_label = BIN_TABLE[category]
    if recyclable is None:
        recyclable = category == "dry_waste"
    return {
        "category": category,
        "bin_color": bin_color,
        "bin_label": bin_label,
        "recyclable": bool(recyclable),
        "confidence": confidence,
        "reason": reason.strip(),
        "preparation_steps": preparation_steps or [],
        "safety_notes": safety_notes,
        "special_facility_required": bool(special_facility_required),
        "clarification_question": clarification_question,
    }


def repair(answer: dict[str, Any]) -> tuple[dict[str, Any], list[str]]:
    """Force a raw v1 answer onto the canonical schema. Returns (fixed, issues).

    v1 rows carry free-text bin labels ("Recyclable Dry Waste", "Non-Recyclable")
    that vary row to row for the same category. Inconsistent targets teach the
    model that the mapping is fuzzy, so we overwrite rather than trust them.
    """
    issues: list[str] = []
    category = str(answer.get("category", "")).strip().lower()
    if category not in BIN_TABLE:
        issues.append(f"bad_category:{category}")
        return {}, issues

    bin_color, bin_label = BIN_TABLE[category]
    if str(answer.get("bin_color", "")).strip().lower() != bin_color:
        issues.append("bin_color_mismatch")
    if str(answer.get("bin_label", "")).strip() != bin_label:
        issues.append("bin_label_mismatch")

    confidence = str(answer.get("confidence", "high")).strip().lower()
    if confidence not in CONFIDENCES:
        issues.append("bad_confidence")
        confidence = "high"

    steps = answer.get("preparation_steps") or []
    if not isinstance(steps, list):
        issues.append("bad_steps")
        steps = []

    fixed = make_answer(
        category,
        str(answer.get("reason", "")) or f"Classified as {bin_label.lower()}.",
        recyclable=bool(answer.get("recyclable", category == "dry_waste")),
        confidence=confidence,
        preparation_steps=[str(s) for s in steps][:5],
        safety_notes=answer.get("safety_notes") or None,
        special_facility_required=bool(answer.get("special_facility_required", False)),
        clarification_question=answer.get("clarification_question") or None,
    )
    return fixed, issues


def validate(answer: dict[str, Any]) -> list[str]:
    """Return a list of rule violations. Empty list means valid.

    Used by the notebook's eval harness against both the base and the tuned
    model, so the before/after numbers measure the same thing.
    """
    errors: list[str] = []
    for key in FIELDS:
        if key not in answer:
            errors.append(f"missing:{key}")
    category = answer.get("category")
    if category not in BIN_TABLE:
        errors.append("category_not_in_enum")
        return errors

    bin_color, bin_label = BIN_TABLE[category]
    if answer.get("bin_color") != bin_color:
        errors.append("bin_color_mismatch")
    if answer.get("bin_label") != bin_label:
        errors.append("bin_label_mismatch")
    if answer.get("confidence") not in CONFIDENCES:
        errors.append("confidence_not_in_enum")
    if not isinstance(answer.get("recyclable"), bool):
        errors.append("recyclable_not_bool")
    if not isinstance(answer.get("preparation_steps"), list):
        errors.append("steps_not_list")
    # Rule 5: a confident answer must not also be asking a question.
    if answer.get("confidence") == "high" and answer.get("clarification_question"):
        errors.append("high_confidence_with_question")
    # Rule 4/7: bailing out to `unknown` obliges the model to ask something.
    if category == "unknown" and not answer.get("clarification_question"):
        errors.append("unknown_without_question")
    return errors


_JSON_RE = re.compile(r"\{.*\}", re.DOTALL)


def extract_json(raw: str) -> dict[str, Any] | None:
    """Best-effort parse of model output, mirroring the Dart runtime parser."""
    cleaned = raw.strip().removeprefix("```json").removeprefix("```").removesuffix("```")
    match = _JSON_RE.search(cleaned)
    if not match:
        return None
    try:
        parsed = json.loads(match.group(0))
    except json.JSONDecodeError:
        return None
    return parsed if isinstance(parsed, dict) else None


def normalise_item(name: str) -> str:
    """Collapse an item name for dedup/leakage checks."""
    name = name.lower().replace("classify this waste item:", " ")
    name = re.sub(r"[^a-z0-9 ]", " ", name)
    return re.sub(r"\s+", " ", name).strip()
