"""Builds the app's versioned data pack, ecobot_app/assets/pack/pack.json, from data/.

Usage: python scripts/build_pack.py

- Contract: writes the file only when every check passes; prints every error and exits 1
  otherwise. Output is deterministic, so an unchanged build gives an empty git diff.
- Reads: data/processed/{india_specific,disposal_guides,env_facts,product_kb}.json,
  data/waste_items.csv, data/facilities{,_cpcb,_sbm}.csv, data/guides/guides.json,
  data/pack/{keyword_rules,resolutions}.json, data/pack/pack_version.txt, and the current pack.json (for the version guard).
- Writes: ecobot_app/assets/pack/pack.json.
- Change together: bump data/pack/pack_version.txt whenever the content changes. The app reads the shape in
  `PackLoader`, `passagesFromPack`, `guidesFromPack` and `checkedPackVersion`; a shape an older app can't
  read needs a new FORMAT here and in `checkedPackVersion`.
"""
from __future__ import annotations

import csv
import json
import re
import sys
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts" / "finetune"))
sys.path.insert(0, str(ROOT / "scripts" / "eval"))

from retrieval_eval import build_corpus  # noqa: E402
from schema import BIN_TABLE, CLASSIFIABLE  # noqa: E402

DATA = ROOT / "data"
PACK_SRC = DATA / "pack"
OUT = ROOT / "ecobot_app" / "assets" / "pack" / "pack.json"

# The pack's shape. The app ignores a downloaded pack with another number.
FORMAT = 2

ITEM_FIELDS = ("name", "category", "recyclable", "reason", "steps", "safety_notes",
               "special_facility_required")


def norm(key: str) -> str:
    """The lookup key for a name or alias: trimmed, lower case."""
    return key.strip().lower()


def _read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


# ---------------------------------------------------------------- loaders (I/O)

def _from_processed(entry: dict, source: str) -> dict:
    return {
        "name": entry["item"],
        "category": entry["category"],
        "recyclable": bool(entry.get("recyclable")),
        "reason": entry.get("reason") or None,
        "steps": list(entry.get("preparation_steps") or []),
        "safety_notes": entry.get("safety_notes") or None,
        "special_facility_required": bool(entry.get("special_facility_required")),
        "aliases": list(entry.get("aliases") or []),
        "source": source,
    }


def _from_csv(row: dict) -> dict:
    return {
        "name": row["name"],
        "category": row["category"],
        "recyclable": row["recyclable"] == "1",
        "reason": None,
        "steps": json.loads(row["preparation_steps"] or "[]"),
        "safety_notes": row["safety_notes"] or None,
        "special_facility_required": row["special_facility_required"] == "1",
        "aliases": json.loads(row["aliases"] or "[]"),
        "source": "waste_items.csv",
    }


def _from_rule(rule: dict) -> dict:
    # Patterns are substrings for the keyword tier, not exact aliases.
    return {**{k: rule["item"][k] for k in ITEM_FIELDS}, "aliases": [],
            "source": "keyword_rules.json"}


def load_items() -> list[dict]:
    """Item rows from every source, in priority order: the first row to claim a key owns it."""
    with open(DATA / "waste_items.csv", encoding="utf-8", newline="") as f:
        csv_rows = list(csv.DictReader(f))
    return [
        *(_from_processed(e, "india_specific")
          for e in _read_json(DATA / "processed" / "india_specific.json")),
        *(_from_csv(r) for r in csv_rows),
        *(_from_rule(r) for r in _read_json(PACK_SRC / "keyword_rules.json")),
        *(_from_processed(e, "disposal_guides")
          for e in _read_json(DATA / "processed" / "disposal_guides.json")),
    ]


def load_documents() -> list[dict]:
    """Retrieval passages, rendered exactly as the Python BM25 baseline renders them."""
    ids, texts, _ = build_corpus()
    seen: dict[str, int] = {}
    documents = []
    for doc_id, text in zip(ids, texts):
        seen[doc_id] = seen.get(doc_id, 0) + 1
        unique = doc_id if seen[doc_id] == 1 else f"{doc_id}-{seen[doc_id]}"
        documents.append({"id": unique, "text": text})
    return documents


def load_guides() -> list[dict]:
    """The how-to guides, each with its source titles and links written out."""
    raw = _read_json(DATA / "guides" / "guides.json")
    return [
        {**guide, "checked": raw["checked"],
         "sources": [raw["sources"].get(key, {"title": key, "url": ""}) for key in guide["sources"]]}
        for guide in raw["guides"]
    ]


# Hand-entered rows, the CPCB recyclers (scraping/geocode_facilities.py), then the public places
# of the Swachh Bharat Mission (scraping/build_sbm_places.py).
FACILITY_FILES = ("facilities.csv", "facilities_cpcb.csv", "facilities_sbm.csv")


def load_facilities() -> list[dict]:
    facilities = []
    for name in FACILITY_FILES:
        with open(DATA / name, encoding="utf-8", newline="") as f:
            facilities += [
                # Empty fields are left out: 8,000 rows of them would double the file.
                {key: value for key, value in {
                    "name": r["name"], "address": r["address"], "city": r["city"],
                    "pincode": r["pincode"], "lat": float(r["latitude"]),
                    "lng": float(r["longitude"]), "accepts": json.loads(r["accepted_categories"]),
                    "hours": r["operating_hours"], "phone": r["contact"],
                    "source": r["source"], "source_date": r["source_date"],
                    # Only these rows carry the site's own GPS point; `directionsUrl` reads it.
                    "exact": True if name == "facilities_sbm.csv" else "",
                }.items() if value != ""}
                for r in csv.DictReader(f)
            ]
    return facilities


# ---------------------------------------------------------------- pure logic

def _owners(rows: list[dict], resolutions: list[dict]) -> tuple[dict[str, int], list[str]]:
    """Maps each name/alias key to the index of the row that owns it."""
    claims: dict[str, list[int]] = {}
    for i, r in enumerate(rows):
        for key in dict.fromkeys(norm(k) for k in [r["name"], *r["aliases"]] if k.strip()):
            claims.setdefault(key, []).append(i)

    chosen = {norm(res["key"]): res["category"] for res in resolutions}
    owners: dict[str, int] = {}
    errors: list[str] = []
    for key, idx in claims.items():
        categories = list(dict.fromkeys(rows[i]["category"] for i in idx))
        if len(categories) == 1:
            owners[key] = idx[0]
            continue
        if key not in chosen:
            who = ", ".join(f"{rows[i]['source']}: {rows[i]['name']} ({rows[i]['category']})"
                            for i in idx)
            errors.append(f"conflict on '{key}': {who}; add it to data/pack/resolutions.json")
            continue
        if chosen[key] is None:
            continue
        winners = [i for i in idx if rows[i]["category"] == chosen[key]]
        if not winners:
            errors.append(f"resolution '{key}': no row has category '{chosen[key]}'")
            continue
        owners[key] = winners[0]

    for key in chosen:
        if key not in claims or len({rows[i]["category"] for i in claims[key]}) == 1:
            errors.append(f"resolution '{key}' is stale: the key has no conflict")
    return owners, errors


def merge_items(rows: list[dict], resolutions: list[dict]) -> tuple[list[dict], list[dict], list[str]]:
    """Merges item rows by name/alias key into (items, aliases, errors).

    - Contract: a row whose name key it owns becomes an item. A row whose name is owned by a
      same-category row is merged into it (adds aliases, fills an empty reason, safety_notes
      or steps); one that lost a resolution, or whose
      name key a resolution dropped, is dropped with its unique aliases.
    """
    owners, errors = _owners(rows, resolutions)

    def canonical(i: int, depth: int = 0) -> int | None:
        owner = owners.get(norm(rows[i]["name"]))
        if owner is None or depth > len(rows):
            return None
        if owner == i:
            return i
        if rows[owner]["category"] != rows[i]["category"]:
            return None
        return canonical(owner, depth + 1)

    canon = [canonical(i) for i in range(len(rows))]
    by_index = {i: {k: r[k] for k in ITEM_FIELDS} for i, r in enumerate(rows) if canon[i] == i}
    for i, r in enumerate(rows):
        target = by_index.get(canon[i]) if canon[i] != i else None
        if target is None:
            continue
        # Why: CSV rows have no reason; a merged row fills what the owner lacks.
        for field in ("reason", "safety_notes", "steps"):
            if not target[field] and r[field]:
                target[field] = r[field]
    items = list(by_index.values())
    aliases = []
    for key, owner in owners.items():
        target = canonical(owner)
        if target is None or key == norm(rows[target]["name"]):
            continue
        aliases.append({"alias": key, "item": rows[target]["name"]})
    return items, aliases, errors


def keyword_patterns(rules: list[dict], items: list[dict], aliases: list[dict]) -> list[dict]:
    """Keyword rules as {pattern, item}, in file order, pointing at the merged item's name."""
    names = {norm(i["name"]): i["name"] for i in items}
    names.update({a["alias"]: a["item"] for a in aliases})
    return [
        {"pattern": p, "item": names.get(norm(rule["item"]["name"]), rule["item"]["name"])}
        for rule in rules
        for p in rule["patterns"]
    ]


def _validate_items(pack: dict) -> list[str]:
    errors = []
    seen: set[str] = set()
    for item in pack["items"]:
        name = item["name"]
        if item["category"] not in CLASSIFIABLE:
            errors.append(f"item '{name}': category '{item['category']}' is not one of "
                          f"{', '.join(CLASSIFIABLE)}")
        if norm(name) in seen:
            errors.append(f"item '{name}': duplicate name")
        seen.add(norm(name))
        steps = item["steps"]
        if not isinstance(steps, list) or not all(isinstance(s, str) and s.strip() for s in steps):
            errors.append(f"item '{name}': steps must be a list of non-empty strings")
    for alias in pack["aliases"]:
        if norm(alias["item"]) not in seen:
            errors.append(f"alias '{alias['alias']}' points to missing item '{alias['item']}'")
    for kw in pack["keywords"]:
        if not kw["pattern"].strip() or kw["pattern"] != kw["pattern"].lower():
            errors.append(f"keyword '{kw['pattern']}' must be non-empty and lower case")
        if norm(kw["item"]) not in seen:
            errors.append(f"keyword '{kw['pattern']}' points to missing item '{kw['item']}'")
    return errors


_BIN_WORDS = re.compile(r"\b(green|blue|red|black|grey|gray)\b(?:\W+\w+){0,2}?\W+bin\b", re.IGNORECASE)


def _validate_bin_words(items: list[dict]) -> list[str]:
    """An item's own text may name only the bin its category goes to."""
    errors = []
    for item in items:
        expected = BIN_TABLE.get(item["category"], ("", ""))[0]
        text = " ".join([item["reason"] or "", item["safety_notes"] or "", *item["steps"]])
        errors += [f"item '{item['name']}': text says {found.lower()} bin, but "
                   f"{item['category']} goes to {expected}"
                   for found in _BIN_WORDS.findall(text) if found.lower() != expected]
    return errors


def _validate_facility(f: dict) -> list[str]:
    errors = []
    name = f["name"]
    if not (6 <= f["lat"] <= 38 and 68 <= f["lng"] <= 98):
        errors.append(f"facility '{name}': ({f['lat']}, {f['lng']}) is outside India")
    if not f["accepts"] or any(c not in CLASSIFIABLE for c in f["accepts"]):
        errors.append(f"facility '{name}': accepts {f['accepts']} must be non-empty categories")
    if not f.get("source", "").strip():
        errors.append(f"facility '{name}': missing source")
    try:
        date.fromisoformat(f.get("source_date", ""))
    except ValueError:
        errors.append(f"facility '{name}': source_date '{f.get('source_date')}' is not YYYY-MM-DD")
    return errors


def _validate_guides(guides: list[dict]) -> list[str]:
    """A guide must be sourced and dated, and each topic must lead to one guide only."""
    errors = []
    topic_owner: dict[str, str] = {}
    category_owner: dict[str, str] = {}
    for guide in guides:
        gid = guide["id"]
        for field in ("title", "summary", "steps", "topics"):
            if not guide[field]:
                errors.append(f"guide '{gid}': empty {field}")
        if not guide["sources"] or any(not s["url"].startswith("https://") for s in guide["sources"]):
            errors.append(f"guide '{gid}': every source needs a title and an https link")
        try:
            date.fromisoformat(guide["checked"])
        except ValueError:
            errors.append(f"guide '{gid}': checked '{guide['checked']}' is not YYYY-MM-DD")
        for field in ("category", "dropoff"):
            if guide[field] is not None and guide[field] not in CLASSIFIABLE:
                errors.append(f"guide '{gid}': {field} '{guide[field]}' is not a category")
        if guide["category"] is not None and category_owner.setdefault(guide["category"], gid) != gid:
            errors.append(f"category '{guide['category']}' has two guides: {category_owner[guide['category']]}, {gid}")
        for topic in guide["topics"]:
            if topic != norm(topic):
                errors.append(f"guide '{gid}': topic '{topic}' must be lower case")
            if topic_owner.setdefault(topic, gid) != gid:
                errors.append(f"topic '{topic}' is in two guides: {topic_owner[topic]}, {gid}")
    if len({g["id"] for g in guides}) != len(guides):
        errors.append("guide ids are not unique")
    return errors


def validate(pack: dict) -> list[str]:
    """Every rule a pack must meet before it ships; returns all errors, empty when valid."""
    errors = _validate_items(pack) + _validate_bin_words(pack["items"])
    ids = [d["id"] for d in pack["documents"]]
    if len(ids) != len(set(ids)):
        errors.append("document ids are not unique")
    errors += [f"document '{d['id']}': empty text" for d in pack["documents"] if not d["text"].strip()]
    errors += _validate_guides(pack["guides"])
    for facility in pack["facilities"]:
        errors += _validate_facility(facility)
    return errors


def check_version(new: dict, old: dict | None) -> str | None:
    """Returns an error when the version goes down, or the content changed without a bump."""
    if old is None:
        return None
    if new["version"] < old["version"]:
        return f"pack_version went down: {old['version']} -> {new['version']}"
    content = {k: v for k, v in new.items() if k != "version"}
    old_content = {k: v for k, v in old.items() if k != "version"}
    if new["version"] == old["version"] and content != old_content:
        return (f"content changed but pack_version is still {new['version']}; "
                "bump data/pack/pack_version.txt")
    return None


# ---------------------------------------------------------------- entry point

def main() -> int:
    rules = _read_json(PACK_SRC / "keyword_rules.json")
    items, aliases, errors = merge_items(load_items(), _read_json(PACK_SRC / "resolutions.json"))
    pack = {
        "version": int((PACK_SRC / "pack_version.txt").read_text(encoding="utf-8").strip()),
        "format": FORMAT,
        "items": items,
        "aliases": aliases,
        "keywords": keyword_patterns(rules, items, aliases),
        "documents": load_documents(),
        "guides": load_guides(),
        "facilities": load_facilities(),
    }
    errors += validate(pack)
    old = _read_json(OUT) if OUT.exists() else None
    version_error = check_version(pack, old)
    if version_error:
        errors.append(version_error)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        print(f"{len(errors)} error(s); pack not written", file=sys.stderr)
        return 1

    OUT.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(pack, ensure_ascii=False, indent=1, sort_keys=True) + "\n"
    OUT.write_text(text, encoding="utf-8", newline="\n")
    print(f"pack v{pack['version']}: {len(items)} items, {len(aliases)} aliases, "
          f"{len(pack['keywords'])} keyword patterns, {len(pack['documents'])} documents, "
          f"{len(pack['guides'])} guides, {len(pack['facilities'])} facilities")
    print(f"wrote {OUT.relative_to(ROOT).as_posix()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
