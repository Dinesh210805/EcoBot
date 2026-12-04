"""Places the CPCB recyclers on the map offline, from the India Post pincode directory.

Usage: python scraping/geocode_facilities.py

- Contract: writes data/facilities_cpcb.csv in the data/facilities.csv columns plus
  `geo_method`; rows it cannot place are left out and counted. Prints the share placed and
  an accuracy check (rows with a pincode, located again without it).
- Fails: a directory download whose SHA-256 differs from DIRECTORY_SHA256 stops the run.
- Reads: data/cpcb_recyclers.csv (from parse_cpcb_recyclers.py); DIRECTORY_URL, cached at
  data/raw/pincode/pincode.csv (India Post data, republished under MIT by IndiaPIN).
- Writes: data/facilities_cpcb.csv, read by scripts/build_pack.py.
"""
from __future__ import annotations

import csv
import difflib
import hashlib
import json
import math
import re
import statistics
import sys
import urllib.request
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIRECTORY_URL = "https://raw.githubusercontent.com/harshvardhaniimi/IndiaPIN/main/data-raw/pincode.csv"
DIRECTORY_SHA256 = "84af12fa29adddedfa9addcf46546000d89d2e2899b2993dc88050fafc8861e2"
DIRECTORY = ROOT / "data" / "raw" / "pincode" / "pincode.csv"
RECYCLERS = ROOT / "data" / "cpcb_recyclers.csv"
OUT = ROOT / "data" / "facilities_cpcb.csv"

_PINCODE = re.compile(r"(?<!\d)([1-8]\d{2})\s?(\d{3})(?!\d)")
_DISTRICT_WORD = re.compile(r"\bDIS(?:T|TT|TRICT|TIRCT)\b[\s.:;,&]*([A-Z]+)|\b([A-Z]+)\s+DIS(?:TRICT|TIRCT)\b")
_OFFICE_SUFFIX = re.compile(r"\s+(?:B\.O|S\.O|H\.O|G\.P\.O|BO|SO|HO)\.?$")
# Office names that are also everyday address words; matching them would place a row anywhere.
_GENERIC = {"INDUSTRIAL", "ESTATE", "ROAD", "NAGAR", "SECTOR", "PHASE", "AREA", "VILLAGE",
            "COLONY", "MARKET", "MAIN", "STATION", "BAZAR", "BAZAAR", "COMPLEX", "TOWN",
            "CROSS", "STAGE", "BLOCK", "NORTH", "SOUTH", "EAST", "WEST", "CENTRAL"}
# Renamed or English city names → the directory's district (fuzzy matching cannot bridge these).
_CITY_ALIASES = {"BANGALORE": "BENGALURU URBAN", "BENGALURU": "BENGALURU URBAN",
                 "GURGAON": "GURUGRAM", "MYSORE": "MYSURU", "BELGAUM": "BELAGAVI",
                 "GULBARGA": "KALABURAGI", "BOMBAY": "MUMBAI", "TRICHY": "TIRUCHIRAPPALLI",
                 "NOIDA": "GAUTAM BUDDHA NAGAR", "CALCUTTA": "KOLKATA"}
_TOWN_SPREAD_KM = 15  # a town name whose offices spread wider is ambiguous (Gopalpur, Peenya…)
_SMALL_STATE_KM = 120  # below this diagonal the state's centre is close enough (Delhi, Goa)


def state_key(state: str) -> str:
    """CPCB state spelling → the directory's ("Orissa" → "ODISHA", "&" → "AND")."""
    return " ".join(state.upper().replace("ORISSA", "ODISHA").replace("&", "AND").split())


class Gazetteer:
    """Pincode, district and town points from the directory, all in memory.

    - Contract: `locate` is pure. A point is the median of the matching offices and lies
      inside the bounding box of the state's own offices, or no point is returned.
    """

    def __init__(self, rows: list[dict]) -> None:
        self.pins: dict[str, list] = defaultdict(list)
        self.prefixes: dict[str, list] = defaultdict(list)
        self.districts: dict[str, dict[str, list]] = defaultdict(lambda: defaultdict(list))
        self.towns: dict[str, dict[str, list]] = defaultdict(lambda: defaultdict(list))
        by_state: dict[str, list] = defaultdict(list)
        for row in rows:
            try:
                point = (float(row["Latitude"]), float(row["Longitude"]))
            except (KeyError, ValueError):
                continue
            if not (6 <= point[0] <= 37.5 and 68 <= point[1] <= 97.5):
                continue  # a few offices carry swapped or zero coordinates
            state = row["StateName"].upper()
            self.pins[row["Pincode"]].append(point)
            self.prefixes[row["Pincode"][:5]].append(point)
            self.districts[state][row["District"].upper()].append(point)
            town = _OFFICE_SUFFIX.sub("", row["OfficeName"].upper()).strip()
            self.towns[state][town].append(point)
            by_state[state].append(point)
        # Percentiles, not min/max: a few offices carry coordinates in the wrong state.
        self.boxes = {state: _robust_box(points) for state, points in by_state.items()}
        self.centres = {state: _median(points) for state, points in by_state.items()}

    def locate(self, address: str, state: str, use_pincode: bool = True):
        """(lat, lng, method) for [address] in [state], or None. Rules in spec order."""
        state = state_key(state)
        upper = address.upper()
        candidates = []
        if use_pincode:
            pins = ["".join(m) for m in _PINCODE.findall(address)]
            candidates += [(self.pins.get(p), "pincode") for p in reversed(pins)]
            candidates += [(self.prefixes.get(p[:5]), "pincode_prefix") for p in reversed(pins)]
        districts = self.districts.get(state, {})
        for match in _DISTRICT_WORD.finditer(upper):
            word = match.group(1) or match.group(2)
            close = difflib.get_close_matches(word, districts, n=1, cutoff=0.75)
            candidates.append((districts.get(close[0]) if close else None, "district_word"))
        words = set(re.findall(r"[A-Z]{4,}", upper))
        named = [d for d in districts if re.search(rf"{re.escape(d)}", upper)]
        candidates.append((districts.get(max(named, key=len)) if named else None, "district_name"))
        fuzzy = next((c for w in sorted(words - _GENERIC)
                      for c in difflib.get_close_matches(w, districts, n=1, cutoff=0.85)), None)
        candidates.append((districts.get(fuzzy) if fuzzy else None, "district_fuzzy"))
        alias = next((_CITY_ALIASES[w] for w in sorted(words) if w in _CITY_ALIASES), None)
        candidates.append((districts.get(alias) if alias else None, "city_alias"))
        towns = self.towns.get(state, {})
        named_towns = sorted((w for w in words if len(w) >= 5 and w not in _GENERIC and w in towns),
                             key=len, reverse=True)
        clear = [w for w in named_towns if _spread_km(towns[w]) <= _TOWN_SPREAD_KM]
        candidates.append((towns.get(clear[0]) if clear else None, "town"))
        box = self.boxes.get(state)
        small = box is not None and km((box[0], box[2]), (box[1], box[3])) < _SMALL_STATE_KM
        candidates.append(([self.centres[state]] if small else None, "state_centre"))
        for points, method in candidates:
            if points:
                lat, lng = _median(points)
                if self._inside(state, lat, lng):
                    return round(lat, 5), round(lng, 5), method
        return None

    def _inside(self, state: str, lat: float, lng: float) -> bool:
        box = self.boxes.get(state)
        return box is not None and box[0] <= lat <= box[1] and box[2] <= lng <= box[3]


def _median(points: list) -> tuple[float, float]:
    return statistics.median(p[0] for p in points), statistics.median(p[1] for p in points)


def _robust_box(points: list) -> list[float]:
    """The 1st–99th percentile box of [points], widened by 0.1 degree."""
    lats = sorted(p[0] for p in points)
    lngs = sorted(p[1] for p in points)
    lo, hi = int(len(points) * 0.01), max(int(len(points) * 0.99) - 1, 0)
    return [lats[lo] - 0.1, lats[hi] + 0.1, lngs[lo] - 0.1, lngs[hi] + 0.1]


def _spread_km(points: list) -> float:
    """Median distance of [points] from their median point."""
    centre = _median(points)
    return statistics.median(km(centre, p) for p in points)


def km(a: tuple[float, float], b: tuple[float, float]) -> float:
    """Great-circle distance in km (same formula as the app's haversine.dart)."""
    dlat, dlng = math.radians(b[0] - a[0]), math.radians(b[1] - a[1])
    h = math.sin(dlat / 2) ** 2 + math.cos(math.radians(a[0])) * math.cos(math.radians(b[0])) * math.sin(dlng / 2) ** 2
    return 6371 * 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h))


def _directory_rows() -> list[dict]:
    if not DIRECTORY.exists():
        DIRECTORY.parent.mkdir(parents=True, exist_ok=True)
        request = urllib.request.Request(DIRECTORY_URL, headers={"User-Agent": "EcoBot data build"})
        with urllib.request.urlopen(request, timeout=120) as response:
            DIRECTORY.write_bytes(response.read())
    digest = hashlib.sha256(DIRECTORY.read_bytes()).hexdigest()
    if digest != DIRECTORY_SHA256:
        sys.exit(f"{DIRECTORY} has SHA-256 {digest}, expected {DIRECTORY_SHA256}; delete it to re-download")
    with open(DIRECTORY, encoding="utf-8", errors="replace", newline="") as f:
        return list(csv.DictReader(f))


def _accuracy_check(gazetteer: Gazetteer, recyclers: list[dict]) -> None:
    """Re-locates rows that print a pincode without it, and reports the distance."""
    distances = []
    for row in recyclers:
        exact = gazetteer.pins.get(row["pincode"])
        if not exact:
            continue
        truth = _median(exact)
        found = gazetteer.locate(_PINCODE.sub(" ", row["address"]), row["state"], use_pincode=False)
        distances.append(km(truth, found[:2]) if found else math.inf)
    placed = [d for d in distances if d != math.inf]
    within = sum(1 for d in distances if d <= 50)
    print(f"accuracy check (rows that print a pincode, located without it; may not be typical): "
          f"n={len(distances)}, placed {len(placed)}, median {statistics.median(placed):.1f} km, "
          f"within 50 km {within}/{len(distances)} = {within / len(distances):.0%}")


def main() -> None:
    gazetteer = Gazetteer(_directory_rows())
    with open(RECYCLERS, encoding="utf-8", newline="") as f:
        recyclers = list(csv.DictReader(f))
    placed = []
    for row in recyclers:
        found = gazetteer.locate(row["address"], row["state"])
        if found is None:
            continue
        lat, lng, method = found
        placed.append({
            "name": row["name"], "address": row["address"], "city": row["state"],
            "pincode": row["pincode"], "latitude": lat, "longitude": lng,
            "accepted_categories": json.dumps(["e_waste"]), "operating_hours": "", "contact": "",
            "source": row["source"], "source_date": row["source_date"], "geo_method": method,
        })
    with open(OUT, "w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(placed[0]))
        writer.writeheader()
        writer.writerows(placed)
    share = len(placed) / len(recyclers)
    print(f"placed {len(placed)} of {len(recyclers)} = {share:.1%}")
    _accuracy_check(gazetteer, recyclers)


if __name__ == "__main__":
    main()
