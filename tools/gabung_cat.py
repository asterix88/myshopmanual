#!/usr/bin/env python3
"""Merges folders of single SIS documents into one PDF each, on this
computer (gabung-cat.bat), ready to upload on the Kelola manual page.

The server keeps no SIS single documents: like any manual, a CAT book
arrives as one PDF. Each folder works as in update.bat (see susunan.py):
its susunan.txt says the chapters, groups and documents; a first one is
written from daftar-dokumen.txt when there is none.

    python tools/gabung_cat.py "D:\\SIS\\CAT395\\TESTING AND ADJUSTING" ...
        -> hasil-gabung\\CAT395\\Testing and Adjusting.pdf

To replace a CAT manual already in the app, upload the result with "Ganti"
on that manual, so it keeps its place and its readers' downloads update.
"""

import argparse
import sys
from pathlib import Path

import susunan

OUT = Path(__file__).resolve().parent.parent / "hasil-gabung"


def is_sis_folder(folder: Path) -> bool:
    """A folder from sis-download.bat: its list or susunan.txt, or "NNN Title.pdf" files."""
    return folder.is_dir() and (susunan.is_merged_folder(folder) or any(
        susunan.DOC_NUMBER.match(pdf.stem) for pdf in folder.glob("*.pdf")))


def merge(folder: Path, out_dir: Path) -> Path:
    """Merges one SIS folder; returns the PDF written (or kept as it was)."""
    if susunan.needs_draft(folder):
        (folder / susunan.SUSUNAN_FILE).write_text(susunan.draft_susunan(folder), encoding="utf-8")
        print(f"  {susunan.SUSUNAN_FILE} dibuat: cek dan edit susunan bookmark-nya bila perlu")
    title = susunan.manual_title(folder.name)
    # Per unit folder, so two units' books of the same name stay apart.
    target = out_dir / folder.parent.name / f"{title}.pdf"
    target.parent.mkdir(parents=True, exist_ok=True)
    rebuilt, missing, unlisted = susunan.merge_folder(folder, target, title)
    if missing:
        print(f"  {susunan.SUSUNAN_FILE}: nomor tanpa file PDF: {', '.join(missing)}")
    for pdf in unlisted:
        print(f"  belum ada di {susunan.SUSUNAN_FILE}, masuk bab Others: {pdf.name}")
    print(f"  {'digabung' if rebuilt else 'tidak berubah'}: {target}")
    return target


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("folders", nargs="+", type=Path, help="folder dokumen SIS")
    parser.add_argument("--out", type=Path, default=OUT, help="folder hasil (default: hasil-gabung)")
    args = parser.parse_args()
    failed = 0
    for folder in args.folders:
        print(f"[{folder.name}]")
        if not is_sis_folder(folder):
            print("  bukan folder dokumen SIS (tidak ada file NNN Judul.pdf)")
            failed += 1
            continue
        merge(folder, args.out)
    if failed < len(args.folders):
        print("Upload PDF hasilnya di halaman Kelola manual.")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
