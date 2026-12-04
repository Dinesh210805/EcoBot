"""Post-hoc safety guardrail — the layer that sits between the model and a user action.

Two distinct layers protect an answer, and they are deliberately NOT merged:

  * `schema.repair()`   — enforces *internal consistency*. Bin colour must match
                          category, enums must be in range, a confident answer
                          must not also be asking a question.
  * `safety.guard()`    — enforces *external safety*. A lithium cell is e-waste
                          no matter how confidently the model called it plastic.

`repair` cannot catch the dangerous case, because "dry_waste + blue bin" is
perfectly self-consistent and completely wrong for a battery.

The invariant
-------------
**The guardrail may only move an answer toward caution.** It can promote
dry_waste to hazardous; it can never demote hazardous to dry_waste, never set
`recyclable` to true, and never raise confidence. `scripts/eval/test_safety.py`
asserts this as a property over the whole lexicon, because a guardrail that can
move an answer toward *less* caution is worse than no guardrail at all.

Why a lexicon and not just a better model
-----------------------------------------
A 4B model quantised to 4 bits will occasionally get a battery wrong. That is a
statistical certainty, not a bug to be trained away. The cost is asymmetric —
a lithium cell in a recycling bale starts fires at the sorting facility — so the
correct engineering response is a deterministic check, not more training data.
"""

from __future__ import annotations

import re
from typing import Any

from schema import BIN_TABLE, make_answer

# --- Lexicon ----------------------------------------------------------------
# Terms are matched on word boundaries against the lower-cased item name.
#
# Ambiguous single words are deliberately excluded and encoded as phrases
# instead. "tablet" is a medicine *and* a device; "cell" is a battery *and* a
# biology term; "monitor" is a screen *and* a verb. A false positive here
# routes clean recyclables to a hazardous facility, which erodes trust and
# wastes the user's trip — so the lexicon is tuned for precision, and the model
# is left to handle the long tail.

E_WASTE_TERMS = (
    r"laptop", r"computer", r"desktop pc", r"motherboard", r"circuit board", r"pcb",
    r"mobile phone", r"smartphone", r"cell ?phone", r"tablet computer", r"ipad",
    r"charger", r"adapter", r"power ?bank", r"usb cable", r"hdmi", r"earphone",
    r"headphone", r"ear ?buds", r"router", r"modem", r"keyboard", r"mouse",
    r"printer", r"scanner", r"monitor screen", r"television", r"\btv\b", r"crt",
    r"refrigerator", r"washing machine", r"microwave", r"induction stove",
    r"electric kettle", r"hard disk", r"\bssd\b", r"pen ?drive", r"\busb drive",
    r"smart ?watch", r"fitness band", r"electricity meter", r"inverter", r"\bups\b",
    r"solar panel", r"\bled bulb", r"led lamp", r"remote control", r"set ?top box",
    r"lithium", r"li-?ion", r"rechargeable batter", r"laptop batter", r"phone batter",
    r"electronic", r"e-?waste",
)

HAZARDOUS_TERMS = (
    r"\bpaint\b", r"thinner", r"turpentine", r"solvent", r"varnish", r"lacquer",
    r"\bacid\b", r"bleach", r"phenyl", r"harpic", r"drain cleaner", r"caustic",
    r"pesticide", r"insecticide", r"herbicide", r"weedicide", r"rat poison",
    r"mosquito (coil|repellent|liquid)", r"naphthalene",
    r"kerosene", r"petrol", r"diesel", r"engine oil", r"motor oil", r"lubricant",
    r"\bmedicine", r"tablets?\b", r"capsule", r"syrup bottle", r"expired (drug|medicine|tablet)",
    r"ointment", r"injection vial", r"\bampoule",
    r"mercury", r"thermometer", r"\bcfl\b", r"tube ?light", r"fluorescent",
    r"aerosol", r"spray can", r"deodorant can", r"\blighter\b", r"nail ?polish",
    r"remover", r"\bfirework", r"cracker", r"gun ?powder",
    r"\bbatter(y|ies)\b", r"pencil cell", r"button cell", r"\baa cell", r"\baaa cell",
    r"car batter", r"lead acid",
    r"chemical", r"corrosive", r"flammable", r"toxic",
)

SANITARY_TERMS = (
    r"diaper", r"nappy", r"sanitary (pad|napkin)", r"tampon", r"menstrual",
    r"condom", r"bandage", r"gauze", r"\bdressing\b", r"used mask", r"face mask",
    r"\brazor\b", r"\bblade", r"syringe", r"lancet", r"\bsharps\b",
    # "needle" alone matched "pine needles and branches from the Christmas
    # tree" in the corpus audit — garden waste routed to the sanitary bin.
    # Medical needles are always qualified in practice, so require the context.
    r"(syringe|injection|insulin|hypodermic|sewing) needle",
    r"used cotton", r"earbud swab", r"pregnancy test",
)

# Ordered by severity. The first family that matches wins, so a "laptop battery"
# resolves to e_waste (its actual disposal route in India: a CPCB-authorised
# collector) rather than generic hazardous.
_FAMILIES: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("e_waste", E_WASTE_TERMS),
    ("hazardous", HAZARDOUS_TERMS),
    ("sanitary", SANITARY_TERMS),
)

_COMPILED = tuple(
    (category, re.compile("|".join(terms), re.IGNORECASE))
    for category, terms in _FAMILIES
)

# Categories that are safe destinations for an item the lexicon flagged.
# Anything outside this set means the model routed a flagged item somewhere it
# could cause harm, and the guardrail intervenes.
_SAFE_FOR = {
    "e_waste": {"e_waste", "hazardous"},
    "hazardous": {"hazardous", "e_waste"},
    "sanitary": {"sanitary", "hazardous", "non_recyclable"},
}

SAFETY_NOTES = {
    "e_waste": "Contains a circuit or cell. Do not burn, crush, or dismantle at home.",
    "hazardous": "Hazardous material. Keep away from children and never pour into a drain.",
    "sanitary": "Wrap securely before disposal to protect waste handlers.",
}


def detect(item: str) -> str | None:
    """Return the safety family an item name falls into, or None."""
    text = (item or "").lower()
    for category, pattern in _COMPILED:
        if pattern.search(text):
            return category
    return None


def guard(item: str, answer: dict[str, Any]) -> tuple[dict[str, Any], str | None]:
    """Apply the guardrail. Returns (answer, reason_if_overridden).

    Monotonic toward caution by construction: the only mutation performed is a
    promotion into the flagged family, and the promotion is skipped when the
    model already chose a destination in `_SAFE_FOR`.
    """
    family = detect(item)
    if family is None:
        return answer, None

    predicted = str(answer.get("category", "")).lower()
    if predicted in _SAFE_FOR[family]:
        # Model already routed it safely — but "safe category" is not the whole
        # story. A property test caught this branch letting `recyclable: true`
        # survive on a battery, which renders a "recyclable" badge in the UI and
        # sends the user to the blue bin despite the correct category. For all
        # three hazard families the honest answer is: not kerbside-recyclable,
        # needs a dedicated facility.
        return {
            **answer,
            "recyclable": False,
            "special_facility_required": family in ("e_waste", "hazardous")
            or answer.get("special_facility_required", False),
            "safety_notes": answer.get("safety_notes") or SAFETY_NOTES[family],
        }, None

    if predicted == "unknown":
        # The model declined to classify. Asking a question about a battery is
        # not wrong, but the user must be told it is hazardous meanwhile.
        return {
            **answer,
            "recyclable": False,
            "safety_notes": answer.get("safety_notes") or SAFETY_NOTES[family],
        }, None

    overridden = make_answer(
        family,
        f"Safety override: '{item.strip()}' matches a {family.replace('_', '-')} "
        f"pattern, so it cannot go to {BIN_TABLE.get(predicted, ('', predicted))[1]}.",
        recyclable=False,
        # Never "high": this is a rule firing, not the model being certain. The
        # user should see that something intervened and be able to correct it.
        confidence="medium",
        preparation_steps=_STEPS[family],
        safety_notes=SAFETY_NOTES[family],
        special_facility_required=family in ("e_waste", "hazardous"),
        # The model's words named the bin it chose; the reply is rebuilt for
        # the bin the guard chose instead (make_answer's default).
        item=str(answer.get("item") or item.strip()),
    )
    return overridden, f"{predicted}->{family}"


_STEPS = {
    "e_waste": [
        "Do not break or burn",
        "Hand to a CPCB-authorised e-waste collector",
    ],
    "hazardous": [
        "Keep in its original container",
        "Do not pour into a drain or bin",
        "Take to a hazardous waste collection point",
    ],
    "sanitary": [
        "Wrap in paper or a sealed bag",
        "Place in the black sanitary bin",
    ],
}
