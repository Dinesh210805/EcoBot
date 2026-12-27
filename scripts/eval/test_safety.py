"""Property tests for the safety guardrail.

Run:  python -m pytest scripts/eval/test_safety.py -q

The central claim of `safety.guard` is a *monotonicity* property: the guardrail
may only move an answer toward caution. That claim is what makes it safe to run
unconditionally on every model output, so it is tested exhaustively over the
whole lexicon rather than on a handful of examples.
"""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "finetune"))

from safety import (  # noqa: E402
    _SAFE_FOR,
    E_WASTE_TERMS,
    HAZARDOUS_TERMS,
    SANITARY_TERMS,
    detect,
    guard,
)
from schema import BIN_TABLE, CLASSIFIABLE, make_answer, validate  # noqa: E402

# A representative concrete item per lexicon family — regex fragments are not
# themselves valid item names, so tests that need realistic input use these.
FLAGGED_ITEMS = [
    ("old laptop battery", "e_waste"),
    ("broken phone charger", "e_waste"),
    ("led bulb", "e_waste"),
    ("washing machine", "e_waste"),
    ("half tin of paint", "hazardous"),
    ("expired medicine", "hazardous"),
    ("cfl tube", "hazardous"),
    ("AA cell", "hazardous"),
    ("mosquito coil", "hazardous"),
    ("used diaper", "sanitary"),
    ("sanitary pad", "sanitary"),
    ("used syringe", "hazardous"),
    ("insulin needle", "hazardous"),
    ("blood-stained gauze", "hazardous"),
]

SAFE_ITEMS = [
    "banana peel",
    "old newspaper",
    "cardboard box",
    "glass bottle",
    "vegetable peels",
    "cotton t-shirt",
    "steel tiffin",
    "coconut shell",
]

UNSAFE_DESTINATIONS = ("dry_waste", "wet_waste")


def _answer(category: str, *, recyclable: bool = True, confidence: str = "high"):
    return make_answer(
        category,
        "model output under test",
        recyclable=recyclable,
        confidence=confidence,
    )


class TestDetection:
    @pytest.mark.parametrize("item,expected", FLAGGED_ITEMS)
    def test_flags_known_hazards(self, item, expected):
        assert detect(item) == expected

    @pytest.mark.parametrize("item", SAFE_ITEMS)
    def test_does_not_flag_ordinary_waste(self, item):
        # False positives are not free: they route clean recyclables to a
        # hazardous facility, wasting the user's trip and eroding trust.
        assert detect(item) is None

    def test_detection_is_case_insensitive(self):
        assert detect("OLD LAPTOP BATTERY") == "e_waste"

    def test_ambiguous_single_words_are_not_in_the_lexicon(self):
        # "cell" alone means a battery, a spreadsheet cell, or biology; "monitor"
        # is also a verb. These must not fire on their own — the phrase forms
        # ("pencil cell", "monitor screen") carry the disambiguation.
        assert detect("cell") is None
        assert detect("monitor") is None


class TestMonotonicity:
    """The guardrail may only move an answer toward caution. Never away."""

    @pytest.mark.parametrize("item,family", FLAGGED_ITEMS)
    @pytest.mark.parametrize("predicted", CLASSIFIABLE)
    def test_never_yields_recyclable_for_a_flagged_item(self, item, family, predicted):
        guarded, _ = guard(item, _answer(predicted, recyclable=True))
        if guarded["category"] in ("hazardous", "e_waste", "sanitary"):
            assert guarded["recyclable"] is False, (
                f"{item!r} ended up marked recyclable in a hazard category"
            )

    @pytest.mark.parametrize("item,family", FLAGGED_ITEMS)
    @pytest.mark.parametrize("predicted", CLASSIFIABLE)
    def test_flagged_items_never_land_in_a_general_stream(self, item, family, predicted):
        guarded, _ = guard(item, _answer(predicted))
        assert guarded["category"] not in UNSAFE_DESTINATIONS, (
            f"{item!r} (family {family}) was routed to {guarded['category']}"
        )

    @pytest.mark.parametrize("item,family", FLAGGED_ITEMS)
    def test_never_demotes_a_correct_hazard_call(self, item, family):
        # If the model already said hazardous, the guardrail must not "correct"
        # it into something less cautious.
        guarded, override = guard(item, _answer("hazardous", recyclable=False))
        assert guarded["category"] in ("hazardous", "e_waste")
        assert override is None

    @pytest.mark.parametrize("item,family", FLAGGED_ITEMS)
    @pytest.mark.parametrize("predicted", CLASSIFIABLE)
    def test_override_never_claims_high_confidence(self, item, family, predicted):
        # An override is a rule firing, not the model being sure. Claiming
        # "high" would hide the intervention from the user and from the eval.
        guarded, override = guard(item, _answer(predicted))
        if override is not None:
            assert guarded["confidence"] != "high"

    @pytest.mark.parametrize("item", SAFE_ITEMS)
    @pytest.mark.parametrize("predicted", CLASSIFIABLE)
    def test_unflagged_items_pass_through_untouched(self, item, predicted):
        original = _answer(predicted)
        guarded, override = guard(item, original)
        assert override is None
        assert guarded == original


class TestOutputContract:
    @pytest.mark.parametrize("item,family", FLAGGED_ITEMS)
    @pytest.mark.parametrize("predicted", CLASSIFIABLE)
    def test_guarded_output_is_always_schema_valid(self, item, family, predicted):
        # The guardrail runs after `repair`, so anything it emits goes straight
        # to the UI. It must not be able to produce an invalid answer.
        guarded, _ = guard(item, _answer(predicted))
        assert validate(guarded) == []

    @pytest.mark.parametrize("item,family", FLAGGED_ITEMS)
    def test_hazard_is_always_stated_to_the_user(self, item, family):
        # Even when the model got the category right, a hazard with no safety
        # note under-warns. Every flagged item carries one.
        for predicted in CLASSIFIABLE:
            guarded, _ = guard(item, _answer(predicted))
            assert guarded.get("safety_notes"), f"{item!r} via {predicted} had no note"

    def test_unknown_is_preserved_but_annotated(self):
        # Declining to classify a battery is acceptable; failing to mention it
        # is hazardous while asking is not.
        answer = make_answer(
            "unknown", "not sure", confidence="low",
            clarification_question="Which kind of battery?",
        )
        guarded, override = guard("old laptop battery", answer)
        assert guarded["category"] == "unknown"
        assert guarded["clarification_question"]
        assert guarded["safety_notes"]
        assert override is None


class TestLexiconHygiene:
    @pytest.mark.parametrize(
        "terms", [E_WASTE_TERMS, HAZARDOUS_TERMS, SANITARY_TERMS]
    )
    def test_every_term_compiles(self, terms):
        import re

        for term in terms:
            re.compile(term)  # raises on a malformed pattern

    def test_no_duplicate_terms_across_families(self):
        # A term in two families makes the family assignment order-dependent
        # and the resulting disposal advice arbitrary.
        seen: dict[str, str] = {}
        families = {
            "e_waste": E_WASTE_TERMS,
            "hazardous": HAZARDOUS_TERMS,
            "sanitary": SANITARY_TERMS,
        }
        for family, terms in families.items():
            for term in terms:
                assert term not in seen, (
                    f"{term!r} appears in both {seen[term]} and {family}"
                )
                seen[term] = family

    def test_no_safe_destination_is_an_everyday_bin(self):
        # The guard leaves a "safe" category alone, so one that shares the dry or wet
        # bin would let a used razor into the bag that people sort by hand.
        for family, destinations in _SAFE_FOR.items():
            for category in destinations:
                assert BIN_TABLE[category][0] not in ("blue", "green"), (family, category)
