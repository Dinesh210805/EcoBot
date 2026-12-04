"""Parses CPCB's list of authorised e-waste dismantlers/recyclers into data/cpcb_recyclers.csv.

Usage: python scraping/parse_cpcb_recyclers.py

- Contract: prints "<n> recyclers" and writes one row per entry of the PDF's table:
  name, address, state, pincode (may be empty), source, source_date.
- Fails: a download whose SHA-256 differs from SOURCE_SHA256 stops the run before parsing.
- Reads: SOURCE_URL, cached at data/raw/cpcb/e_waste_recyclers_2023-06-08.pdf.
- Writes: data/cpcb_recyclers.csv.
- Change together: scraping/geocode_facilities.py reads the CSV this writes.
"""
from __future__ import annotations

import csv
import hashlib
import re
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE_URL = "https://www.ndmc.gov.in/pdf/cpcb_approved_list_of_e-waste_recyclers_dismantler.pdf"
SOURCE_SHA256 = "d1415dd76c4c4eca7250a5c547ed0a740ca8884221d0ae2ee9e612fa4b2f12f9"
SOURCE_NAME = "CPCB authorised e-waste dismantlers/recyclers list"
SOURCE_DATE = "2023-06-08"
PDF = ROOT / "data" / "raw" / "cpcb" / "e_waste_recyclers_2023-06-08.pdf"
OUT = ROOT / "data" / "cpcb_recyclers.csv"

# Columns of the PDF table: 1 state, 3 serial number within the state, 4–6 name and address.
_STATE, _SERIAL, _TEXT = 1, 3, slice(4, 7)
_PINCODE = re.compile(r"(?<!\d)([1-8]\d{2})\s?(\d{3})(?!\d)")
_NAME_END = re.compile(r"(?i)\b(?:pvt\.?\s*ltd\b\.?|limited|ltd\b\.?)")
# Words that start an address when the name has no comma after it.
_ADDRESS_START = re.compile(r"(?i)\b(?:plot|khasra|shed|survey|sy\.|gat|gut|house|vill\.|village)\b")


def entries_from_rows(rows: list[list[str | None]]) -> list[dict]:
    """Table rows → entries of {"state", "text"}; continuation rows join the entry above."""
    entries: list[dict] = []
    state = None
    for raw in rows:
        row = [(cell or "").strip() for cell in raw]
        if len(row) < 7:
            continue
        if row[_STATE] and not row[_STATE].startswith("State"):
            state = " ".join(row[_STATE].split())
        text = " ".join(" ".join(cell for cell in row[_TEXT] if cell).split())
        if row[_SERIAL].isdigit():
            entries.append({"state": state, "text": text})
        elif entries and text:
            entries[-1]["text"] = f"{entries[-1]['text']} {text}"
    return entries


def split_name(text: str) -> tuple[str, str]:
    """Entry text → (name, address). Drops "M/s." and a trailing capacity number.

    Example: "M/s. Green Waves, Sy. No. 43/1, Gajuwaka 480" → ("Green Waves", "Sy. No. 43/1, Gajuwaka").
    """
    text = re.sub(r"^M/s\.?\s*", "", text.strip(), flags=re.I)
    if not re.search(r"\d{3}\s?\d{3}$", text):  # a trailing pincode stays
        text = re.sub(r"\s+\d[\d,.]*$", "", text)
    # The name ends at the first of: "Ltd." (or similar), a comma, an address word.
    ends = [len(text)]
    company = _NAME_END.search(text)
    if company:
        ends.append(company.end())
    if "," in text:
        ends.append(text.index(","))
    address = _ADDRESS_START.search(text)
    if address and address.start() > 0:
        ends.append(address.start())
    cut = min(ends)
    return text[:cut].strip(" ,"), text[cut:].strip(" ,.;-")


def pincode_of(text: str) -> str:
    """The last 6-digit Indian pincode in [text] (halves may be spaced), or ""."""
    found = _PINCODE.findall(text)
    return "".join(found[-1]) if found else ""


def _download() -> bytes:
    if not PDF.exists():
        PDF.parent.mkdir(parents=True, exist_ok=True)
        request = urllib.request.Request(SOURCE_URL, headers={"User-Agent": "EcoBot data build"})
        with urllib.request.urlopen(request, timeout=60) as response:
            PDF.write_bytes(response.read())
    data = PDF.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    if digest != SOURCE_SHA256:
        sys.exit(f"{PDF} has SHA-256 {digest}, expected {SOURCE_SHA256}; delete it to re-download")
    return data


def _table_rows() -> list[list[str | None]]:
    import pdfplumber

    _download()
    rows: list[list[str | None]] = []
    with pdfplumber.open(PDF) as pdf:
        for page in pdf.pages:
            for table in page.extract_tables():
                rows.extend(table)
    return rows


def main() -> None:
    entries = entries_from_rows(_table_rows())
    for entry in entries:
        if not entry["state"] or not split_name(entry["text"])[0]:
            sys.exit(f"entry without a name or state: {entry}")
    with open(OUT, "w", encoding="utf-8", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["name", "address", "state", "pincode", "source", "source_date"])
        for entry in entries:
            name, address = split_name(entry["text"])
            writer.writerow([name, address, entry["state"], pincode_of(entry["text"]),
                             SOURCE_NAME, SOURCE_DATE])
    print(f"{len(entries)} recyclers")


if __name__ == "__main__":
    main()
