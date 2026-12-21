#!/usr/bin/env python3
"""Builds manuals on the server (GitHub workflow "Build manual"), from what
was uploaded to R2, so no PC with update.bat is needed.

The bucket keeps ONE copy of every manual, the PDFs the app reads in
units/<UNIT>/; the originals stay on the computer they were uploaded from.
Around it:

    inbox/<job>/job.json          a change asked from the Kelola manual page
    inbox/<job>/<n>.pdf           the PDFs it uploaded (removed after a good build)
    build-status/<job>.json       where that job is: queued, building,
                                  verifying, publishing, done or failed
    source/<SECTION ...>/<KELOMPOK>/<UNIT>/unit.json, spek-hapus.txt
    source/<SECTION ...>/APL/<MODEL>/*.xlsx
                                  the small settings of source\\ on the PC
    build-cache/ocr/<sha16>.json  OCR text of scanned PDFs (dist/.ocr/ on the PC)
    trash/<date>/units/...        PDFs replaced or deleted, kept 30 days

job.json:

    {"unit": "PC210", "section": "TRACK", "kelompok": "EXCAVATOR", "by": "25002476",
     "actions": [{"op": "put", "path": "Shop Manual PC210.pdf", "object": "inbox/<job>/1.pdf"},
                 {"op": "delete", "path": "System Diagram/Old.pdf"},
                 {"op": "settings", "spek_hapus": "...", "name": "PC210-10M0"}]}

No actions means "build the unit again". A run takes every queued job: it
rebuilds each unit's folder from units/ and the catalog (each file's
source_path), applies the jobs, runs build_packages.py --only on those
units, checks the result, then publishes it like update.bat did: PDFs
replaced go to trash/ first, catalog.json last.

    python tools/server_build.py               # every queued job
    python tools/server_build.py --units PC210 # also rebuild PC210
"""

import argparse
import json
import subprocess
import sys
import tempfile
import traceback
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath

import r2
from sections import APL_FOLDER, DEFAULT_SECTION, SECTION_PREFIX, find_units
from upload_r2 import CATALOG, catalog_paths, plan, warm

INBOX = "inbox/"
STATUS = "build-status/"
SOURCE = "source/"
OCR_CACHE = "build-cache/ocr/"
TRASH = "trash/"
# The only files of a unit folder kept in source/: the PDFs live in units/.
SETTINGS_FILES = ("unit.json", "spek-hapus.txt")
TOOLS = Path(__file__).resolve().parent


class JobError(Exception):
    """A job that cannot be done as asked (bad path, missing upload)."""


@dataclass
class Job:
    id: str
    unit: str
    section: str
    kelompok: str
    actions: list = field(default_factory=list)
    by: str = ""  # NRP of the admin who asked
    summary: str = ""  # what was asked, for Riwayat ("Upload SM PC1250.pdf")


def now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


# --- reading the bucket ------------------------------------------------------

def queued_jobs(bucket) -> list[Job]:
    """The jobs waiting in inbox/, oldest first (job ids sort by time).
    A failed job waits for the Kelola manual page to queue it again. A job
    still "building" was left by a run that died (timeout, cancelled):
    runs never overlap (the workflow's concurrency group), so it goes
    again instead of showing as running forever."""
    jobs = []
    for key in bucket.keys(INBOX):
        path = PurePosixPath(key)
        if path.name != "job.json" or len(path.parts) != 3:
            continue
        job_id = path.parts[1]
        status = read_json(bucket, f"{STATUS}{job_id}.json")
        if status and status.get("state") in ("failed", "done"):
            continue
        data = json.loads(bucket.read_text(key))
        jobs.append(Job(job_id, data["unit"], data.get("section") or DEFAULT_SECTION,
                        (data.get("kelompok") or "").upper(), data.get("actions", []),
                        data.get("by", ""), data.get("summary", "")))
    return jobs


def read_json(bucket, key: str) -> dict | None:
    return json.loads(bucket.read_text(key)) if bucket.exists(key) else None


def is_setting(key: str) -> bool:
    """Whether a source/ key is one the build reads: unit settings or an APL sheet.
    Anything else (an old susunan.txt, a stray PDF) is left out on purpose:
    SIS folders arrive already merged into one PDF (gabung-cat.bat)."""
    path = PurePosixPath(key)
    if path.name in SETTINGS_FILES:
        return True
    return path.suffix.lower() == ".xlsx" and APL_FOLDER in (p.upper() for p in path.parts)


def set_status(bucket, job: Job, state: str, message: str = "", step: str = "") -> None:
    """step: for a failed job, the state it failed in (the page marks that step)."""
    bucket.write_text(f"{STATUS}{job.id}.json", json.dumps(
        {"job": job.id, "unit": job.unit, "by": job.by, "summary": job.summary,
         "state": state, "step": step, "message": message, "updated_at": now()}))
    print(f"[{job.unit}] {job.id}: {state}" + (f" ({message})" if message else ""))


# --- the source folder -------------------------------------------------------

def unit_folder(source: Path, unit: str, section: str, kelompok: str) -> Path:
    """Where a unit's folder sits in source/ (see sections.py)."""
    if not kelompok and section == DEFAULT_SECTION:
        return source / unit  # the layout before sections
    return source / f"{SECTION_PREFIX}{section}" / kelompok / unit


def restore_path(entry: dict) -> str:
    """Where a catalog file goes back in its unit folder. Catalogs made
    before source_path was recorded: the folder (group) and the title."""
    if entry.get("source_path"):
        return entry["source_path"]
    group = entry.get("group", "").replace(" / ", "/")
    return f"{group}/{entry['title']}.pdf" if group else f"{entry['title']}.pdf"


def safe_path(folder: Path, rel: str) -> Path:
    """folder/rel for a PDF path from a job, refusing anything that leaves folder."""
    path = PurePosixPath(rel)
    if path.is_absolute() or ".." in path.parts or path.suffix.lower() != ".pdf" or not path.name:
        raise JobError(f"Nama file tidak valid: {rel}")
    return folder.joinpath(*path.parts)


def apply_actions(folder: Path, actions: list[dict], fetch) -> None:
    """Changes a unit folder as a job asks; fetch(object, target) downloads an upload."""
    folder.mkdir(parents=True, exist_ok=True)
    for action in actions:
        op = action.get("op")
        if op == "put":
            fetch(action["object"], safe_path(folder, action["path"]))
        elif op == "delete":
            target = safe_path(folder, action["path"])
            if not target.exists():
                raise JobError(f"{action['path']} tidak ditemukan di unit ini")
            target.unlink()
        elif op == "settings":
            write_settings(folder, action)
        else:
            raise JobError(f"Perintah tidak dikenal: {op}")


def write_settings(folder: Path, action: dict) -> None:
    if "spek_hapus" in action:
        (folder / "spek-hapus.txt").write_text(action["spek_hapus"].strip() + "\n", encoding="utf-8")
    if action.get("name"):
        meta_path = folder / "unit.json"
        meta = json.loads(meta_path.read_text()) if meta_path.exists() else {}
        meta_path.write_text(json.dumps({**meta, "name": action["name"]}, indent=2))


# --- checking the result -----------------------------------------------------

def catalog_problems(old: dict, new: dict, built: set[str]) -> list[str]:
    """What must not change in a build of only [built] units: the other
    units' files, the APL list, and no built unit may end up empty unless
    it was empty before."""
    problems = []
    old_units = {u["id"]: u for u in old.get("units", [])}
    new_units = {u["id"]: u for u in new.get("units", [])}
    for unit_id, unit in old_units.items():
        if unit_id in built:
            continue
        if unit_id not in new_units:
            problems.append(f"Unit {unit_id} ikut hilang dari katalog")
        elif catalog_paths({"units": [unit]}) != catalog_paths({"units": [new_units[unit_id]]}):
            problems.append(f"File unit {unit_id} ikut berubah")
    for unit_id in built:
        if not new_units.get(unit_id, {}).get("files") and old_units.get(unit_id, {}).get("files"):
            problems.append(f"Unit {unit_id} jadi tanpa file")
    if len(new.get("apl", [])) < len(old.get("apl", [])):
        problems.append(f"Jumlah APL berkurang dari {len(old['apl'])} menjadi {len(new.get('apl', []))}")
    return problems


def pdf_problems(dist: Path, old: dict, new: dict, built: set[str]) -> list[str]:
    """Opens every new or changed PDF of the built units: same page count as
    the index says, every page loads, searchable ones have text."""
    import pymupdf

    before = catalog_paths(old)
    problems = []
    for unit in new["units"]:
        if unit["id"] not in built:
            continue
        for f in unit["files"]:
            key = f["pdf"]["path"]
            name = f.get("source_path") or key
            if before.get(key) == f["pdf"]["sha256"]:
                continue
            try:
                with pymupdf.open(dist / key) as doc:
                    if doc.page_count != f["pages"] or doc.page_count == 0:
                        problems.append(f"{name}: terbaca {doc.page_count} dari {f['pages']} halaman")
                        continue
                    text = sum(len(page.get_text()) for page in doc)
                    if f["searchable"] and text == 0:
                        problems.append(f"{name}: teks hilang setelah diproses")
            except Exception as e:  # a broken file must stop the publish
                problems.append(f"{name}: hasil proses tidak bisa dibuka ({e})")
    return problems


def removed_and_replaced(old: dict, new: dict, built: set[str]) -> tuple[list[str], dict[str, dict]]:
    """The built units' objects no longer in the catalog (to delete), and
    their manuals that are replaced or deleted (to keep in trash/ first;
    indexes and spek.pdf are made again from them), each with where it
    came from, so Kelola manual can put it back."""
    old_units = [u for u in old.get("units", []) if u["id"] in built]
    old_paths, new_paths = catalog_paths({"units": old_units}), catalog_paths(new)
    removed = sorted(k for k in old_paths if k not in new_paths)
    replaced = {
        f["pdf"]["path"]: {"unit": u["id"], "section": u.get("section") or DEFAULT_SECTION,
                           "kelompok": u.get("kelompok", ""), "source_path": restore_path(f)}
        for u in old_units for f in u["files"] if new_paths.get(f["pdf"]["path"]) != f["pdf"]["sha256"]}
    return removed, replaced


# --- one run -----------------------------------------------------------------

class Run:
    def __init__(self, bucket, work: Path):
        self.bucket = bucket
        self.source = work / "source"
        self.dist = work / "dist"
        self.source.mkdir(parents=True, exist_ok=True)
        self.dist.mkdir(parents=True, exist_ok=True)

    def prepare(self) -> dict:
        """Downloads the catalog, the settings and the OCR cache; returns the catalog."""
        catalog = read_json(self.bucket, CATALOG) or {"units": [], "apl": []}
        (self.dist / CATALOG).write_text(json.dumps(catalog, indent=2))
        for key in self.bucket.keys(SOURCE):
            if is_setting(key):
                self.bucket.download(key, self.source / key[len(SOURCE):])
        for key in self.bucket.keys(OCR_CACHE):
            self.bucket.download(key, self.dist / ".ocr" / key[len(OCR_CACHE):])
        return catalog

    def folders(self, catalog: dict, jobs: list[Job]) -> dict[str, Path]:
        """Every unit's folder, made empty where missing: build_packages keeps
        a unit in the catalog only while its folder exists."""
        found = {d.name: d for d, _, _ in find_units(self.source)[0]}
        for unit in catalog["units"]:
            found.setdefault(unit["id"], unit_folder(
                self.source, unit["id"], unit.get("section") or DEFAULT_SECTION, unit.get("kelompok", "")))
        for job in jobs:
            found.setdefault(job.unit, unit_folder(self.source, job.unit, job.section, job.kelompok))
        for folder in found.values():
            folder.mkdir(parents=True, exist_ok=True)
        return found

    def restore(self, unit: dict, folder: Path) -> None:
        """Puts a unit's PDFs from units/ back in its folder."""
        for f in unit["files"]:
            target = safe_path(folder, restore_path(f))
            if not target.exists():
                self.bucket.download(f["pdf"]["path"], target)

    def fetch_upload(self, key: str, target: Path) -> None:
        """Downloads a PDF uploaded for a job, refusing one that does not open."""
        import pymupdf

        self.bucket.download(key, target)
        try:
            pymupdf.open(target).close()
        except Exception:
            raise JobError(f"{target.name} rusak atau bukan PDF. Silakan upload ulang") from None

    def build(self, units: list[str]) -> None:
        subprocess.run([sys.executable, str(TOOLS / "build_packages.py"), str(self.source), str(self.dist),
                        "--only", *units], check=True)

    def publish(self, old: dict, new: dict, built: set[str]) -> list[str]:
        """Uploads the build like update.bat; returns the PDFs uploaded."""
        removed, replaced = removed_and_replaced(old, new, built)
        day = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        for key, origin in replaced.items():
            if self.bucket.exists(key):
                self.bucket.copy(key, f"{TRASH}{day}/{key}", metadata=origin)
        # Only what this run built: the other units' files are not in dist/.
        wanted = catalog_paths({"units": [u for u in new["units"] if u["id"] in built], "apl": new.get("apl", [])})
        to_upload, _ = plan(wanted, self.bucket.sha256, [], prune=False)
        for key in to_upload:
            print(f"upload  {key}")
            self.bucket.upload(self.dist / key, key, sha256=wanted[key])
        self.bucket.upload(self.dist / CATALOG, CATALOG, no_cache=True)
        for key in removed:
            print(f"delete  {key}")
            self.bucket.delete(key)
        return to_upload

    def save_settings(self, folders: dict[str, Path], built: set[str]) -> None:
        """Writes the built units' settings and any new OCR text back to the bucket."""
        for unit_id in built:
            folder = folders[unit_id]
            prefix = SOURCE + folder.relative_to(self.source).as_posix() + "/"
            for name in SETTINGS_FILES:
                path = folder / name
                if path.exists():
                    self.bucket.upload(path, prefix + name)
                elif self.bucket.exists(prefix + name):
                    self.bucket.delete(prefix + name)
        cached = set(self.bucket.keys(OCR_CACHE))
        for path in sorted((self.dist / ".ocr").glob("*.json")):
            if OCR_CACHE + path.name not in cached:
                self.bucket.upload(path, OCR_CACHE + path.name)


def apply_jobs(bucket, jobs: list[Job], folders: dict[str, Path], built: set[str], fetch) -> list[Job]:
    """Applies each unit's jobs to its folder. A unit whose job cannot be
    done (a broken upload, a missing file) fails alone: its jobs are marked
    failed and it leaves [built], so the other units still go out.
    Returns the jobs that go on."""
    failed_units = {}
    for job in jobs:
        if job.unit in failed_units:
            continue
        try:
            apply_actions(folders[job.unit], job.actions, fetch)
        except JobError as e:
            failed_units[job.unit] = str(e)
    for job in jobs:
        if job.unit in failed_units:
            set_status(bucket, job, "failed", failed_units[job.unit], step="building")
    built.difference_update(failed_units)
    return [job for job in jobs if job.unit not in failed_units]


def run(bucket, work: Path, extra_units: list[str]) -> int:
    jobs = queued_jobs(bucket)
    if not jobs and not extra_units:
        print("Tidak ada antrean.")
        return 0
    job_run = Run(bucket, work)
    old = job_run.prepare()
    folders = job_run.folders(old, jobs)
    asked = {u.upper() for u in extra_units} | {job.unit.upper() for job in jobs}
    built = {name for name in folders if name.upper() in asked}
    unknown = asked - {name.upper() for name in built}
    if unknown:
        print(f"unit tidak dikenal: {', '.join(sorted(unknown))}", file=sys.stderr)
        return 1
    step = ""

    def mark(state: str) -> None:
        nonlocal step
        step = state
        for job in jobs:
            set_status(bucket, job, state)

    mark("building")
    try:
        for unit in old["units"]:
            if unit["id"] in built:
                job_run.restore(unit, folders[unit["id"]])
        jobs = apply_jobs(bucket, jobs, folders, built, job_run.fetch_upload)
        if not built:
            return 1
        job_run.build(sorted(built))

        mark("verifying")
        new = json.loads((job_run.dist / CATALOG).read_text())
        problems = catalog_problems(old, new, built) + pdf_problems(job_run.dist, old, new, built)
        if problems:
            # Nothing was published: the app still shows the manuals as before.
            raise JobError("; ".join(problems) + ". Tidak ada yang diterbitkan")

        mark("publishing")
        uploaded = job_run.publish(old, new, built)
        job_run.save_settings(folders, built)
    except Exception as e:  # every job must end as failed, whatever broke
        if isinstance(e, JobError):
            message = str(e)
        else:
            traceback.print_exc()
            message = "Build berhenti karena error server. Detail di GitHub Actions > Build manual"
        for job in jobs:
            set_status(bucket, job, "failed", message, step=step)
        print(f"GAGAL: {message}", file=sys.stderr)
        return 1

    # The uploads are only removed once the manuals are published and checked.
    for job in jobs:
        for key in bucket.keys(f"{INBOX}{job.id}/"):
            bucket.delete(key)
        set_status(bucket, job, "done")
    warm(uploaded, catalog_paths(new))  # needs ADMIN_CODE; skipped without it
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--units", nargs="*", default=[], help="also rebuild these units")
    args = parser.parse_args()
    missing = r2.missing_keys()
    if missing:
        print("missing environment variables: " + ", ".join(missing), file=sys.stderr)
        return 1
    with tempfile.TemporaryDirectory() as work:
        return run(r2.Bucket(), Path(work), args.units)


if __name__ == "__main__":
    sys.exit(main())
