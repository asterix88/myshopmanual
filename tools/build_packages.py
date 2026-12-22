#!/usr/bin/env python3
"""Build per-unit download packages for MyShopManual.

Input layout (one folder per unit model, PDFs inside), grouped by section
and by the folder (kelompok) the app shows on Home; see sections.py:

    source/
      SECTION TRACK/
        EXCAVATOR/
          PC210/  Shop Manual PC210.pdf, OMM PC210.pdf, Partsbook PC210.pdf
        BULLDOZER/
          D85/    ...
      SECTION WHEEL/
        HD/
          HD785-7/ ...

Unit folders straight in source/ (the layout before sections) still work:
they are section TRACK.

Output layout (what gets uploaded to Cloudflare R2):

    dist/
      catalog.json                  list of units, files, sizes, hashes, versions
      units/PC210/<file>.pdf        the PDFs, saved with object streams (see write_pdf)
      units/PC210/<file>.sqlite     that file's search index + bookmarks

Every file has its own index, so a mechanic can download (and delete) one
manual at a time and search still works over whatever is on the phone.
A unit folder may hold an optional unit.json with display info, e.g.
{"name": "PC210-10M0", "kind": "Excavator"}. PDFs may also sit in
subfolders of a unit folder (source/CAT395/System Diagram/x.pdf): they
belong to that unit, and the subfolder name becomes the file's "group"
("A / B" for a folder inside a folder). The app shows each subfolder as a
folder at the top of the unit page that opens on its own page.

Re-running keeps the previous catalog.json in dist/: units not rebuilt
(with --only) stay listed, and each file keeps its "updated_at" date until
its PDF actually changes. The app uses those dates to show what is new.

Each unit also gets units/<UNIT>/spek.pdf: the pages its manuals bookmark
as bolt torque, refill capacities, standard values and pressures, or the
maintenance schedule (chart and every-N-hours service items), cut
into one small PDF that the app keeps on the phone for its Spek tab (the
catalog's unit "spec" lists those pages). The bookmark titles are matched
with SPEC_SECTIONS below. Service items without bookmarks of their own are
read from the upper-case lines on the interval's pages. A spek-hapus.txt in
the unit folder lists titles (or parts of titles, one per line) to leave
out of that unit's Spek and Servis tabs. The Torsi tab also lists the
shop manuals' remove & install chapters (track roller, engine, ...) under
the manual's own groups; those open in the manual itself. A line hides only a title written
exactly the same (upper/lower case and extra spaces do not matter); end a
line with * to hide every title starting with it.

PDFs with little or no text layer (scans, wiring and hydraulic diagrams)
are shipped too, marked as not searchable: they open and keep their
bookmarks, but search and Tanya AI skip them. Pass --skip-scanned to leave
them out instead.

A folder of single SIS documents (from sis-download.bat, with its
daftar-dokumen.txt) is shipped as ONE manual: its susunan.txt says the
chapters, groups and documents, which become the manual's bookmarks
(see susunan.py; update.bat writes a first susunan.txt when there is none).

When Tesseract OCR is installed on the PC, such a PDF is read with OCR
first: the recognised text goes into that file's search index (the PDF
itself is shipped unchanged), so Cari and Nyel AI can use it. OCR is slow,
about a second or two per page, so the result is cached in
dist/.ocr/<sha>.json and only redone when the source PDF changes. Pass
--no-ocr to skip it.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

import pymupdf

import susunan
from apl_build import build_apl
from sections import find_units, is_duplicate_problem

# A page with fewer extracted characters than this is treated as image-only.
MIN_CHARS_PER_PAGE = 40
# A PDF is "scanned" when fewer than this share of its pages carry text.
MIN_TEXT_PAGE_RATIO = 0.5

# OCR settings for scanned PDFs (see ocr_pages).
OCR_DPI = 300
OCR_LANG = "eng"
# Where Tesseract puts itself on Windows when installed with the usual installer.
TESSERACT_GUESSES = [
    r"C:\Program Files\Tesseract-OCR\tesseract.exe",
    r"C:\Program Files (x86)\Tesseract-OCR\tesseract.exe",
]

# Spek tab sections and the bookmark titles that belong to them. Keep in
# step with specSections in app/lib/src/specs.dart (used for catalogs built
# before spek.pdf existed).
SPEC_SECTIONS = [
    re.compile(r"tightening torque|torque (table|chart|spec)", re.I),
    re.compile(
        r"(fuel|coolant|lubricant|oil)s?[^/]*capacit|capacit[^/]*(fuel|coolant|lubricant|oil|refill)|refill capacit"
        r"|table of fuel|fuel, coolant and lubricants",
        re.I,
    ),
    re.compile(
        r"standard value|relief (valve|pressure)[^/]*(test|adjust|measur)|pressure[^/]*(test|adjust|setting)"
        r"|testing and adjusting.*pressure",
        re.I,
    ),
]
SPEC_SECTION_TITLES = ["Torsi baut", "Kapasitas oli & cairan", "Nilai standar & tekanan"]

# Remove & install chapters of a shop manual: their pages carry the mounting
# bolt torques of that component. "Removal and installation of track roller
# assembly" (Komatsu) or "Track Roller - Remove and Install" (CAT).
PART_TITLE = [
    re.compile(r"^(?:removal\s+(?:and|&)\s+installation|remove\s+(?:and|&)\s+install|removing\s+and\s+installing)"
               r"\s+(?:of\s+)?(?:the\s+)?(?P<name>.+)$", re.I),
    re.compile(r"^(?P<name>.+?)\s*[-–]\s*remove\s+(?:and|&)\s+install\b.*$", re.I),
]
# Older manuals (D85) name the component alone, with REMOVAL and
# INSTALLATION bookmarks under it.
PART_STEP = re.compile(r"^(?:removal|installation|insyallation)$", re.I)
MAX_PART_PAGES = 40
# Where a chapter's Installation part starts: a heading "Installation",
# "INSTALL TRAVEL MOTOR ASSEMBLY", "METHOD FOR INSTALLING ...", or "Carry out
# installation in the reverse order ...". Torsi opens there and marks only
# the torque values from there on (Anas, 9 Oct 2026). Install steps alone
# don't count: removal steps say "Install the plug ..." too.
INSTALL_HEADING = re.compile(r"(?:\d+[.)]?\s*)?installation:?", re.I)
INSTALL_UPPER = re.compile(r"(?:INSTALL(?:ATION)?|METHOD FOR INSTALLING)(?: [A-Z0-9][A-Z0-9 ,()/&.\-]*)?")
INSTALL_REVERSE = re.compile(r"^carry out installation in the reverse order", re.I)
# A torque value as manuals print it: "824 – 1,030 Nm {84 – 105 kgm}",
# "98 N·m", "70 lbf ft" (same as torqueValue in the app's viewer). A line
# with only a bare range like "5 to 50 Nm" is a torque wrench in the tools
# table, not a tightening torque.
TORQUE_VALUE = re.compile(r"\d[\d.,]*\s*(?:[-–~]\s*\d[\d.,]*\s*)?"
                          r"(?:N\s*[·.•]?\s*m|kgf?\s*[·.•]?\s*m|lbf?\s*[·.•]?\s*ft)(?![a-z])", re.I)
TOOL_RANGE = re.compile(r"^[\d.,]+\s*(?:to|[-–~])\s*[\d.,]+\s*N\s*[·.•]?\s*m$", re.I)
# Servis tab: bookmarks of the maintenance schedule. "EVERY 500 HOURS
# SERVICE" opens a tab HM 500 listing the items under it; the schedule chart
# itself shows on every tab.
SERVICE_INTERVAL = re.compile(
    r"\b(?:every|initial)?\s*([\d.,]{3,7})\s*(?:hours?|hrs?|h|hm|smr)\b[^/]*?\b(?:service|maintenance)\b", re.I)
SERVICE_CHART = re.compile(
    r"maintenance (?:schedule|interval)s?(?: chart| table| list)?$|periodic maintenance (?:chart|table|schedule)"
    r"|maintenance (?:chart|table)", re.I)
# Pages kept per maintenance item, and for an interval's own heading page.
MAX_SERVICE_ITEM_PAGES = 10
# Caterpillar OMMs (merged from SIS documents, see susunan.py) have one
# document "Maintenance Interval Schedule" listing the items per interval:
# "Every 500 Service Hours", "Initial 500 Service Hours", "Every 3 Years",
# "When Required". Each item is the title of a document in the same OMM.
CAT_SCHEDULE = re.compile(r"^Maintenance Interval Schedule\b", re.I)
CAT_INTERVAL = re.compile(
    r"^(?:(?P<kind>Every|Initial)\s+(?P<hours>\d[\d ]*)\s+Service Hours\b.*"
    r"|Every\s+(?P<years>\d+)\s+Years?|(?P<required>When Required))$", re.I)
# Page header / footer lines SIS prints on every page.
CAT_FOOTER = re.compile(r"^(?:PAP-|SMCS|i\d+$|M\d{7}$|©|\d{4}/\d\d/\d\d$|\d\d:\d\d|\d\d/\d\d/\d{4}$"
                        r"|Maintenance Interval Schedule \()", re.I)
# Sort keys (hours) for the intervals without hours: after every hour tab.
CAT_HOURS_PER_YEAR = 8760
CAT_WHEN_REQUIRED = 1_000_000
# Manuals without bookmarks for the items under "EVERY 250 HOURS SERVICE"
# (D155A-6, D375A-6 OMM): the items are the upper-case lines on those pages
# that start with one of these words, e.g. "REPLACE FUEL PRE-FILTER CARTRIDGE".
SERVICE_ITEM_LINE = re.compile(
    r"^(?:CHECK|REPLACE|CHANGE|CLEAN|DRAIN|GREASE|GREASING|LUBRICAT\w*|ADJUST|INSPECT|WASH|ADD|TIGHTEN|MEASURE"
    r"|METHOD|BLEED|TEST|OVERHAUL|REFILL|REMOVE)\b")
SERVICE_ITEM_STOP = re.compile(r"^(?:WARNING|NOTICE|CAUTION|DANGER|REMARK|NOTE)\b")
# Bookmark titles listed in this file in a unit folder (one per line, any part
# of the title) are left out of that unit's Spek and Servis tabs.
SPEC_EXCLUDE_FILE = "spek-hapus.txt"
# Components left out of the Torsi tab, per unit folder: {"PC210-1OMO":
# ["Group|Component", ...]}, as chosen on the Torsi checklist page.
TORSI_HIDDEN_FILE = Path(__file__).with_name("torsi-pilihan.json")

# A matched bookmark takes its pages up to the next bookmark at its level or
# above, but never more than this many.
MAX_SPEC_PAGES = 40

DOC_TYPES = [
    ("shop_manual", re.compile(r"shop\s*manual|\bsm\b|\bsen\d", re.I)),
    # "Operation", but not Caterpillar's "Systems Operation".
    ("omm", re.compile(r"\bomm\b|(?<!system )(?<!systems )operation|\bpen\d", re.I)),
    ("partsbook", re.compile(r"part|\bpb\b", re.I)),
]


def guess_doc_type(name: str) -> str:
    for doc_type, pattern in DOC_TYPES:
        if pattern.search(name):
            return doc_type
    return "other"


def sha256_of(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def slugify(name: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]+", "_", name).strip("_")


def extract(pdf_path: Path) -> tuple[list[str], list[list], list[list]]:
    """Per-page text, the PDF's own bookmarks as [level, title, page], and
    the page sizes (see [page_size_runs])."""
    with pymupdf.open(pdf_path) as doc:
        pages = [page.get_text("text") for page in doc]
        toc = [[lvl, title.strip(), page] for lvl, title, page in doc.get_toc()]
        sizes = page_size_runs([(page.rect.width, page.rect.height) for page in doc])
    return pages, toc, sizes


def page_size_runs(sizes: list[tuple[float, float]]) -> list[list]:
    """Page sizes (as shown, rotation applied) as [count, width, height]
    runs: equal neighbours share one run, so a manual of 1,700 A4 pages is
    one short line. The app lays every page out from these before PDFium
    has measured them, so pages don't jump while the manual opens."""
    runs: list[list] = []
    for width, height in sizes:
        w, h = round(width, 1), round(height, 1)
        if runs and runs[-1][1] == w and runs[-1][2] == h:
            runs[-1][0] += 1
        else:
            runs.append([1, w, h])
    return runs


def is_scanned(pages: list[str]) -> bool:
    if not pages:
        return True
    text_pages = sum(1 for t in pages if len(t.strip()) >= MIN_CHARS_PER_PAGE)
    return text_pages / len(pages) < MIN_TEXT_PAGE_RATIO


def find_tesseract() -> str | None:
    """The Tesseract OCR program, when it is installed on this PC."""
    found = shutil.which("tesseract")
    if found:
        return found
    return next((p for p in TESSERACT_GUESSES if Path(p).exists()), None)


def ocr_page(exe: str, png: Path) -> str:
    """The text Tesseract reads from one rendered page."""
    done = subprocess.run(
        [exe, str(png), "stdout", "-l", OCR_LANG],
        capture_output=True, text=True, errors="replace",
        env={**os.environ, "OMP_THREAD_LIMIT": "1"},
    )
    if done.returncode != 0:
        raise RuntimeError(done.stderr.strip().splitlines()[-1] if done.stderr.strip() else "tesseract gagal")
    return done.stdout


def ocr_pages(pdf: Path, pages: list[str], exe: str, cache_dir: Path, label: str, source_sha: str) -> list[str]:
    """pages with the image-only ones replaced by what OCR reads from them.

    The PDF is not changed; only the search index gets the text. Results are
    cached per source PDF (source_sha, see source_of), because OCR takes a
    second or two per page.
    """
    cache = cache_dir / f"{source_sha[:16]}.json"
    if cache.exists():
        try:
            cached = json.loads(cache.read_text(encoding="utf-8"))
        except (ValueError, OSError):
            cached = None
        if isinstance(cached, list) and len(cached) == len(pages):
            print(f"  OCR dari cache: {label}")
            return cached

    todo = [i for i, text in enumerate(pages) if len(text.strip()) < MIN_CHARS_PER_PAGE]
    print(f"  OCR {len(todo)} halaman: {label} (kira-kira {len(todo) * 1.5 / 60:.0f} menit)")
    out = list(pages)
    started = time.time()
    with pymupdf.open(pdf) as doc, tempfile.TemporaryDirectory() as tmp:
        png = Path(tmp) / "page.png"
        for done, i in enumerate(todo, start=1):
            doc[i].get_pixmap(dpi=OCR_DPI).save(png)
            try:
                out[i] = ocr_page(exe, png)
            except RuntimeError as err:
                print(f"    halaman {i + 1} gagal di-OCR: {err}")
            if done % 25 == 0 or done == len(todo):
                print(f"    {done}/{len(todo)} halaman, {time.time() - started:.0f}s")
    cache_dir.mkdir(parents=True, exist_ok=True)
    cache.write_text(json.dumps(out), encoding="utf-8")
    return out


def write_index(path: Path, title: str, doc_type: str, pages: list[str],
                toc: list[list], searchable: bool, sizes: list[list] | None = None) -> None:
    path.unlink(missing_ok=True)
    db = sqlite3.connect(path)
    db.executescript(
        """
        CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        -- The PDF's own bookmarks, kept so search results can say which
        -- section a hit is in.
        CREATE TABLE toc (
          seq INTEGER PRIMARY KEY,
          level INTEGER NOT NULL,
          title TEXT NOT NULL,
          page INTEGER NOT NULL
        );
        -- One row per PDF page; page is stored but not tokenized.
        CREATE VIRTUAL TABLE pages USING fts5(
          page UNINDEXED,
          text,
          tokenize = 'unicode61 remove_diacritics 2'
        );
        """
    )
    db.executemany(
        "INSERT INTO meta VALUES (?, ?)",
        [("schema", "1"), ("title", title), ("type", doc_type),
         ("page_count", str(len(pages))), ("searchable", str(int(searchable))),
         *([("page_sizes", json.dumps(sizes, separators=(",", ":")))] if sizes else [])],
    )
    db.executemany("INSERT INTO toc (level, title, page) VALUES (?, ?, ?)", toc)
    if searchable:
        db.executemany(
            "INSERT INTO pages (page, text) VALUES (?, ?)",
            ((n, text) for n, text in enumerate(pages, start=1)),
        )
        db.execute("INSERT INTO pages(pages) VALUES ('optimize')")
    db.commit()
    db.execute("VACUUM")
    db.close()


def index_content(path: Path) -> str:
    """A fingerprint of what a search index holds. The file's bytes also
    depend on the SQLite version that wrote it (a PC and the server build
    differ), so the bytes alone can't tell whether anything changed."""
    h = hashlib.sha256()
    db = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    try:
        for table, order in (("meta", "key"), ("toc", "seq"), ("pages", "rowid")):
            for row in db.execute(f"SELECT * FROM {table} ORDER BY {order}"):
                h.update(json.dumps(row, ensure_ascii=False).encode())
            h.update(b"\0")
    finally:
        db.close()
    return h.hexdigest()


def update_index(path: Path, before: dict | None, *args) -> None:
    """write_index, keeping the last run's file (before = its catalog
    "index" entry) when the new one holds the same content, so its sha256
    stays the same and phones see no new version."""
    if not (before and path.exists() and sha256_of(path) == before["sha256"]):
        write_index(path, *args)
        return
    fresh = path.with_name(path.name + ".new")
    write_index(fresh, *args)
    if index_content(fresh) == index_content(path):
        fresh.unlink()
    else:
        fresh.replace(path)


def spec_ranges(toc: list[list], page_count: int) -> list[tuple[int, str, int, int]]:
    """(section, title, first page, last page) for each bookmark in [toc]
    that names a spec page, pages counted from 1; each title and page once."""
    found, seen = [], set()
    for i, (level, title, page) in enumerate(toc):
        title = " ".join(title.split())
        if page < 1 or page > page_count:
            continue
        for section, pattern in enumerate(SPEC_SECTIONS):
            if not pattern.search(title) or (section, title.lower(), page) in seen:
                continue
            seen.add((section, title.lower(), page))
            last = page_count
            for next_level, _, next_page in toc[i + 1:]:
                if next_level <= level and next_page > page:
                    last = next_page - 1
                    break
            found.append((section, title, page, min(last, page + MAX_SPEC_PAGES - 1)))
    return found


def _part_name(title: str) -> str | None:
    """'Removal and installation of track roller assembly' -> 'Track roller'."""
    for pattern in PART_TITLE:
        m = pattern.match(title)
        if m:
            return _clean_part_name(m.group("name"))
    return None


def _clean_part_name(name: str) -> str | None:
    """'SUPPLY PUMP ASSEMBLY (RIGHT BANK)' -> 'SUPPLY PUMP': one entry for
    both banks, without "assembly"."""
    name = re.sub(r"\s*\((?:left|right)\s+bank\)", "", name.strip(" .:"), flags=re.I)
    name = re.sub(r"\s+(assembly|assy)$", "", name.strip(), flags=re.I).strip()
    return name[:1].upper() + name[1:] if name else None


def torque_lines(text: str) -> list[str]:
    """The lines of [text] holding a torque value, each once (as the app
    marks them)."""
    found = []
    for line in (text or "").splitlines():
        line = line.strip()
        if TORQUE_VALUE.search(line) and not TOOL_RANGE.match(line) and line not in found:
            found.append(line)
    return found


def part_ranges(toc: list[list], page_count: int, texts: list[str] | None = None) -> list[dict]:
    """The remove & install chapters in [toc], grouped the way the manual
    groups them (the title of the bookmark one level up): one entry per
    group and component, in manual order. With the page [texts], "torque"
    counts the lines with a torque value in the chapter and "marks" lists
    the pages that hold them (the app reads only those)."""
    found, seen = [], set()
    for i, (level, title, page) in enumerate(toc):
        title = " ".join(title.split())
        name = _part_name(title)
        if not name and i + 1 < len(toc) and toc[i + 1][0] == level + 1 and PART_STEP.match(toc[i + 1][1].strip()):
            name = _clean_part_name(title[:1].upper() + title[1:].lower() if title.isupper() else title)
        if not name or page < 1 or page > page_count:
            continue
        group = ""
        for up_level, up_title, _ in reversed(toc[:i]):
            if up_level < level:
                # "50 Undercarriage and frame" -> "Undercarriage and frame"
                group = re.sub(r"^[\d\s.\-]+(?=[A-Za-z])", "", " ".join(up_title.split()))
                break
        if (group.lower(), name.lower()) in seen:
            continue
        seen.add((group.lower(), name.lower()))
        last = min(_section_end(toc, i, page_count), page + MAX_PART_PAGES - 1)
        last = max(page, last)
        install = _install_bookmark(toc, i, page, last)
        if install is None and texts is not None:
            install = install_start(texts, page, last)
        if install is not None:
            page = install
        entry = {"group": group, "name": name, "title": title, "page": page, "last": last}
        if texts is not None:
            counts = {n: len(torque_lines(texts[n - 1])) for n in range(page, min(last, len(texts)) + 1)}
            entry["torque"] = sum(counts.values())
            entry["marks"] = [n for n, c in counts.items() if c]
        found.append(entry)
    return found


def _install_bookmark(toc: list[list], i: int, first: int, last: int) -> int | None:
    """Page of an "Installation" bookmark under chapter i (older manuals)."""
    level = toc[i][0]
    for child_level, child_title, child_page in toc[i + 1:]:
        if child_level <= level:
            break
        if child_level == level + 1 and re.match(r"^ins[ty]allation$", child_title.strip(), re.I) \
                and first <= child_page <= last:
            return child_page
    return None


def install_start(texts: list[str], first: int, last: int) -> int | None:
    """First page of the Installation part of pages [first]..[last]."""
    for n in range(first, min(last, len(texts)) + 1):
        for line in texts[n - 1].splitlines():
            line = " ".join(line.split())
            if INSTALL_HEADING.fullmatch(line) or INSTALL_REVERSE.match(line) \
                    or (len(line) <= 80 and INSTALL_UPPER.fullmatch(line)):
                return n
    return None


def _section_end(toc: list[list], i: int, page_count: int) -> int:
    """Last page of bookmark i: the page before the next bookmark at its
    level or above (or the end of the PDF)."""
    level, _, page = toc[i]
    for next_level, _, next_page in toc[i + 1:]:
        if next_level <= level and next_page > page:
            return next_page - 1
    return page_count


def _is_upper_line(line: str) -> bool:
    return any(c.isalpha() for c in line) and line == line.upper()


def service_items_from_text(texts: list[str], first: int, last: int, hours: int) -> list[dict]:
    """Maintenance items written as upper-case lines on pages [first]..[last]
    (1-based) of [texts], for interval headings without item bookmarks."""
    found, seen = [], set()
    for page in range(first, last + 1):
        if page > len(texts):
            break
        lines = [" ".join(line.split()) for line in texts[page - 1].splitlines()]
        lines = [line for line in lines if line]
        i = 0
        while i < len(lines):
            line = lines[i]
            i += 1
            if not (6 <= len(line) <= 140 and _is_upper_line(line) and SERVICE_ITEM_LINE.match(line)) \
                    or '"' in line or "(PAGE" in line:
                continue
            title = line
            # Long titles wrap onto the next upper-case line(s).
            for _ in range(2):
                if i >= len(lines):
                    break
                nxt = lines[i]
                wraps = title.endswith(",")
                if not (4 <= len(nxt) <= 80 and _is_upper_line(nxt)) or (SERVICE_ITEM_LINE.match(nxt) and not wraps) \
                        or SERVICE_ITEM_STOP.match(nxt) or SERVICE_INTERVAL.search(nxt) or not nxt[0].isalpha():
                    break
                # A lone "-ING" word under a title is a sub-heading ("CHECKING").
                if len(nxt.split()) < 2 and nxt.endswith("ING") and not re.search(r"(,| AND| OF| FOR)$", title):
                    break
                title += " " + nxt
                i += 1
            # "REPLACE", "CHANGE OIL": step headings inside an item.
            if len(title.split()) < 3 and not title.startswith("LUBRICAT"):
                continue
            if title in seen:
                continue
            seen.add(title)
            found.append({"hours": hours, "title": title, "page": page, "item": True})
    for k, e in enumerate(found):
        nxt = found[k + 1]["page"] if k + 1 < len(found) else last
        e["last"] = min(max(e["page"], nxt), e["page"] + MAX_SERVICE_ITEM_PAGES - 1)
    return found


def _title_key(title: str) -> str:
    """"Air Conditioner/Cab Heater Filter - Inspect/Replace" and "Air
    Conditioner cab Heater Filter - Inspect replace" give the same key."""
    return " ".join(re.sub(r"[^a-z0-9]+", " ", title.lower()).split())


def cat_schedule(toc: list[list], page_count: int, texts: list[str]) -> list[dict]:
    """The Servis tabs of a Caterpillar OMM: its Maintenance Interval
    Schedule document (hours 0, shown on every tab), each interval heading
    and the items under it, an item pointing at the OMM document of the
    same title. Several schedules (supplements have their own): the one
    with the most items. Empty when the manual has none."""
    best: list[dict] = []
    for i, (level, title, page) in enumerate(toc):
        if not CAT_SCHEDULE.match(title.strip()) or not 1 <= page <= page_count:
            continue
        last = min(_section_end(toc, i, page_count), page + MAX_SPEC_PAGES - 1)
        # The documents an item can name: those of the same chapter first.
        chapter = next((j for j in range(i, -1, -1) if toc[j][0] == 1), None)
        chapter_end = next((j for j in range(i + 1, len(toc)) if toc[j][0] == 1), len(toc))
        docs = [j for j in range(len(toc)) if j != i and 1 <= toc[j][2] <= page_count]
        if chapter is not None:
            docs.sort(key=lambda j: not chapter < j < chapter_end)
        found = [{"hours": 0, "title": title.strip(), "page": page, "item": False, "last": last}]
        interval = None
        used: set[int] = set()
        for n in range(page, last + 1):
            if n > len(texts):
                break
            for line in texts[n - 1].splitlines():
                line = " ".join(line.split())
                if not line or CAT_FOOTER.match(line):
                    continue
                m = CAT_INTERVAL.match(line)
                if m:
                    if m["required"]:
                        hours, tab = CAT_WHEN_REQUIRED, "Saat perlu"
                    elif m["years"]:
                        hours, tab = int(m["years"]) * CAT_HOURS_PER_YEAR, f"{m['years']} Tahun"
                    else:
                        hours = int(m["hours"].replace(" ", ""))
                        tab = f"Initial {hours}" if m["kind"].lower() == "initial" else None
                    interval = {"hours": hours, **({"tab": tab} if tab else {})}
                    found.append({**interval, "title": line, "page": n, "item": False, "last": n})
                    used = set()
                    continue
                if interval is None or " - " not in line or not line[0].isalpha():
                    continue
                key = _title_key(line)
                match = [j for j in docs if _title_key(toc[j][1]) == key] \
                    or [j for j in docs if _title_key(toc[j][1]).startswith(key + " ")]
                # The same item twice (two filters): the next document of that title.
                j = next((j for j in match if j not in used), match[0] if match else None)
                if j is None:
                    found.append({**interval, "title": line, "page": n, "item": True, "last": n})
                    continue
                used.add(j)
                doc_page = toc[j][2]
                found.append({**interval, "title": line, "page": doc_page, "item": True,
                              "last": min(_section_end(toc, j, page_count), doc_page + MAX_SERVICE_ITEM_PAGES - 1)})
        if sum(e["item"] for e in found) > sum(e["item"] for e in best):
            best = found
    return best


def service_ranges(toc: list[list], page_count: int, texts: list[str] | None = None) -> list[dict]:
    """The maintenance schedule in [toc]: the chart (hours 0) and, for each
    "every N hours service" bookmark, its heading and the items under it,
    each with its first and last page. Items come from child bookmarks, or
    from the page [texts] when the heading has none. A Caterpillar OMM
    comes from its Maintenance Interval Schedule (cat_schedule)."""
    if texts:
        cat = cat_schedule(toc, page_count, texts)
        if cat:
            return cat
    found = []
    for i, (level, title, page) in enumerate(toc):
        title = " ".join(title.split())
        if page < 1 or page > page_count:
            continue
        if SERVICE_CHART.search(title):
            # "MAINTENANCE SCHEDULE" holding a "MAINTENANCE SCHEDULE CHART":
            # keep only the inner one.
            nxt = toc[i + 1] if i + 1 < len(toc) else None
            if nxt and nxt[0] > level and SERVICE_CHART.search(" ".join(nxt[1].split())):
                continue
            found.append({"hours": 0, "title": title, "page": page, "item": False,
                          "last": min(_section_end(toc, i, page_count), page + MAX_SPEC_PAGES - 1)})
            continue
        match = SERVICE_INTERVAL.search(title)
        if not match:
            continue
        try:
            hours = int(re.sub(r"[.,]", "", match.group(1)))
        except ValueError:
            continue
        if hours < 10:
            continue
        children = []
        for j in range(i + 1, len(toc)):
            child_level, child_title, child_page = toc[j]
            if child_level <= level:
                break
            if child_level == level + 1 and 1 <= child_page <= page_count:
                end = _section_end(toc, j, page_count)
                children.append({"hours": hours, "title": " ".join(child_title.split()), "page": child_page,
                                 "item": True, "last": min(end, child_page + MAX_SERVICE_ITEM_PAGES - 1)})
        if not children and texts and re.match(r"every\b", title, re.I):
            children = service_items_from_text(texts, page, _section_end(toc, i, page_count), hours)
        heading_last = children[0]["page"] - 1 if children else _section_end(toc, i, page_count)
        heading_last = max(page, min(heading_last, page + MAX_SERVICE_ITEM_PAGES - 1))
        found.append({"hours": hours, "title": title, "page": page, "item": False, "last": heading_last})
        found += children
    return found


def read_excludes(unit_dir: Path) -> list[str]:
    """Lower-case titles from the unit's spek-hapus.txt (# = comment); a
    trailing * makes the line a title prefix."""
    path = unit_dir / SPEC_EXCLUDE_FILE
    if not path.exists():
        return []
    lines = path.read_text(encoding="utf-8-sig", errors="replace").splitlines()
    return [" ".join(line.split()).lower() for line in lines if line.strip() and not line.strip().startswith("#")]


def build_spec_pack(sources: list[tuple], target: Path,
                    exclude: list[str] | None = None) -> tuple[list[dict], list[dict], list[dict]]:
    """Copies the spec and maintenance schedule pages of [sources] (file id,
    PDF, bookmarks, page count, optional page texts) into [target] and
    returns where each one landed: (spec pages, service pages, parts). The
    parts (remove & install chapters) stay in their manual and are not
    copied. Titles
    equal to one of [exclude] (lower case; "x*" = starting with x) are left
    out. Nothing is written when no manual bookmarks either."""
    used = set()

    def hides(rule: str, low: str) -> bool:
        if rule.endswith("*"):
            return low.startswith(rule[:-1].rstrip())
        return low == rule

    def kept(title: str) -> bool:
        low = " ".join(title.split()).lower()
        hit = [x for x in exclude or [] if hides(x, low)]
        used.update(hit)
        return not hit

    entries, service, runs, parts = [], [], [], []
    for file_id, pdf, toc, page_count, *rest in sources:
        texts = rest[0] if rest else None
        if texts is not None and not any(t.strip() for t in texts):
            texts = None  # scanned: no text to find torque values in
        for p in part_ranges(toc, page_count, texts):
            # A line may name the component, its bookmark, or a whole group.
            if kept(p["name"]) and kept(p["title"]) and (not p["group"] or kept(p["group"])):
                parts.append({"group": p["group"], "title": p["name"], "file": file_id,
                              "page": p["page"], "count": p["last"] - p["page"] + 1,
                              **({"torque": p["torque"], "marks": p["marks"]} if "torque" in p else {})})
        ranges = [r for r in spec_ranges(toc, page_count) if kept(r[1])]
        svc = [e for e in service_ranges(toc, page_count, texts) if kept(e["title"])]
        if not ranges and not svc:
            continue
        # Each source page goes in once, even when bookmarks overlap.
        pages = sorted({n for _, _, first, last in ranges for n in range(first, last + 1)}
                       | {n for e in svc for n in range(e["page"], e["last"] + 1)})
        runs.append((file_id, pdf, pages, ranges, svc))
    for rule in exclude or []:
        if rule not in used:
            print(f"  {SPEC_EXCLUDE_FILE}: tidak ada judul yang persis '{rule}'")
    if not runs:
        if target.exists():
            target.unlink()
        return [], [], parts

    pack = pymupdf.open()
    at = {}
    for file_id, pdf, pages, ranges, svc in runs:
        with pymupdf.open(pdf) as src:
            start = 0
            while start < len(pages):
                end = start
                while end + 1 < len(pages) and pages[end + 1] == pages[end] + 1:
                    end += 1
                for n in pages[start:end + 1]:
                    at[(file_id, n)] = pack.page_count + 1 + n - pages[start]
                pack.insert_pdf(src, from_page=pages[start] - 1, to_page=pages[end] - 1)
                start = end + 1
        for section, title, first, last in ranges:
            entries.append({
                "section": section,
                "title": title,
                "file": file_id,
                "page": first,
                "at": at[(file_id, first)],
                "count": last - first + 1,
            })
        for e in svc:
            service.append({
                "hours": e["hours"],
                "title": e["title"],
                "file": file_id,
                "page": e["page"],
                "at": at[(file_id, e["page"])],
                "count": e["last"] - e["page"] + 1,
                "item": e["item"],
                **({"tab": e["tab"]} if "tab" in e else {}),
            })
    entries.sort(key=lambda e: e["section"])  # stable: manual order inside a section
    toc = []
    for section, name in enumerate(SPEC_SECTION_TITLES):
        mine = [e for e in entries if e["section"] == section]
        if mine:
            toc.append([1, name, mine[0]["at"]])
            toc += [[2, e["title"], e["at"]] for e in mine]
    if service:
        toc.append([1, "Jadwal servis", service[0]["at"]])
        for e in service:
            if not e["item"]:
                toc.append([2, e["title"], e["at"]])
    pack.set_toc(toc)
    pack.save(target, garbage=4, deflate=True)
    pack.close()
    return entries, service, parts


def source_of(pdf: Path, before: dict | None) -> tuple[str, bool]:
    """The sha256 of the PDF as first given, and whether pdf is this tool's
    own output from the last run (before = the catalog's "pdf" entry).

    The server build (server_build.py) keeps no originals: it restores each
    unit's PDFs from units/. Such a PDF stands for the source it was made
    from, so its version, OCR cache and "updated_at" date stay the same.
    """
    sha = sha256_of(pdf)
    if before and before["sha256"] == sha:
        return before.get("source", sha), True
    return sha, False


def write_pdf(pdf: Path, target: Path, before: dict | None, source_sha: str, restored: bool) -> None:
    """Saves the source PDF as the one the app reads and downloads, with its
    small objects packed into object streams.

    PDFium finds page N by reading the dictionaries of pages 1..N-1 first.
    In the original files those sit next to each page's own content, all
    through the file, so opening page 722 of a Shop Manual online fetched
    about 14 MB. Packed together, the same page needs about 100 KB. Pages,
    text, images and bookmarks stay exactly the same (lossless); the file
    only loses the "Fast Web View" layout, which this app doesn't use.
    A PDF unchanged since the last run is not rewritten, and a restored one
    (see source_of) is shipped as it is.
    """
    import pikepdf

    unchanged = before is not None and before.get("source") == source_sha
    if unchanged and target.exists() and sha256_of(target) == before["sha256"]:
        return
    if restored:
        shutil.copyfile(pdf, target)
        return
    with pikepdf.open(pdf) as doc:
        doc.save(target, object_stream_mode=pikepdf.ObjectStreamMode.generate, deterministic_id=True)


THUMB_PX = 192  # square preview on the unit page: 56 dp at 3x density


def write_thumb(pdf: Path, target: Path, unchanged: bool) -> None:
    """Saves a square JPEG of page 1 for the file card on the unit page: the
    top of a portrait page (title area of the cover), the middle of a
    landscape one. Kept as is while the PDF is unchanged."""
    if unchanged and target.exists():
        return
    with pymupdf.open(pdf) as doc:
        page = doc[0]
        r = page.rect
        side = min(r.width, r.height)
        x0 = r.x0 + (r.width - side) / 2 if r.width > r.height else r.x0
        clip = pymupdf.Rect(x0, r.y0, x0 + side, r.y0 + side)
        zoom = THUMB_PX / side
        pix = page.get_pixmap(matrix=pymupdf.Matrix(zoom, zoom), clip=clip, alpha=False)
        target.write_bytes(pix.tobytes("jpeg", jpg_quality=80))


def file_entry(path: Path, rel: str) -> dict:
    return {"path": rel, "size": path.stat().st_size, "sha256": sha256_of(path)}


def read_torsi_hidden(unit_id: str) -> set[str]:
    """The "group|component" pairs (lower case) hidden from unit_id's Torsi tab."""
    if not TORSI_HIDDEN_FILE.exists():
        return set()
    data = json.loads(TORSI_HIDDEN_FILE.read_text(encoding="utf-8"))
    rows = next((v for k, v in data.items() if k.lower() == unit_id.lower()), [])
    return {" ".join(r.split()).lower() for r in rows}


def needs_password(pdf: Path) -> bool:
    with pymupdf.open(pdf) as doc:
        return doc.needs_pass


def unlocked_copy(pdf: Path, password: str, target: Path) -> None:
    """Writes a copy of a password-locked PDF without its lock, for reading
    its text only: the app gets the locked PDF."""
    with pymupdf.open(pdf) as doc:
        if not doc.authenticate(password):
            raise ValueError(f"password {pdf.name} salah")
        target.parent.mkdir(parents=True, exist_ok=True)
        doc.save(target, encryption=pymupdf.PDF_ENCRYPT_NONE)


def kept_locked(pdf: Path, before: dict | None, index_path: Path) -> bool:
    """Whether a locked PDF with no password given is the one built last
    run, with its index still here: then its catalog entry is kept as is.
    Passwords are not stored, so the server build gets one only with the
    upload, and rebuilding the unit later must not need it again."""
    return bool(before and before.get("locked") and index_path.exists()
                and sha256_of(pdf) == before["pdf"]["sha256"]
                and sha256_of(index_path) == before["index"]["sha256"])


def build_unit(unit_dir: Path, out_dir: Path, include_scanned: bool,
               previous: dict, now: str, ocr_exe: str | None, passwords: dict | None = None) -> dict:
    unit_id = unit_dir.name
    meta_path = unit_dir / "unit.json"
    meta = json.loads(meta_path.read_text()) if meta_path.exists() else {}
    previous_files = {f["id"]: f for f in previous.get("files", [])}
    unit_out = out_dir / "units" / unit_id
    unit_out.mkdir(parents=True, exist_ok=True)

    files, skipped, spec_sources = [], [], []
    def order(pdf: Path) -> tuple:
        # Subfolders first, then the files directly in the unit folder
        # (the app orders them the same way).
        rel = pdf.relative_to(unit_dir)
        return (len(rel.parts) == 1, [part.lower() for part in rel.parts])

    # Folders of single SIS documents become one manual each (susunan.py).
    merged = sorted(d for d in unit_dir.rglob("*") if d.is_dir() and susunan.is_merged_folder(d))
    sources = []  # (PDF to ship, path it stands for in the unit folder, title)
    for folder in merged:
        rel = folder.relative_to(unit_dir)
        if susunan.needs_draft(folder):
            (folder / susunan.SUSUNAN_FILE).write_text(susunan.draft_susunan(folder), encoding="utf-8")
            print(f"  {rel.as_posix()}/{susunan.SUSUNAN_FILE} dibuat: cek dan edit susunan bookmark-nya bila perlu")
        manual = out_dir / ".merged" / unit_id / f"{slugify(rel.as_posix())}.pdf"
        title = susunan.manual_title(folder.name)
        rebuilt, missing, unlisted = susunan.merge_folder(folder, manual, title)
        if rebuilt:
            print(f"  digabung: {rel.as_posix()} -> {title}")
        if missing:
            print(f"  {susunan.SUSUNAN_FILE}: nomor tanpa file PDF: {', '.join(missing)}")
        for pdf in unlisted:
            print(f"  belum ada di {susunan.SUSUNAN_FILE}, masuk bab Others: {pdf.name}")
        sources.append((manual, rel.with_name(rel.name + ".pdf"), title))
    for pdf in unit_dir.rglob("*.pdf"):
        if not any(folder in pdf.parents for folder in merged):
            sources.append((pdf, pdf.relative_to(unit_dir), pdf.stem))

    for pdf, rel, title in sorted(sources, key=lambda s: order(unit_dir / s[1])):
        group = " / ".join(rel.parts[:-1])
        # The folder is part of the id, so equal names in two subfolders
        # don't collide; files directly in the unit folder keep their ids.
        file_id = slugify(rel.with_suffix("").as_posix())
        before = previous_files.get(file_id)
        if before and before.get("source_path") == rel.as_posix():
            # Same file as last run: a merged SIS folder restored by the
            # server build as one PDF keeps its folder's title.
            title = before["title"]
        source_sha, restored = source_of(pdf, (before or {}).get("pdf"))
        target = unit_out / f"{file_id}.pdf"
        index_path = unit_out / f"{file_id}.sqlite"

        # A PDF locked with a password: its text is read from an unlocked
        # copy, the app gets it locked (the reader types the password).
        locked = needs_password(pdf)
        text_pdf = pdf
        if locked:
            password = (passwords or {}).get(f"{unit_id}/{rel.as_posix()}")
            if password is None:
                if kept_locked(pdf, before, index_path):
                    if not target.exists() or sha256_of(target) != before["pdf"]["sha256"]:
                        shutil.copyfile(pdf, target)
                    files.append({**before, "source_path": rel.as_posix(), **({"group": group} if group else {})})
                    print(f"  dikunci password, tetap seperti sebelumnya: {rel.as_posix()}")
                    continue
                skipped.append(rel.as_posix())
                print(f"  skip (dikunci password): {rel.as_posix()}")
                continue
            text_pdf = out_dir / ".unlocked" / f"{unit_id}-{file_id}.pdf"
            unlocked_copy(pdf, password, text_pdf)

        pages, toc, sizes = extract(text_pdf)
        if is_scanned(pages) and ocr_exe:
            pages = ocr_pages(text_pdf, pages, ocr_exe, out_dir / ".ocr", rel.as_posix(), source_sha)
        if locked:
            text_pdf.unlink()
        scanned = is_scanned(pages)
        if scanned and not include_scanned:
            skipped.append(rel.as_posix())
            print(f"  skip (scanned): {rel.as_posix()}")
            continue

        doc_type = guess_doc_type(rel.name)
        # A locked PDF is shipped as given: repacking would need its lock
        # taken off and put back.
        write_pdf(pdf, target, (before or {}).get("pdf"), source_sha, restored or locked)
        update_index(index_path, (before or {}).get("index"), title, doc_type, pages, toc, not scanned, sizes)
        # Standar and Servis pages open without a password: none from a locked PDF.
        if doc_type != "partsbook" and not locked:
            spec_sources.append((file_id, target, toc, len(pages), pages))

        pdf_info = {**file_entry(target, f"units/{unit_id}/{target.name}"), "source": source_sha}
        index_info = file_entry(index_path, f"units/{unit_id}/{index_path.name}")
        unchanged = before is not None and before["pdf"]["sha256"] == pdf_info["sha256"]
        thumb_path = unit_out / f"{file_id}.jpg"
        thumb_info = None
        try:
            # No preview of a locked PDF: page 1 shows only with the password.
            if not locked:
                write_thumb(target, thumb_path, unchanged and "thumb" in before)
                thumb_info = file_entry(thumb_path, f"units/{unit_id}/{thumb_path.name}")
        except Exception as e:  # a preview is optional: the app shows the icon
            print(f"  preview halaman 1 gagal: {rel.as_posix()}: {e}")
        files.append(
            {
                "id": file_id,
                "title": title,
                # Where the PDF sits in the unit folder: the server build
                # puts it back there (server_build.py).
                "source_path": rel.as_posix(),
                "type": doc_type,
                "pages": len(pages),
                "bookmarks": len(toc),
                "searchable": not scanned,
                **({"locked": True} if locked else {}),
                "pdf": pdf_info,
                "index": index_info,
                **({"thumb": thumb_info} if thumb_info else {}),
                # What the app shows as the download size for this file.
                "download_size": pdf_info["size"] + index_info["size"],
                "updated_at": before["updated_at"] if unchanged else now,
                **({"group": group} if group else {}),
            }
        )
        print(
            f"  {doc_type:12} {len(pages):5} pages {len(toc):4} bookmarks  "
            f"pdf {pdf_info['size'] / 1e6:.1f} MB + index {index_info['size'] / 1e6:.1f} MB  {rel.as_posix()}"
        )

    spec_path = unit_out / "spek.pdf"
    excludes = read_excludes(unit_dir)
    if excludes:
        print(f"  {SPEC_EXCLUDE_FILE}: {len(excludes)} judul tidak dimasukkan ke Spek/Servis")
    spec_pages, service_pages, parts = build_spec_pack(spec_sources, spec_path, excludes)
    hidden = read_torsi_hidden(unit_id)
    if hidden:
        parts = [p for p in parts if f"{p['group']}|{p['title']}".lower() not in hidden]
        print(f"  {TORSI_HIDDEN_FILE.name}: {len(hidden)} komponen tidak tampil di Torsi")
    has_spec = bool(spec_pages or service_pages)
    if has_spec:
        spec = {**file_entry(spec_path, f"units/{unit_id}/spek.pdf"), "pages": spec_pages, "service": service_pages,
                "parts": parts}
        intervals = list(dict.fromkeys(e.get("tab") or e["hours"] for e in sorted(service_pages, key=lambda e: e["hours"])
                                       if e["hours"]))
        print(f"  spek.pdf      {len(spec_pages):4} spec pages, {len(parts)} remove & install, service HM {intervals or '-'}, "
              f"{spec['size'] / 1e6:.1f} MB")
    else:
        print("  spek.pdf      no spec or maintenance bookmarks found")

    return {
        "id": unit_id,
        "name": meta.get("name", unit_id),
        "kind": meta.get("kind", ""),
        "size": sum(f["download_size"] for f in files),
        "files": files,
        "skipped_scanned": skipped,
        **({"spec": spec} if has_spec else {}),
    }


def placed(section: str, kelompok: str) -> dict:
    """The catalog fields saying where a unit shows: its section, and the
    Home folder when the source layout names one (otherwise the app guesses
    it from the model code, as before sections)."""
    return {"section": section, "kelompok": kelompok}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("source", type=Path, help="folder with the section and unit folders")
    parser.add_argument("dist", type=Path, nargs="?", help="output folder to upload")
    parser.add_argument("--list", action="store_true",
                        help="only list the unit folders by section (for update-unit.bat)")
    parser.add_argument("--only", nargs="*", help="build only these unit ids")
    parser.add_argument("--apl-only", action="store_true",
                        help="build only the APL sheets; every unit stays as it was (server_build.py)")
    parser.add_argument("--skip-scanned", action="store_true",
                        help="leave out PDFs without a text layer instead of shipping them unsearchable")
    parser.add_argument("--passwords", type=Path,
                        help='JSON {"UNIT/path in the unit folder.pdf": password} for locked PDFs')
    parser.add_argument("--no-ocr", action="store_true",
                        help="do not read scanned PDFs with Tesseract OCR")
    args = parser.parse_args()
    found, problems = find_units(args.source)
    if args.list:
        section = None
        for unit_dir, sec, kelompok in sorted(found, key=lambda u: (u[1], u[2], u[0].name)):
            if sec != section:
                print(f"  [{sec}]")
                section = sec
            print(f"    {unit_dir.name}" + (f"  ({kelompok})" if kelompok else ""))
        return 0
    if args.dist is None:
        parser.error("the dist folder is missing")
    for problem in problems:
        print(f"PERINGATAN: {problem}" if not is_duplicate_problem(problem) else f"GAGAL: {problem}",
              file=sys.stderr)
    if any(is_duplicate_problem(p) for p in problems):
        print("Ganti nama salah satu folder unit, lalu jalankan lagi.", file=sys.stderr)
        return 1
    place = {unit_dir.name: (sec, kelompok) for unit_dir, sec, kelompok in found}
    try:
        import pikepdf  # noqa: F401  (used by write_pdf)
    except ImportError:
        print("pikepdf belum terpasang: jalankan  pip install -r tools/requirements.txt", file=sys.stderr)
        return 1

    unit_dirs = [unit_dir for unit_dir, _, _ in found]
    if args.apl_only:
        unit_dirs = []
    elif args.only:
        # Folder names typed on Windows may differ in case (pc210 vs PC210).
        wanted = {name.strip().upper() for name in args.only}
        unknown = wanted - {d.name.upper() for d in unit_dirs}
        if unknown:
            print(f"folder not found in {args.source}: {', '.join(sorted(unknown))}", file=sys.stderr)
            return 1
        unit_dirs = [d for d in unit_dirs if d.name.upper() in wanted]
    if not unit_dirs and not args.apl_only:
        print("no unit folders found", file=sys.stderr)
        return 1

    args.dist.mkdir(parents=True, exist_ok=True)
    catalog_path = args.dist / "catalog.json"
    previous = json.loads(catalog_path.read_text()) if catalog_path.exists() else {}
    previous_units = {u["id"]: u for u in previous.get("units", [])}
    now = datetime.now(timezone.utc).isoformat(timespec="seconds")

    passwords = json.loads(args.passwords.read_text(encoding="utf-8")) if args.passwords else {}
    ocr_exe = None if args.no_ocr else find_tesseract()
    if args.no_ocr:
        print("OCR dimatikan (--no-ocr): PDF hasil scan tetap tidak bisa dicari.")
    elif ocr_exe:
        print(f"OCR siap: {ocr_exe}")
    else:
        print("Tesseract OCR belum terpasang, PDF hasil scan tidak bisa dicari.")
        print("Pasang sekali saja dari https://github.com/UB-Mannheim/tesseract/wiki")
        print("(pilih bahasa English), lalu jalankan update.bat lagi.")

    built = {}
    for unit_dir in unit_dirs:
        print(f"[{unit_dir.name}]")
        started = time.time()
        unit = build_unit(unit_dir, args.dist, not args.skip_scanned,
                          previous_units.get(unit_dir.name, {}), now, ocr_exe, passwords)
        built[unit["id"]] = {**unit, **placed(*place[unit_dir.name])}
        print(f"  done in {time.time() - started:.1f}s, {unit['size'] / 1e6:.1f} MB")

    # Units not rebuilt this run stay listed while their source folder exists.
    # A unit folder moved to another section or kelompok moves in the
    # catalog too, without being rebuilt.
    for unit_id, unit in previous_units.items():
        if unit_id not in built and unit_id in place:
            built[unit_id] = {**unit, **placed(*place[unit_id])}

    print("[APL]")
    apl = build_apl(args.source, args.dist, previous.get("apl", []), now)
    print(f"  {len(apl)} file APL")

    catalog = {
        "schema": 1,
        "generated_at": now,
        "units": [built[k] for k in sorted(built)],
        "apl": apl,
    }
    catalog_path.write_text(json.dumps(catalog, indent=2))
    print(f"wrote {catalog_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
