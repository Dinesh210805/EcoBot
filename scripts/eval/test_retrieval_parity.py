"""The committed BM25 parity fixture must match a fresh Python run.

The Dart test (ecobot_app/test/retriever_test.dart) reads the same fixture, so drift in
data/processed, the pack, or the BM25 port fails here first.
"""

import json

import retrieval_eval as ev

FIXTURE = ev.ROOT / "ecobot_app" / "test" / "fixtures" / "retrieval_parity.json"


def test_committed_fixture_matches_fresh_run():
    committed = json.loads(FIXTURE.read_text(encoding="utf-8"))
    assert ev.parity_fixture() == committed


def test_shipped_passages_are_the_eval_corpus():
    _, texts, _ = ev.build_corpus()
    assert ev.pack_passages() == texts
