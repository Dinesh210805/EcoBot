"""Builds data/facilities_sbm.csv: public waste places in India from the Swachh Bharat Mission list.

Usage: python scraping/build_sbm_places.py

- Contract: writes the data/facilities.csv columns, sorted, so an unchanged source gives an empty
  git diff. Prints how many rows each rule dropped. `place_rows` is pure.
- Fails: a download whose SHA-256 differs from SOURCE_SHA256 stops the run.
- Reads: SOURCE_URL, cached at data/raw/sbm/places.parquet. The rows come from sbmurban.org through
  DataMeet's ramSeraph/indian_facilities (CC0 1.0, attribution asked: THIRD_PARTY_NOTICES.md).
- Writes: data/facilities_sbm.csv, read by scripts/build_pack.py.
"""
from __future__ import annotations

import csv
import hashlib
import html
import json
import re
import sys
import urllib.request
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE_URL = ("https://huggingface.co/api/datasets/therajasekhar/india-public-waste-management"
              "/parquet/default/train/0.parquet")
SOURCE_SHA256 = "0f5fe11f2b1594d5e2be06835c321f9db05bbff0244910ce57b79dfaaf458705"
SOURCE_DATE = "2026-11-19"  # the day the dataset was built
SOURCE_NAME = "Swachh Bharat Mission Urban, via DataMeet"
CACHE = ROOT / "data" / "raw" / "sbm" / "places.parquet"
OUT = ROOT / "data" / "facilities_sbm.csv"

COLUMNS = ("name", "address", "city", "pincode", "latitude", "longitude", "accepted_categories",
           "operating_hours", "contact", "source", "source_date")

# site_type → (accepted categories, the name used when the row's own name says nothing).
# Every other type is left out: a dump yard, a hotel or a housing society takes no public waste.
KINDS = {
    "Material Recovery Facility (MRF)": (["dry_waste"], "Dry waste centre"),
    "C & D Collection Points": (["construction"], "Building waste collection point"),
    "Domestic Hazardous/Sanitary Treatment Facilities": (["hazardous", "sanitary"],
                                                         "Hazardous and sanitary waste site"),
}
# A name with none of these is usually a person or a street, so it would mislead as a title.
_FACILITY_WORD = re.compile(
    r"\b(mrfs?|dwcc|rrc|rrr|cent(?:re|er)|facility|collection|recovery|recycling|segregation|"
    r"plant|yard|c ?& ?d|c and d|waste|swm|station|shed|unit)\b", re.IGNORECASE)
# Words that only say "this is such a facility". A name made of nothing else gets the plain kind name.
_GENERIC_WORD = re.compile(
    r"\b(material|materials|resource|mrfs?|rrc|dwcc|facility|recovery|collection|cent(?:re|er)|"
    r"plant|park|points?|waste|dry|to|compost|solid|unit|shed|c ?& ?d|c and d|and|site|of|for|no|the|municipal)\b|[\W\d_]+",
    re.IGNORECASE)
# Census town classes and municipality codes: "Chennai (M Corp.)", "Ilkal (Cmc + Og)".
_TOWN_CLASS = re.compile(
    r"\s*\((?:M|M ?Corp\.?|M ?Cl|N ?Pp?|Nac|T ?P|T ?C|Ct|Mb|N ?N|Cb|Mc|[TC]mc|[NSE]-?dmc|Ndmc|V)"
    r"(?: ?\+ ?Og)?\.?\)", re.IGNORECASE)
_REJECTED = re.compile(r"reject|duplicate|double|not (?:in )?use|closed", re.IGNORECASE)
_PRECISION = 4  # decimal places, about 11 m: closer rows of one kind are the same place


def _clean(text: str | None) -> str:
    return " ".join(html.unescape(text or "").split()).strip(" ,.-")


def _title(text: str) -> str:
    """'WARD NO 5 COIMBATORE' → 'Ward No 5 Coimbatore'; short capitals such as MRF stay."""
    return " ".join(w.capitalize() if w.isupper() and len(w) > 4 else w for w in text.split())


def _name(raw: str, fallback: str) -> str:
    """The row's own name when it says which facility this is, else [fallback]."""
    name = _title(_clean(raw))
    if not _FACILITY_WORD.search(name) or not _GENERIC_WORD.sub("", name):
        return fallback
    return re.sub(r"\b(mrf|rrc|dwcc|rrr|swm)\b", lambda m: m.group().upper(), name, flags=re.IGNORECASE)


def _town(text: str | None) -> str:
    town = _title(_clean(_TOWN_CLASS.sub("", _clean(text))))
    return "Bengaluru" if town == "Bruhat Bengaluru Mahanagara Palike" else town


def _address(row: dict) -> str:
    ward = _clean(row["ward_name"])
    if ward.isdigit():
        ward = f"Ward {ward}"
    parts = [_title(p) for p in (ward, _town(row["ulb_name"]), _clean(row["district"]),
                                 _clean(row["state"])) if p]
    unique: list[str] = []
    for part in parts:
        if part.lower() not in (u.lower() for u in unique):
            unique.append(part)
    return ", ".join(unique)


def place_rows(source: list[dict]) -> tuple[list[dict], Counter]:
    """Source rows → facility rows and a count of what each rule dropped."""
    dropped: Counter = Counter()
    kept: dict[tuple, dict] = {}
    for row in source:
        kind = KINDS.get(_clean(row["site_type"]))
        lat, lng = row["latitude"], row["longitude"]
        if kind is None:
            dropped["other kind"] += 1
        elif _REJECTED.search(row["remark"] or ""):
            dropped["rejected or duplicate remark"] += 1
        elif lat is None or lng is None or not (6 <= lat <= 38 and 68 <= lng <= 98):
            dropped["outside India"] += 1
        else:
            accepts, fallback = kind
            key = (fallback, round(lat, _PRECISION), round(lng, _PRECISION))
            place = {
                "name": _name(row["site_name"], fallback),
                "address": _address(row), "city": _town(row["ulb_name"]),
                "pincode": "", "latitude": round(lat, 5), "longitude": round(lng, 5),
                "accepted_categories": json.dumps(accepts), "operating_hours": "", "contact": "",
                "source": SOURCE_NAME, "source_date": SOURCE_DATE,
            }
            if key in kept:
                dropped["same spot"] += 1
                # A real name beats the fallback, whichever row came first.
                if kept[key]["name"] == fallback != place["name"]:
                    kept[key] = place
            else:
                kept[key] = place
    rows = sorted(kept.values(), key=lambda r: (r["city"], r["name"], r["latitude"], r["longitude"]))
    return rows, dropped


def _download() -> None:
    if not CACHE.exists():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        urllib.request.urlretrieve(SOURCE_URL, CACHE)  # noqa: S310 (fixed https URL)
    digest = hashlib.sha256(CACHE.read_bytes()).hexdigest()
    if digest != SOURCE_SHA256:
        sys.exit(f"{CACHE} has SHA-256 {digest}, expected {SOURCE_SHA256}; delete it and check the source")


def main() -> None:
    import duckdb  # only this script needs it, so the tests run without it

    _download()
    fields = ("site_name", "site_type", "state", "district", "ulb_name", "ward_name", "remark",
              "latitude", "longitude")
    found = duckdb.execute(f"SELECT {', '.join(fields)} FROM read_parquet(?)", [str(CACHE)]).fetchall()
    rows, dropped = place_rows([dict(zip(fields, r)) for r in found])
    with open(OUT, "w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, COLUMNS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    print(f"{len(found)} source rows, {len(rows)} places written to {OUT.relative_to(ROOT).as_posix()}")
    for reason, count in dropped.most_common():
        print(f"  dropped {count}: {reason}")


if __name__ == "__main__":
    main()
