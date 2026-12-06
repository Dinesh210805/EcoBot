"""language_check counts Indian script, Hinglish and the guard's traces."""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from language_check import TEMPLATES, count  # noqa: E402


def _row(**answer: object) -> dict:
    return {"item": "x", "raw": json.dumps(answer, ensure_ascii=False)}


def test_counts_each_kind_once():
    rows = [
        _row(reply="Green bin, please.", reason="Food.", preparation_steps=[]),
        _row(reply="Ok.", reason="Food.", preparation_steps=["सूखा लें"]),
        _row(reply="Yeh wet waste hai.", reason="Food."),
        _row(reply=sorted(TEMPLATES)[0], reason=""),
        {"item": "thermos", "raw": ""},
    ]
    assert count(rows) == {"answers": 4, "indian_script": 1, "hinglish_reply": 1,
                           "template_reply": 1, "empty_reason": 1}
