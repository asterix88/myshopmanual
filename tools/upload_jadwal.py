#!/usr/bin/env python3
"""Upload the Daily Inspection schedule (jadwal.xlsx): which units are inspected on which day.

One sheet per section, named TRACK, WHEEL or SUPPORT (a longer name such as
"SCHEDULE INSPECTION TRACK" works too). In each sheet a header row has the
seven days, in English or Indonesian, any order:

    SENIN | SELASA | RABU | KAMIS | JUMAT | SABTU | MINGGU
    E51230  E51228   E2028  ...

and the unit codes go under each day. A unit may be on more than one day.
Empty cells are skipped. The app shows the units of today in Daily
Inspection > Jadwal.

The file replaces the whole schedule on the server: a section left out of
the file has no schedule afterwards.

Needs ADMIN_CODE (the server's admin code, the GitHub secret OWNER_CODE),
set in r2-keys.bat.

    python tools/upload_jadwal.py jadwal.xlsx
    python tools/upload_jadwal.py jadwal.xlsx --dry-run   # only check the file
"""

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

SERVER = os.environ.get("AI_SERVER_URL", "https://ai.mymanual.my.id").rstrip("/")

SECTIONS = ("TRACK", "WHEEL", "SUPPORT")

# Monday = 0, as the server and the app count.
DAYS = {
    0: ("senin", "monday", "sen", "mon"),
    1: ("selasa", "tuesday", "sel", "tue"),
    2: ("rabu", "wednesday", "rab", "wed"),
    3: ("kamis", "thursday", "kam", "thu"),
    4: ("jumat", "jum'at", "friday", "jum", "fri"),
    5: ("sabtu", "saturday", "sab", "sat"),
    6: ("minggu", "sunday", "min", "sun"),
}
DAY_NAMES = ("Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu", "Minggu")


def unit_key(text: str) -> str:
    """"e-51 38" -> "E5138", as the server compares unit codes."""
    return re.sub(r"[\s.\-]", "", text.upper())


def cell_text(value) -> str:
    if value is None:
        return ""
    if isinstance(value, float) and value.is_integer():
        value = int(value)
    return str(value).strip()


def day_of(cell: str):
    name = " ".join(cell.split()).lower()
    return next((d for d, names in DAYS.items() if name in names), None)


def section_of(sheet_name: str):
    upper = sheet_name.upper()
    return next((s for s in SECTIONS if s in upper), None)


def parse_sheet(rows: list[list[str]]):
    """Seven lists of unit codes (Monday first), or None and the problem."""
    for i, row in enumerate(rows):
        columns = {}
        for c, cell in enumerate(row):
            d = day_of(cell)
            if d is not None and d not in columns.values():
                columns[c] = d
        if len(columns) < 7:
            continue
        days = [[] for _ in range(7)]
        for below in rows[i + 1:]:
            for c, d in columns.items():
                unit = unit_key(below[c]) if c < len(below) else ""
                if unit and unit not in days[d]:
                    days[d].append(unit)
        return days, None
    return None, "baris judul SENIN sampai MINGGU tidak ditemukan"


def read_book(path: Path) -> dict[str, list[list[str]]]:
    import openpyxl  # imported here so --help works without it installed

    book = openpyxl.load_workbook(path, read_only=True, data_only=True)
    return {ws.title: [[cell_text(c) for c in row] for row in ws.iter_rows(values_only=True)] for ws in book.worksheets}


def parse(book: dict[str, list[list[str]]]):
    schedule, problems = {}, []
    for name, rows in book.items():
        section = section_of(name)
        if section is None:
            problems.append(f"Sheet '{name}' dilewati: nama sheet harus memuat TRACK, WHEEL atau SUPPORT.")
            continue
        if section in schedule:
            problems.append(f"Sheet '{name}' dilewati: section {section} sudah ada di sheet lain.")
            continue
        days, problem = parse_sheet(rows)
        if days is None:
            problems.append(f"Sheet '{name}': {problem}.")
            continue
        schedule[section] = days
    return schedule, problems


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("file", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    if not args.file.exists():
        print(f"File {args.file} tidak ada.", file=sys.stderr)
        return 1
    schedule, problems = parse(read_book(args.file))
    for p in problems:
        print("PERIKSA  " + p)
    for section, days in schedule.items():
        print(f"{section}: " + ", ".join(f"{DAY_NAMES[d]} {len(units)}" for d, units in enumerate(days)) + " unit")
    if not schedule:
        print("Tidak ada jadwal yang bisa dibaca.", file=sys.stderr)
        return 1
    if args.dry_run:
        return 0

    code = os.environ.get("ADMIN_CODE", "").strip()
    if not code:
        print("ADMIN_CODE belum diisi di r2-keys.bat (kode admin = secret OWNER_CODE di GitHub).", file=sys.stderr)
        return 1
    request = urllib.request.Request(
        f"{SERVER}/inspection/schedule",
        data=json.dumps({"schedule": schedule}).encode(),
        headers={"content-type": "application/json", "authorization": f"Bearer {code}", "User-Agent": "MyManual-update"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            result = json.load(response)
    except urllib.error.HTTPError as e:
        try:
            message = json.load(e).get("message", "")
        except Exception:
            message = ""
        print(f"Server menolak ({e.code}) {message}", file=sys.stderr)
        return 1
    except OSError as e:
        print(f"Tidak bisa menghubungi server: {e}", file=sys.stderr)
        return 1
    for p in result.get("problems", []):
        print("PERIKSA  " + p)
    print("Tersimpan: " + ", ".join(f"{s} {n} unit" for s, n in result.get("units", {}).items()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
