"""Contract v3: the chat fields `item`, `reply`, `quick_replies` and `Earlier item`.

Run:  python -m pytest scripts/finetune/test_schema.py -q
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "finetune"))

from safety import guard  # noqa: E402
from schema import (  # noqa: E402
    MODEL_FIELDS,
    REPLY_TEMPLATES,
    dumps,
    build_user_turn,
    default_reply,
    make_answer,
    repair,
    stable_hash,
    validate,
)


def test_every_answer_speaks_and_validates():
    answer = make_answer("dry_waste", "Clean card.", item="cardboard box")
    assert answer["item"] == "cardboard box"
    assert answer["reply"] in REPLY_TEMPLATES["dry_waste"]
    assert answer["quick_replies"] == []
    assert validate(answer) == []


def test_a_question_asks_instead_of_naming_a_bin():
    answer = make_answer(
        "dry_waste", "Could be two things.", confidence="low",
        clarification_question="Plastic or glass?", quick_replies=["Plastic", "Glass"],
    )
    assert answer["reply"] in REPLY_TEMPLATES["unknown"]
    assert validate(answer) == []


def test_quick_replies_only_answer_a_question():
    typed_only = make_answer("dry_waste", "x", confidence="low",
                             clarification_question="Plastic or glass?")
    assert validate(typed_only) == []
    stray = {**make_answer("dry_waste", "x"), "quick_replies": ["Plastic"]}
    assert "quick_replies_mismatch" in validate(stray)


def test_an_empty_reply_is_invalid():
    assert "reply_empty" in validate({**make_answer("wet_waste", "x"), "reply": " "})


def test_repair_keeps_the_chat_fields():
    fixed, _ = repair({
        "item": "bulb", "category": "e_waste", "confidence": "low", "reply": "Hmm!",
        "reason": "x", "clarification_question": "LED or CFL?",
        "quick_replies": ["LED", "CFL", "Filament", "Tube", "Extra"],
    })
    assert fixed["item"] == "bulb"
    assert fixed["reply"] == "Hmm!"
    assert fixed["quick_replies"] == ["LED", "CFL", "Filament", "Tube"]


def test_earlier_item_sits_above_the_item():
    assert build_user_turn("and the lid?", earlier_item="pizza box") == (
        "Earlier item: pizza box\nItem: and the lid?\nAnswer in English."
    )
    assert build_user_turn("banana peel") == "Item: banana peel\nAnswer in English."
    with_notes = build_user_turn("x", ["note"], "y")
    assert with_notes.endswith("\n\nEarlier item: y\nItem: x\nAnswer in English.")


def test_an_override_speaks_for_the_new_bin():
    model = make_answer("dry_waste", "Plastic.", item="AA battery",
                        reply="Toss it in the blue bin!")
    guarded, override = guard("used AA battery", model)
    assert override is not None
    assert guarded["category"] != "dry_waste"
    assert "blue" not in guarded["reply"]
    assert guarded["reply"] in REPLY_TEMPLATES[guarded["category"]]
    assert validate(guarded) == []


def test_hash_is_pinned_for_the_dart_mirror():
    # test/prompt_contract_test.dart pins the same numbers; if either side
    # changes the hash, both tests fail together.
    assert stable_hash("pizza box") == 529092480
    assert stable_hash("used AA battery") == 340131979
    assert default_reply("hazardous", "used AA battery") == REPLY_TEMPLATES["hazardous"][1]


def _model_written(answer: dict) -> dict:
    """[answer] as the v4 model writes it: no bin colour or label."""
    return {k: answer[k] for k in MODEL_FIELDS}


def test_validate_accepts_model_fields_only():
    written = _model_written(make_answer("e_waste", "Has a circuit.", item="remote"))
    assert "bin_color" not in written
    assert validate(written) == []
    assert "bin_color_mismatch" in validate({**written, "bin_color": "blue"})


def test_repair_fills_the_bin_the_model_left_out():
    fixed, issues = repair(_model_written(make_answer("hazardous", "Toxic.", item="paint")))
    assert (fixed["bin_color"], fixed["bin_label"]) == ("black", "Special Care Waste")
    assert not any("mismatch" in issue for issue in issues)


def test_dumps_writes_only_what_the_model_writes():
    assert list(json.loads(dumps(make_answer("wet_waste", "Food.")))) == list(MODEL_FIELDS)


def test_corpus_has_no_bin_keys():
    corpus = ROOT / "data" / "finetuning" / "v2"
    for split in ("train", "val", "test"):
        for line in (corpus / f"{split}.jsonl").read_text(encoding="utf-8").splitlines():
            for message in json.loads(line)["messages"]:
                if message["role"] == "assistant":
                    assert '"bin_color"' not in message["content"], split


def test_corpus_replies_are_english():
    """Rule 10: no answer the model learns from is in an Indian script."""
    indic = re.compile("[\u0900-\u0DFF]")
    corpus = ROOT / "data" / "finetuning" / "v2"
    for split in ("train", "val", "test"):
        for line in (corpus / f"{split}.jsonl").read_text(encoding="utf-8").splitlines():
            for message in json.loads(line)["messages"]:
                if message["role"] == "assistant":
                    assert not indic.search(message["content"]), (split, message["content"][:80])


def test_notebook_validate_accepts_v4_answer():
    notebook = json.loads(
        (ROOT / "fine_tuning" / "ecobot_gemma4_unsloth.ipynb").read_text(encoding="utf-8"))
    cell = next("".join(c["source"]) for c in notebook["cells"]
                if c["cell_type"] == "code" and "def validate(answer)" in "".join(c["source"]))
    scope: dict = {"re": __import__("re"), "json": json}  # imported by earlier cells
    exec(cell, scope)  # noqa: S102 - our own generated notebook
    written = _model_written(make_answer("sanitary", "Soiled.", item="diaper"))
    assert scope["validate"](written) == []
