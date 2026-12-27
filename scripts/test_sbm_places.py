"""Tests for scraping/build_sbm_places.py and the places file it writes."""
import csv
import math
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scraping"))

from build_sbm_places import OUT, place_rows  # noqa: E402

MRF = "Material Recovery Facility (MRF)"


def row(**changes):
    return {"site_name": "Ukkadam MRF", "site_type": MRF, "state": "Tamil Nadu", "district": "Coimbatore",
            "ulb_name": "Coimbatore (M Corp.)", "ward_name": "76", "remark": None,
            "latitude": 10.99, "longitude": 76.96, **changes}


def test_a_place_keeps_its_name_and_gets_a_readable_address():
    (place,), _ = place_rows([row()])
    assert place["name"] == "Ukkadam MRF"
    assert place["address"] == "Ward 76, Coimbatore, Tamil Nadu"
    assert place["accepted_categories"] == '["dry_waste"]'


@pytest.mark.parametrize("name", ["R. Kumar", "Material Recovery Facility-1", "MRF", "Gandhi Street", ""])
def test_a_name_that_says_nothing_becomes_the_kind(name):
    (place,), _ = place_rows([row(site_name=name)])
    assert place["name"] == "Dry waste centre"


def test_kinds_map_to_what_they_accept():
    rows, _ = place_rows([row(site_type="C & D Collection Points"),
                          row(site_type="Domestic Hazardous/Sanitary Treatment Facilities")])
    assert {r["accepted_categories"] for r in rows} == {'["construction"]', '["hazardous", "sanitary"]'}


@pytest.mark.parametrize("change", [
    {"site_type": "Dumpsite"}, {"site_type": "Hotels & Restaurants"}, {"site_type": None},
    {"remark": "Rejected due to double uploaded"}, {"remark": "duplicate entry"},
    {"latitude": 0.0}, {"longitude": None},
])
def test_rows_that_would_mislead_are_dropped(change):
    rows, dropped = place_rows([row(**change)])
    assert rows == []
    assert sum(dropped.values()) == 1


def test_the_same_spot_is_one_place_and_the_real_name_wins():
    rows, _ = place_rows([row(site_name="R. Kumar"), row(latitude=10.99001)])
    assert [r["name"] for r in rows] == ["Ukkadam MRF"]


def _km(lat1, lng1, lat2, lng2):
    p1, p2 = math.radians(lat1), math.radians(lat2)
    a = (math.sin((p2 - p1) / 2) ** 2
         + math.cos(p1) * math.cos(p2) * math.sin(math.radians(lng2 - lng1) / 2) ** 2)
    return 12742 * math.asin(math.sqrt(a))


@pytest.mark.parametrize("city, lat, lng, at_least", [
    ("Chennai", 13.06, 80.24, 200), ("Bengaluru", 12.97, 77.59, 100), ("Hyderabad", 17.40, 78.47, 120),
    ("Coimbatore", 11.01, 76.97, 35), ("Puducherry", 11.93, 79.81, 15),
])
def test_the_five_cities_have_places_within_25_km(city, lat, lng, at_least):
    with open(OUT, encoding="utf-8", newline="") as f:
        near = [r for r in csv.DictReader(f)
                if _km(lat, lng, float(r["latitude"]), float(r["longitude"])) <= 25]
    assert len(near) >= at_least, f"{city}: {len(near)}"
