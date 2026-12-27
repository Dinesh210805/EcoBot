"""Tests for scripts/build_pack.py: merge, validation and the version guard."""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))

from build_pack import check_version, keyword_patterns, merge_items, validate  # noqa: E402


def row(name, category, aliases=(), source="src"):
    return {
        "name": name,
        "category": category,
        "recyclable": False,
        "reason": "r",
        "steps": ["s"],
        "safety_notes": None,
        "special_facility_required": False,
        "aliases": list(aliases),
        "source": source,
    }


def facility(**over):
    base = {
        "name": "F", "address": "a", "city": "c", "pincode": "1", "lat": 12.9,
        "lng": 77.6, "accepts": ["e_waste"], "hours": "", "phone": "",
        "source": "hand-entered", "source_date": "2026-05-05",
    }
    return {**base, **over}


def guide(**over):
    base = {"id": "g", "title": "t", "summary": "s", "steps": ["a"], "avoid": [], "questions": [],
            "topics": ["compost"], "category": None, "dropoff": None, "checked": "2026-12-27",
            "sources": [{"title": "t", "url": "https://example.org"}]}
    return {**base, **over}


def pack(items=(), aliases=(), keywords=(), facilities=(), guides=(), version=1):
    return {
        "version": version,
        "items": list(items),
        "aliases": list(aliases),
        "keywords": list(keywords),
        "documents": [{"id": "d1", "text": "t"}],
        "facilities": list(facilities),
        "guides": list(guides),
    }


def item(name, category="dry_waste"):
    out = row(name, category)
    del out["aliases"], out["source"]
    return out


def test_bad_category_fails():
    errors = validate(pack(items=[item("x", "plastic")]))
    assert any("'plastic'" in e for e in errors)


def test_text_naming_another_bin_fails():
    wrong = {**item("diaper", "sanitary"), "steps": ["Dispose in black bin"]}
    assert any("goes to red" in e for e in validate(pack(items=[wrong])))
    right = {**wrong, "steps": ["Dispose in the red sanitary bin", "Mark RED X on pack"]}
    assert validate(pack(items=[right])) == []


def test_dangling_alias_fails():
    errors = validate(pack(items=[item("x")], aliases=[{"alias": "y", "item": "nope"}]))
    assert any("nope" in e for e in errors)


def test_same_category_duplicates_merge():
    items, aliases, errors = merge_items(
        [row("Newspaper", "dry_waste", ["paper"], "a"),
         row("newspaper", "dry_waste", ["raddi"], "b")], [])
    assert errors == []
    assert [i["name"] for i in items] == ["Newspaper"]
    assert {"alias": "raddi", "item": "Newspaper"} in aliases
    assert {"alias": "paper", "item": "Newspaper"} in aliases


def test_conflict_without_resolution_fails():
    _, _, errors = merge_items(
        [row("tube light", "hazardous", source="a"), row("Lamp", "e_waste", ["tube light"], "b")], [])
    assert len(errors) == 1 and "tube light" in errors[0]


def test_resolution_picks_category():
    res = [{"key": "tube light", "category": "hazardous", "why": "mercury"}]
    items, aliases, errors = merge_items(
        [row("Lamp", "e_waste", ["tube light"], "a"), row("tube light", "hazardous", source="b")], res)
    assert errors == []
    assert {i["name"] for i in items} == {"Lamp", "tube light"}
    assert not any(a["alias"] == "tube light" for a in aliases)


def test_resolution_drops_losing_item():
    res = [{"key": "gift cards", "category": "non_recyclable", "why": "plastic"}]
    items, _, errors = merge_items(
        [row("Gift Cards", "hazardous", source="a"), row("gift cards", "non_recyclable", source="b")], res)
    assert errors == []
    assert [(i["name"], i["category"]) for i in items] == [("gift cards", "non_recyclable")]


def test_resolution_null_drops_key():
    res = [{"key": "tablets", "category": None, "why": "medicine or device"}]
    items, aliases, errors = merge_items(
        [row("Tablet", "e_waste", ["tablets"], "a"), row("Medicine", "hazardous", ["tablets"], "b")], res)
    assert errors == []
    assert not any(a["alias"] == "tablets" for a in aliases)
    assert {i["name"] for i in items} == {"Tablet", "Medicine"}


def test_facility_without_source_fails():
    errors = validate(pack(facilities=[facility(source="")]))
    assert any("source" in e for e in errors)


def test_facility_outside_india_fails():
    errors = validate(pack(facilities=[facility(lat=51.5, lng=-0.1)]))
    assert any("India" in e for e in errors)


def test_valid_pack_passes():
    p = pack(items=[item("x")], aliases=[{"alias": "y", "item": "x"}],
             keywords=[{"pattern": "xx", "item": "x"}], facilities=[facility()])
    assert validate(p) == []


def test_content_change_without_bump_fails():
    old = pack(items=[item("x")])
    new = pack(items=[item("x", "wet_waste")])
    assert "bump" in check_version(new, old)
    assert check_version(pack(items=[item("x", "wet_waste")], version=2), old) is None
    assert check_version(pack(items=[item("x")]), old) is None


def test_version_going_down_fails():
    assert check_version(pack(version=1), pack(version=2)) is not None


def test_first_build_has_no_old_pack():
    assert check_version(pack(), None) is None


def test_stale_resolution_fails():
    res = [{"key": "paper", "category": "dry_waste", "why": "old"}]
    _, _, errors = merge_items([row("Newspaper", "dry_waste", ["paper"])], res)
    assert any("stale" in e for e in errors)


def test_keyword_follows_resolution_to_winning_item():
    res = [{"key": "cfl bulb", "category": "hazardous", "why": "mercury"}]
    rows = [row("cfl bulb", "e_waste", source="a"), row("CFL", "hazardous", ["cfl bulb"], "b")]
    items, aliases, errors = merge_items(rows, res)
    rules = [{"patterns": ["tubelight"], "item": {"name": "cfl bulb"}}]
    keywords = keyword_patterns(rules, items, aliases)
    assert errors == [] and keywords == [{"pattern": "tubelight", "item": "CFL"}]


def test_keyword_of_dropped_key_fails():
    res = [{"key": "tablets", "category": None, "why": "ambiguous"}]
    rows = [row("tablets", "e_waste", source="a"), row("Medicine", "hazardous", ["tablets"], "b")]
    items, aliases, _ = merge_items(rows, res)
    rules = [{"patterns": ["tab"], "item": {"name": "tablets"}}]
    p = pack(items=items, aliases=aliases, keywords=keyword_patterns(rules, items, aliases))
    assert any("'tab'" in e for e in validate(p))


def test_merge_fills_missing_fields():
    csv_row = {**row("Bandage", "sanitary", source="csv"), "reason": None, "safety_notes": None}
    rule_row = {**row("bandage", "sanitary", source="rules"), "reason": "why", "safety_notes": "careful"}
    items, _, errors = merge_items([csv_row, rule_row], [])
    assert errors == []
    assert (items[0]["name"], items[0]["reason"], items[0]["safety_notes"]) == ("Bandage", "why", "careful")


def test_guide_without_a_source_or_date_fails():
    assert any("https link" in e for e in validate(pack(guides=[guide(sources=[])])))
    assert any("https link" in e for e in validate(pack(guides=[guide(sources=[{"title": "swm", "url": ""}])])))
    assert any("YYYY-MM-DD" in e for e in validate(pack(guides=[guide(checked="soon")])))
    assert validate(pack(guides=[guide()])) == []


def test_a_topic_in_two_guides_fails():
    errors = validate(pack(guides=[guide(id="a"), guide(id="b")]))
    assert errors == ["topic 'compost' is in two guides: a, b"]


def test_a_category_with_two_guides_fails():
    guides = [guide(id="a", category="wet_waste"), guide(id="b", category="wet_waste", topics=["x"])]
    assert any("has two guides" in e for e in validate(pack(guides=guides)))
