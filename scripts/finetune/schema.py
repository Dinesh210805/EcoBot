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
    "hazardous": ("black", "Special Care Waste"),
    "e_waste": ("black", "E-Waste"),
    "sanitary": ("red", "Sanitary Waste"),
    "construction": ("grey", "Building Waste"),
    "non_recyclable": ("blue", "Dry Waste, Not Recyclable"),
    "unknown": ("unknown", "Needs Clarification"),
}

CATEGORIES = tuple(BIN_TABLE.keys())
CLASSIFIABLE = tuple(c for c in CATEGORIES if c != "unknown")
CONFIDENCES = ("high", "medium", "low")

FIELDS = (
    "item",
    "category",
    "bin_color",
    "bin_label",
    "recyclable",
    "confidence",
    "reply",
    "reason",
    "preparation_steps",
    "safety_notes",
    "special_facility_required",
    "clarification_question",
    "quick_replies",
)

# What the model writes: everything but the bin, which code derives from the
# category (`make_answer`, Dart `PromptContract.repair`). The stored answer
# keeps all of FIELDS.
MODEL_FIELDS = tuple(k for k in FIELDS if k not in ("bin_color", "bin_label"))

# --- Replies nobody's model wrote --------------------------------------------
# The warm line for an answer that no model wrote: dataset rows, the safety
# override, and in the app the lookup / correction / cloud / dead-end answers
# (emitted to Dart as `PromptContract.fallbackReply`). Each line names only its
# own category's bin, so it can never contradict the badge under it.

REPLY_TEMPLATES: dict[str, tuple[str, ...]] = {
    "wet_waste": (
        "Easy one! This goes in the green wet-waste bin.",
        "Good news, this can be composted. Green bin for it.",
        "Kitchen and garden stuff like this belongs in the green bin.",
    ),
    "dry_waste": (
        "Nice, this one can be recycled! Keep it clean and dry for the blue bin.",
        "Your kabadiwala will happily take this. It goes in the blue dry bin.",
        "This is recyclable, so give it a quick clean and put it in the blue bin.",
    ),
    "hazardous": (
        "Careful with this one, it's hazardous. Keep it out of your everyday bins.",
        "This needs special handling, so it goes in the black special-care bin, not the regular trash.",
        "Please don't toss this with normal waste. It's hazardous, black special-care bin only.",
    ),
    "e_waste": (
        "This counts as e-waste, so please keep it away from the regular trash.",
        "Electronics like this go to an e-waste collector. Keep it with your black-bin special-care waste until then.",
        "Don't bin this one! It's e-waste and needs an authorised collector.",
    ),
    "sanitary": (
        "This goes in the red sanitary bin. Wrap it up well first, please.",
        "Sanitary waste like this needs the red bin, wrapped in paper.",
        "Wrap it up and put it in the red sanitary bin. Thanks for asking!",
    ),
    "construction": (
        "That's construction debris, so keep it separate. It doesn't go in your home bins.",
        "Building waste like this needs a C&D collection point. Keep it out of household bins.",
        "This is building waste. Your local body collects it separately as C&D waste.",
    ),
    "non_recyclable": (
        "Sadly this one can't be recycled. It still goes in the blue dry-waste bin.",
        "No recycler will want this one, I'm afraid. Blue bin, with your dry waste.",
        "Not recyclable, unfortunately. Put it in the blue bin with your dry waste.",
    ),
    "unknown": (
        "Happy to help! I just need one more detail to get this right.",
        "I want to get this right for you, so let me ask one thing.",
        "Almost there! Tell me a little more and I'll find the right bin.",
    ),
}


def stable_hash(text: str) -> int:
    """FNV-1a, 32 bit, over UTF-8. Mirrored in Dart; a pinned test keeps them equal."""
    h = 0x811C9DC5
    for byte in text.encode("utf-8"):
        h ^= byte
        h = (h * 0x01000193) & 0xFFFFFFFF
    return h


def default_reply(category: str, seed: str) -> str:
    """The warm line for [category]; the same [seed] always picks the same one."""
    lines = REPLY_TEMPLATES[category]
    return lines[stable_hash(seed.strip().lower()) % len(lines)]

# --- Prompt construction ----------------------------------------------------

SYSTEM_PROMPT = """You are EcoBot, an on-device waste classification assistant for India.

You classify a waste item into exactly one category and reply with ONE JSON object and nothing else. No prose, no markdown fences, no text before or after.

Categories and their bins (India's four streams since April 2026):
- wet_waste -> green, "Wet Waste": food scraps, garden waste, biodegradables
- dry_waste -> blue, "Dry Recyclable": clean paper, card, glass, metal, rigid plastic
- hazardous -> black, "Special Care Waste": chemicals, paint, batteries, bulbs, medicines, needles, syringes
- e_waste -> black, "E-Waste": anything with a circuit, plug, or rechargeable cell
- sanitary -> red, "Sanitary Waste": nappies, sanitary pads, used masks, bandages
- construction -> kept separate, "Building Waste": rubble, tiles, cement, sanitaryware, carpet
- non_recyclable -> blue, "Dry Waste, Not Recyclable": multi-layer packets, soiled or mixed material
- unknown -> unknown, "Needs Clarification": you genuinely cannot tell

Output schema (all keys required, in this order):
{"item": str, "category": str, "recyclable": bool, "confidence": "high"|"medium"|"low", "reply": str, "reason": str, "preparation_steps": [str], "safety_notes": str|null, "special_facility_required": bool, "clarification_question": str|null, "quick_replies": [str]}

Rules:
1. Do not write the bin colour or label; the app adds them from your category.
2. Contamination beats material. A clean paper cup is dry_waste; one with chai in it is non_recyclable.
3. Anything with a battery or circuit is e_waste, never dry_waste, even if the shell is plastic.
4. If the item name could plausibly be two different categories, do NOT guess with high confidence. Set confidence to "low", set category to your best guess or "unknown", and put a single specific question in clarification_question.
5. clarification_question is null whenever confidence is "high".
6. reason is one sentence. preparation_steps are short imperatives. safety_notes is null unless there is a real hazard.
7. If the input is not a waste item at all (a greeting, thanks, a joke), use category "unknown", reply warmly in one sentence, and ask what they want to throw away.
8. Prefer Indian disposal practice: kabadiwala, CPCB-authorised e-waste collectors, ULB dry/wet segregation.
9. item is the short name of the thing you are answering about, e.g. "pizza box lid".
10. Write in simple English only: reply, reason, preparation_steps, safety_notes, clarification_question and quick_replies, even when the person writes in Hindi, Hinglish, Tamil or any other language. reply is what you say to the person: one or two warm, plain sentences, like a helpful neighbour. Never name a bin other than the one for your category.
11. quick_replies are 2 to 4 short answers the person could tap for your clarification_question; [] when there is no question.
12. "Earlier item" is what the person asked about just before. Use it only if the new message refers to it, like "and the lid?"."""


def build_user_turn(item: str, context: list[str] | None = None,
                    earlier_item: str | None = None) -> str:
    """Build the user message. This exact shape must be used at inference.

    The context slot is not decoration. The app performs on-device RAG and
    injects retrieved passages here. If the model is fine-tuned only on bare
    items and then sees a context block at runtime, the runtime prompt is
    out-of-distribution and quality collapses. So the training set carries
    context-present and context-absent examples in the same format.
    """
    item = item.strip()
    earlier = (earlier_item or "").strip()
    turn = f"Earlier item: {earlier}\nItem: {item}" if earlier else f"Item: {item}"
    # Last, because a small model answers in the language it read last (rule 10).
    turn += "\nAnswer in English."
    if not context:
        return turn
    notes = "\n".join(f"{i}. {c.strip()}" for i, c in enumerate(context, 1))
    return f"Reference notes:\n{notes}\n\n{turn}"


def build_messages(item: str, answer: dict[str, Any], context: list[str] | None = None,
                   history: list[tuple[str, dict[str, Any]]] | None = None,
                   earlier_item: str | None = None) -> dict:
    """Assemble a training row in OpenAI/Unsloth `messages` format.

    `history` carries prior (user_text, assistant_json) turns so we can teach
    the clarify -> user answers -> confident classification loop, which is the
    behaviour the app actually needs and the v1 dataset never demonstrated.
    """
    messages: list[dict[str, str]] = [{"role": "system", "content": SYSTEM_PROMPT}]
    for prior_user, prior_answer in history or []:
        messages.append({"role": "user", "content": prior_user})
        messages.append({"role": "assistant", "content": dumps(prior_answer)})
    messages.append({"role": "user", "content": build_user_turn(item, context, earlier_item)})
    # An answer built without a name answers about what the person typed.
    named = answer if answer.get("item") else {**answer, "item": item.strip()}
    messages.append({"role": "assistant", "content": dumps(named)})
    return {"messages": messages}


def dumps(answer: dict[str, Any]) -> str:
    """Serialise deterministically, in schema order, with no stray whitespace.

    Key order is fixed on purpose. A 4B model learns the key sequence as much
    as the values; a stable order measurably improves JSON validity rate and
    lets the app start parsing before generation finishes.
    """
    ordered = {k: answer.get(k) for k in MODEL_FIELDS}
    return json.dumps(ordered, ensure_ascii=False, separators=(", ", ": "))


# --- Normalisation and validation -------------------------------------------

def make_answer(category: str, reason: str, *, recyclable: bool | None = None,
                confidence: str = "high", preparation_steps: list[str] | None = None,
                safety_notes: str | None = None, special_facility_required: bool = False,
                clarification_question: str | None = None, item: str = "",
                reply: str | None = None,
                quick_replies: list[str] | tuple[str, ...] = ()) -> dict[str, Any]:
    """Construct an answer with bin colour/label derived, never hand-typed.

    Without a [reply], the answer speaks with `default_reply` for its own
    category, so an override built here always talks about the new bin.
    """
    if category not in BIN_TABLE:
        raise ValueError(f"unknown category: {category!r}")
    bin_color, bin_label = BIN_TABLE[category]
    if recyclable is None:
        recyclable = category == "dry_waste"
    question = clarification_question or None
    return {
        "item": item.strip(),
        "category": category,
        "bin_color": bin_color,
        "bin_label": bin_label,
        "recyclable": bool(recyclable),
        "confidence": confidence,
        # A question is not an answer yet, so its default line asks, never names a bin.
        "reply": (reply or "").strip()
        or default_reply("unknown" if question else category, item or reason),
        "reason": reason.strip(),
        "preparation_steps": preparation_steps or [],
        "safety_notes": safety_notes,
        "special_facility_required": bool(special_facility_required),
        "clarification_question": question,
        "quick_replies": [str(q).strip() for q in quick_replies][:4] if question else [],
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
    # A missing bin is the v4 model output, not a fault; a wrong one is.
    if "bin_color" in answer and str(answer["bin_color"]).strip().lower() != bin_color:
        issues.append("bin_color_mismatch")
    if "bin_label" in answer and str(answer["bin_label"]).strip() != bin_label:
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
        item=str(answer.get("item") or ""),
        reply=str(answer.get("reply") or ""),
        quick_replies=[str(q) for q in answer.get("quick_replies") or []
                       if isinstance(answer.get("quick_replies"), list)],
    )
    return fixed, issues


def validate(answer: dict[str, Any]) -> list[str]:
    """Return a list of rule violations. Empty list means valid.

    Used by the notebook's eval harness against both the base and the tuned
    model, so the before/after numbers measure the same thing.
    """
    errors: list[str] = []
    for key in MODEL_FIELDS:
        if key not in answer:
            errors.append(f"missing:{key}")
    category = answer.get("category")
    if category not in BIN_TABLE:
        errors.append("category_not_in_enum")
        return errors

    # The model no longer writes the bin; a stored answer does, and must be right.
    bin_color, bin_label = BIN_TABLE[category]
    if "bin_color" in answer and answer["bin_color"] != bin_color:
        errors.append("bin_color_mismatch")
    if "bin_label" in answer and answer["bin_label"] != bin_label:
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
    # Rule 10: every answer says something to the person.
    if not str(answer.get("reply") or "").strip():
        errors.append("reply_empty")
    # Rule 11: tap-able answers only answer a question. A question without
    # them is still valid: the person can always type.
    quick = answer.get("quick_replies")
    if not isinstance(quick, list) or (quick and not answer.get("clarification_question")):
        errors.append("quick_replies_mismatch")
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
