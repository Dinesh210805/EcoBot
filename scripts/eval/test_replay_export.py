"""The phone's Diagnostics export scores in the laptop harness.

`fixtures/device_export.jsonl` is byte-for-byte what `replayJsonl` in
`ecobot_app/lib/core/eval/on_device_eval.dart` writes (pinned by
`ecobot_app/test/eval_export_test.dart`), so this test fails if either side
changes the line shape.
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))

from run_eval import score  # noqa: E402

FIXTURE = Path(__file__).parent / "fixtures" / "device_export.jsonl"


def test_the_device_export_scores():
    captured = [json.loads(line) for line in FIXTURE.read_text(encoding="utf-8").splitlines()]

    report = score(captured)

    assert report.n == 3
    assert report.correct == 1
    assert report.json_valid == 2
