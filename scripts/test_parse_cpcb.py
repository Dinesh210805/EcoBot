"""Tests for scraping/parse_cpcb_recyclers.py, with rows copied from the real CPCB PDF table."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scraping"))

from parse_cpcb_recyclers import entries_from_rows, pincode_of, split_name  # noqa: E402

N = None
ROWS = [
    ["Sl.\nNo", "State", "Number of\nAuthorised", "", "Name & Address", N, N, "Installed", "x", "y", ""],
    ["1", "Andhra\nPradesh", "10", "1", "", "M/s. Green Waves Environmental Solution, Sy.", "", "480", "44002.5", N, ""],
    [N, N, N, N, N, "No. 43/1, Mindi (V), Gajuwaka (M),", N, N, N, N, N],
    [N, N, N, N, N, "Visakhapatnam District.", N, N, N, N, N],
    [N, N, N, "2", "", "M/s. Apna Bhoomi E-Waste Management", "", "300", N, N, ""],
    [N, N, N, N, N, "Services, Kusalapuram (V), Srikakulam District. - 532 005", N, N, N, N, N],
    ["2", "Assam", "1", "1", "", "M/s. United Global Trust, F-5, Zoo Road", "", "9", N, N, ""],
]


def test_continuation_rows_join_and_state_carries_down():
    entries = entries_from_rows(ROWS)
    assert [e["state"] for e in entries] == ["Andhra Pradesh", "Andhra Pradesh", "Assam"]
    assert entries[0]["text"] == (
        "M/s. Green Waves Environmental Solution, Sy. No. 43/1, Mindi (V), "
        "Gajuwaka (M), Visakhapatnam District."
    )
    assert entries[1]["text"].endswith("Srikakulam District. - 532 005")


def test_split_name_at_the_first_comma():
    assert split_name("M/s. Green Waves Environmental Solution, Sy. No. 43/1, Gajuwaka") == (
        "Green Waves Environmental Solution",
        "Sy. No. 43/1, Gajuwaka",
    )


def test_split_name_after_ltd_without_a_comma():
    assert split_name("M/s. Green Vortex Waste Management Pvt Ltd.Plot No 177, Sector 7, IMT Manesar") == (
        "Green Vortex Waste Management Pvt Ltd.",
        "Plot No 177, Sector 7, IMT Manesar",
    )


def test_split_name_drops_a_trailing_capacity_but_keeps_a_pincode():
    assert split_name("S K Enterprises, Hindustan Market, Dist. Thane 300")[1] == (
        "Hindustan Market, Dist. Thane"
    )
    assert split_name("Basant Clean Enviro Ltd., GIDC, Kadi, Gujarat- 382715")[1] == (
        "GIDC, Kadi, Gujarat- 382715"
    )


def test_pincode_of():
    assert pincode_of("Srikakulam District. - 532 005") == "532005"
    assert pincode_of("Plot No. 42, Autonagar") == ""
    assert pincode_of("Bangalore-74 312") == ""


def test_split_name_at_an_address_word_without_a_comma():
    assert split_name("Making India E-waste recycling management plot no-50 sector-3 meerut") == (
        "Making India E-waste recycling management",
        "plot no-50 sector-3 meerut",
    )
