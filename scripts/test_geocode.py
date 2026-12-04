"""Tests for scraping/geocode_facilities.py on a small made-up directory."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scraping"))

from geocode_facilities import Gazetteer  # noqa: E402


def office(name, pincode, district, state, lat, lng):
    return {"OfficeName": name, "Pincode": pincode, "District": district,
            "StateName": state, "Latitude": str(lat), "Longitude": str(lng)}


ROWS = [
    office("Kadi S.O", "382715", "MAHESANA", "GUJARAT", 23.30, 72.33),
    office("Mahesana H.O", "384001", "MAHESANA", "GUJARAT", 23.60, 72.38),
    office("Naroda S.O", "382330", "AHMADABAD", "GUJARAT", 23.07, 72.66),
    # An "Industrial Estate" office: an everyday address word, never a place on its own.
    office("Industrial Estate S.O", "380001", "AHMADABAD", "GUJARAT", 23.02, 72.58),
    office("Gopalpur B.O", "380002", "AHMADABAD", "GUJARAT", 23.0, 72.5),
    office("Gopalpur B.O", "384002", "MAHESANA", "GUJARAT", 24.2, 72.0),
    # Offices across the state, so Gujarat has its real extent (not a "small state").
    office("Bhuj H.O", "370001", "KACHCHH", "GUJARAT", 23.25, 69.67),
    office("Surat H.O", "395001", "SURAT", "GUJARAT", 21.17, 72.83),
    office("Vapi S.O", "396191", "VALSAD", "GUJARAT", 20.37, 72.90),
    office("Pune City H.O", "411001", "PUNE", "MAHARASHTRA", 18.52, 73.85),
]
GAZETTEER = Gazetteer(ROWS)


def test_an_exact_pincode_wins_over_a_district():
    lat, lng, method = GAZETTEER.locate("GIDC, Kadi, Distt: Ahmedabad- 382715", "Gujarat")
    assert method == "pincode"
    assert (lat, lng) == (23.30, 72.33)


def test_a_misspelt_district_after_dist_is_found():
    _, _, method = GAZETTEER.locate("Plot No. 56, G.I.D.C., Gozariya, Tal & Distt; Mehsana", "Gujarat")
    assert method == "district_word"


def test_a_generic_word_places_nothing():
    assert GAZETTEER.locate("Plot 5, Industrial Area", "Gujarat") is None


def test_an_ambiguous_town_places_nothing():
    # Two Gopalpur offices about 150 km apart: the town alone is not trusted.
    assert GAZETTEER.locate("Survey 12, Gopalpur", "Gujarat") is None


def test_a_point_outside_the_state_is_refused():
    # 411001 is a Pune pincode, but the row says Gujarat.
    assert GAZETTEER.locate("Shop 4, Camp - 411001", "Gujarat") is None


def test_nothing_known_returns_none():
    assert GAZETTEER.locate("Shop 4, Main Bazaar", "Kerala") is None
