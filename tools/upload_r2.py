#!/usr/bin/env python3
"""Upload a built dist/ folder to the Cloudflare R2 bucket the app reads from.

Only files whose content changed are uploaded (compared by sha256), and
catalog.json goes last so the app never sees a catalog pointing at files
that are not there yet.

Needs the R2 keys in the environment (see r2.py; never commit them).

    python tools/upload_r2.py dist             # upload changes
    python tools/upload_r2.py dist --dry-run   # only list what would change
    python tools/upload_r2.py dist --prune     # also delete files no longer in the catalog
    python tools/upload_r2.py dist --warm-all  # only warm every PDF (no upload, no keys)

After uploading, every new or changed PDF is asked for once through the
app's file address (R2_PUBLIC_URL, default https://files.mymanual.my.id),
with the admin code ADMIN_CODE since that address only serves logged-in
phones. Cloudflare
copies the whole file from R2 into its nearby server on the first request,
which for a big Shop Manual takes several seconds; doing it here means the
first mechanic to open it does not wait for that.
"""

import argparse
import json
import os
import sys
import time
import urllib.request
from pathlib import Path

import r2

CATALOG = "catalog.json"
# Folders whose every object is listed in catalog.json.
CATALOG_FOLDERS = ("units/", "apl/")


def catalog_paths(catalog: dict) -> dict[str, str]:
    """Every object the catalog references, mapped to its sha256."""
    paths = {}
    for unit in catalog["units"]:
        for f in unit["files"]:
            for part in ("pdf", "index"):
                paths[f[part]["path"]] = f[part]["sha256"]
            if "thumb" in f:
                paths[f["thumb"]["path"]] = f["thumb"]["sha256"]
        if "spec" in unit:
            paths[unit["spec"]["path"]] = unit["spec"]["sha256"]
    for apl in catalog.get("apl", []):
        paths[apl["json"]["path"]] = apl["json"]["sha256"]
    return paths


def warm(keys: list[str], shas: dict[str, str]) -> None:
    """Asks Cloudflare for the last 1 KB of each PDF in [keys], which makes
    it copy the whole file into its cache (see the note at the top)."""
    base = os.environ.get("R2_PUBLIC_URL", "https://files.mymanual.my.id").rstrip("/")
    code = os.environ.get("ADMIN_CODE", "").strip()
    pdfs = [k for k in keys if k.endswith(".pdf")]
    if pdfs and not code:
        print("Lewati pemanasan PDF: ADMIN_CODE belum diisi di r2-keys.bat.")
        return
    if pdfs:
        print(f"=== Memanaskan {len(pdfs)} PDF di server Cloudflare ===")
    for key in pdfs:
        request = urllib.request.Request(
            # v= is the version the app asks for, so the same cache copy is warmed.
            f"{base}/{urllib.request.quote(key)}?v={shas[key][:12]}",
            headers={"Range": "bytes=-1024", "User-Agent": "MyManual-update", "x-admin-code": code},
        )
        start = time.monotonic()
        try:
            with urllib.request.urlopen(request, timeout=300) as response:
                response.read()
            print(f"siap    {key}  ({time.monotonic() - start:.1f} s)")
        except Exception as e:  # warming is only a speed-up; never fail the update
            print(f"lewati  {key}  ({e})")


def plan(wanted: dict[str, str], remote_sha, remote_keys: list[str], prune: bool) -> tuple[list, list]:
    """The keys to upload (content changed) and to delete (--prune only).

    Pruning only touches the folders the catalog owns (units/, apl/): the
    bucket also holds the server build's source/, inbox/ and trash/."""
    to_upload = [key for key, sha in sorted(wanted.items()) if remote_sha(key) != sha]
    to_delete = sorted(k for k in remote_keys if k.startswith(CATALOG_FOLDERS) and k not in wanted) if prune else []
    return to_upload, to_delete


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("dist", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--prune", action="store_true")
    parser.add_argument("--warm-all", action="store_true")
    args = parser.parse_args()

    catalog = json.loads((args.dist / CATALOG).read_text())
    wanted = catalog_paths(catalog)

    if args.warm_all:
        warm(sorted(wanted), wanted)
        return 0

    missing = r2.missing_keys()
    if missing:
        print("missing environment variables: " + ", ".join(missing), file=sys.stderr)
        return 1

    bucket = r2.Bucket()
    remote_keys = set(bucket.keys(CATALOG_FOLDERS[0]) + bucket.keys(CATALOG_FOLDERS[1]))
    to_upload, to_delete = plan(
        wanted, lambda key: bucket.sha256(key) if key in remote_keys else None, sorted(remote_keys), args.prune)

    for key in to_upload:
        size = (args.dist / key).stat().st_size
        print(f"upload  {key}  ({size / 1e6:.1f} MB)")
        if not args.dry_run:
            bucket.upload(args.dist / key, key, sha256=wanted[key])

    print(f"upload  {CATALOG}")
    if not args.dry_run:
        bucket.upload(args.dist / CATALOG, CATALOG, no_cache=True)

    for key in to_delete:
        print(f"delete  {key}")
        if not args.dry_run:
            bucket.delete(key)

    print(f"{len(to_upload)} file(s) uploaded, {len(to_delete)} deleted"
          + (" (dry run)" if args.dry_run else ""))
    if not args.dry_run:
        warm(to_upload, wanted)
    return 0


if __name__ == "__main__":
    sys.exit(main())
