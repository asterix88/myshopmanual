#!/usr/bin/env python3
"""Moves the manual build from this PC to the server, once (pindah-ke-server.bat).

Run it right after update.bat has built every unit with this version of
build_packages.py, so catalog.json says where each PDF sits in its unit
folder (source_path). It uploads what the server build needs besides the
PDFs already in units/:

    source\\...\\<UNIT>\\unit.json, spek-hapus.txt  ->  source/.../<UNIT>/...
    source\\...\\APL\\<MODEL>\\*.xlsx              ->  source/.../APL/<MODEL>/...
    dist\\.ocr\\*.json  (OCR text of scans)       ->  build-cache/ocr/

and asks R2 to empty inbox/ after 7 days and trash/ after 30 days.

    python tools/migrate_to_server.py source dist
"""

import argparse
import json
import sys
from pathlib import Path

import r2
from apl_build import apl_folders
from sections import find_units
from server_build import OCR_CACHE, SETTINGS_FILES, SOURCE
from upload_r2 import CATALOG

LIFECYCLE = [("inbox/", 7), ("trash/", 30)]


def settings_files(source: Path) -> list[Path]:
    """The unit settings and APL sheets in source\\, the files the server keeps."""
    found = [unit_dir / name for unit_dir, _, _ in find_units(source)[0]
             for name in SETTINGS_FILES if (unit_dir / name).exists()]
    for root, _ in apl_folders(source):
        found += [x for x in sorted(root.glob("*/*.xlsx")) if not x.name.startswith("~$")]
    return found


def unbuilt_units(catalog: dict) -> list[str]:
    """Units built before source_path was recorded: update.bat must run first."""
    return sorted({u["id"] for u in catalog["units"] for f in u["files"] if "source_path" not in f})


def set_lifecycle(bucket: r2.Bucket) -> None:
    rules = [{"ID": f"hapus-{prefix.rstrip('/')}", "Status": "Enabled", "Filter": {"Prefix": prefix},
              "Expiration": {"Days": days}} for prefix, days in LIFECYCLE]
    try:
        bucket.s3.put_bucket_lifecycle_configuration(Bucket=bucket.name, LifecycleConfiguration={"Rules": rules})
        print("Aturan hapus otomatis: inbox/ 7 hari, trash/ 30 hari")
    except Exception as e:  # an API token without bucket admin rights
        print(f"Aturan hapus otomatis belum terpasang ({e}).")
        print("Pasang di dashboard Cloudflare: R2 > mymanual > Settings > Object lifecycle rules:")
        for prefix, days in LIFECYCLE:
            print(f"  awalan {prefix}  hapus setelah {days} hari")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("source", type=Path)
    parser.add_argument("dist", type=Path)
    args = parser.parse_args()

    missing = r2.missing_keys()
    if missing:
        print("Kunci R2 belum lengkap di r2-keys.bat: " + ", ".join(missing), file=sys.stderr)
        return 1
    catalog = json.loads((args.dist / CATALOG).read_text())
    old = unbuilt_units(catalog)
    if old:
        print("Jalankan update.bat dulu (semua unit), lalu pindah-ke-server.bat lagi. "
              "Unit yang belum: " + ", ".join(old), file=sys.stderr)
        return 1
    bucket = r2.Bucket()
    # Compared as data: on Windows the file has CRLF line ends, so the text differs.
    if json.loads(bucket.read_text(CATALOG)) != catalog:
        print("catalog.json di R2 berbeda dengan dist\\catalog.json: jalankan update.bat dulu.", file=sys.stderr)
        return 1

    files = settings_files(args.source)
    # The server builds the APL list from the sheets in source/ only.
    sheets = sum(1 for path in files if path.suffix.lower() == ".xlsx")
    if sheets < len(catalog.get("apl", [])):
        print(f"Aplikasi punya {len(catalog['apl'])} APL, tapi hanya {sheets} file .xlsx ditemukan di source\\. "
              "Taruh APL di source\\APL\\<MODEL>\\ atau source\\SECTION <NAMA>\\APL\\<MODEL>\\", file=sys.stderr)
        return 1
    for path in files:
        key = SOURCE + path.relative_to(args.source).as_posix()
        print(f"upload  {key}")
        bucket.upload(path, key)
    for path in sorted((args.dist / ".ocr").glob("*.json")):
        bucket.upload(path, OCR_CACHE + path.name)
    print(f"upload  {OCR_CACHE} ({len(list((args.dist / '.ocr').glob('*.json')))} file)")
    set_lifecycle(bucket)
    print("Selesai. Mulai sekarang upload manual lewat halaman Kelola manual, bukan update.bat.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
