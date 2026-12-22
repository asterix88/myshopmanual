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
    trash/<date>/source/...       APL sheets replaced or deleted, kept 30 days

job.json:

    {"unit": "PC210", "section": "TRACK", "kelompok": "EXCAVATOR", "by": "25002476",
     "actions": [{"op": "put", "path": "Shop Manual PC210.pdf", "object": "inbox/<job>/1.pdf"},
                 {"op": "delete", "path": "System Diagram/Old.pdf"},
                 {"op": "settings", "spek_hapus": "...", "name": "PC210-10M0"}]}

An APL job has "apl": true, the model folder as "unit" and .xlsx names as
paths: {"unit": "PC210", "section": "TRACK", "apl": true, "actions": [...]}.
Its sheets live in source/ (they are small), so it builds no unit.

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
import shutil
import subprocess
import sys
import tempfile
import traceback
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath

import r2
from apl_build import apl_folders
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
    apl: bool = False  # an APL model folder (unit = the model, PC210)

    @property
    def folder_key(self) -> str:
        """The folder the job changes: a unit, or an APL model of a section."""
        return f"APL/{self.section}/{self.unit}" if self.apl else self.unit

    @property
    def suffix(self) -> str:
        return ".xlsx" if self.apl else ".pdf"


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
                        data.get("by", ""), data.get("summary", ""), bool(data.get("apl"))))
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
        {"job": job.id, "unit": job.unit, "apl": job.apl, "by": job.by, "summary": job.summary,
         "state": state, "step": step, "message": message, "updated_at": now()}))
    print(f"[{job.unit}] {job.id}: {state}" + (f" ({message})" if message else ""))


# --- the source folder -------------------------------------------------------

def unit_folder(source: Path, unit: str, section: str, kelompok: str) -> Path:
    """Where a unit's folder sits in source/ (see sections.py)."""
    if not kelompok and section == DEFAULT_SECTION:
        return source / unit  # the layout before sections
    return source / f"{SECTION_PREFIX}{section}" / kelompok / unit


def apl_folder(source: Path, section: str, model: str) -> Path:
    """Where an APL model's sheets sit: in the section's APL folder as the
    PC spelled it (source/APL/ or source/SECTION TRACK/APL/), else a new one."""
    root = next((root for root, sec in apl_folders(source) if sec == section),
                source / f"{SECTION_PREFIX}{section}" / APL_FOLDER)
    return root / model


def restore_path(entry: dict) -> str:
    """Where a catalog file goes back in its unit folder. Catalogs made
    before source_path was recorded: the folder (group) and the title."""
    if entry.get("source_path"):
        return entry["source_path"]
    group = entry.get("group", "").replace(" / ", "/")
    return f"{group}/{entry['title']}.pdf" if group else f"{entry['title']}.pdf"


def safe_path(folder: Path, rel: str, suffix: str = ".pdf") -> Path:
    """folder/rel for a file path from a job, refusing anything that leaves
    folder. APL sheets (.xlsx) sit right in their model folder."""
    path = PurePosixPath(rel)
    if (path.is_absolute() or ".." in path.parts or path.suffix.lower() != suffix or not path.name
            or (suffix == ".xlsx" and len(path.parts) != 1)):
        raise JobError(f"Nama file tidak valid: {rel}")
    return folder.joinpath(*path.parts)


def apply_actions(folder: Path, actions: list[dict], fetch, suffix: str = ".pdf") -> None:
    """Changes a unit (or APL model) folder as a job asks; fetch(object,
    target, password) downloads an upload. All or nothing: every upload is fetched
    and checked and every path looked at before the folder changes, so a
    job that cannot be done leaves it as it was for the other jobs."""
    folder.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as staging:
        steps, puts = [], set()
        for n, action in enumerate(actions):
            op = action.get("op")
            if op == "put":
                target = safe_path(folder, action["path"], suffix)
                staged = Path(staging) / str(n) / target.name  # the name shows in fetch's messages
                staged.parent.mkdir()
                fetch(action["object"], staged, action.get("password"))
                steps.append((op, target, staged))
                puts.add(target)
            elif op == "delete":
                target = safe_path(folder, action["path"], suffix)
                if not target.exists() and target not in puts:
                    raise JobError(f"{action['path']} tidak ditemukan")
                steps.append((op, target, None))
            elif op == "settings" and suffix == ".pdf":
                steps.append((op, None, action))
            else:
                raise JobError(f"Perintah tidak dikenal: {op}")
        for op, target, what in steps:
            if op == "put":
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.move(what, target)
            elif op == "delete":
                target.unlink(missing_ok=True)
            else:
                write_settings(folder, what)


def write_settings(folder: Path, action: dict) -> None:
    if "spek_hapus" in action:
        (folder / "spek-hapus.txt").write_text(action["spek_hapus"].strip() + "\n", encoding="utf-8")
    if action.get("name"):
        meta_path = folder / "unit.json"
        meta = json.loads(meta_path.read_text()) if meta_path.exists() else {}
        meta_path.write_text(json.dumps({**meta, "name": action["name"]}, indent=2))


# --- checking the result -----------------------------------------------------

def apl_key(entry: dict) -> tuple[str, str, str]:
    return entry.get("section", ""), entry.get("model", ""), entry.get("file", "")


def apl_changes(jobs: list["Job"]) -> dict[tuple[str, str, str], str]:
    """The sheets the APL jobs put or delete: (section, model, file) -> op."""
    return {(job.section, job.unit, a["path"]): a["op"]
            for job in jobs if job.apl for a in job.actions if a.get("op") in ("put", "delete")}


def catalog_problems(old: dict, new: dict, built: set[str],
                     sheets: dict[tuple[str, str, str], str] | None = None) -> list[str]:
    """What must not change in a build of only [built] units: the other
    units' files and the APL sheets no job deleted; no built unit may end
    up empty unless it was empty before. Every sheet put must be in the
    list (a sheet that does not convert is left out by build_apl)."""
    sheets = sheets or {}
    problems = []
    old_units = {u["id"]: u for u in old.get("units", [])}
    new_units = {u["id"]: u for u in new.get("units", [])}
    for unit_id, unit in old_units.items():
        if unit_id in built:
            continue
        if unit_id not in new_units:
            problems.append(f"Unit {unit_id} hilang dari katalog")
        elif catalog_paths({"units": [unit]}) != catalog_paths({"units": [new_units[unit_id]]}):
            problems.append(f"File unit {unit_id} ikut berubah")
    for unit_id in built:
        if not new_units.get(unit_id, {}).get("files") and old_units.get(unit_id, {}).get("files"):
            problems.append(f"{unit_id} harus punya minimal 1 file")
    new_apl = {apl_key(e) for e in new.get("apl", [])}
    for key in sorted({apl_key(e) for e in old.get("apl", [])} - new_apl):
        if sheets.get(key) != "delete":
            problems.append(f"APL {key[2]} hilang dari katalog")
    for key, op in sorted(sheets.items()):
        if op == "put" and key not in new_apl:
            problems.append(f"{key[2]} tidak bisa dibaca sebagai APL")
    return problems


def pdf_problems(dist: Path, old: dict, new: dict, built: set[str], passwords: dict[str, str]) -> list[str]:
    """Opens every new or changed PDF of the built units: same page count as
    the index says, every page loads, searchable ones have text. A locked
    one opens with its password (job_passwords)."""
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
                    if doc.needs_pass and not doc.authenticate(passwords.get(f"{unit['id']}/{name}", "")):
                        problems.append(f"{name}: dikunci password")
                        continue
                    if doc.page_count != f["pages"] or doc.page_count == 0:
                        problems.append(f"{name}: terbaca {doc.page_count} dari {f['pages']} halaman")
                        continue
                    text = sum(len(page.get_text()) for page in doc)
                    if f["searchable"] and text == 0:
                        problems.append(f"{name}: teks hilang")
            except Exception:  # a broken file must stop the publish
                problems.append(f"{name}: tidak bisa dibuka")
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
        a unit in the catalog only while its folder exists. Also the APL
        model folders of the jobs, by Job.folder_key."""
        found = {d.name: d for d, _, _ in find_units(self.source)[0]}
        for unit in catalog["units"]:
            found.setdefault(unit["id"], unit_folder(
                self.source, unit["id"], unit.get("section") or DEFAULT_SECTION, unit.get("kelompok", "")))
        for job in jobs:
            found.setdefault(job.folder_key, apl_folder(self.source, job.section, job.unit) if job.apl
                             else unit_folder(self.source, job.unit, job.section, job.kelompok))
        for folder in found.values():
            folder.mkdir(parents=True, exist_ok=True)
        return found

    def restore(self, unit: dict, folder: Path) -> None:
        """Puts a unit's PDFs from units/ back in its folder, and their search
        indexes and previews in dist/: build_packages keeps an index whose
        content did not change, so phones are not told of a new version."""
        for f in unit["files"]:
            target = safe_path(folder, restore_path(f))
            if not target.exists():
                self.bucket.download(f["pdf"]["path"], target)
            for part in ("index", "thumb"):
                key = (f.get(part) or {}).get("path")
                if key and not (self.dist / key).exists():
                    self.bucket.download(key, self.dist / key)

    def fetch_upload(self, key: str, target: Path, password: str | None = None) -> None:
        """Downloads a PDF or APL sheet uploaded for a job, refusing one that
        does not open, or is locked and the job has no right password for it."""
        self.bucket.download(key, target)
        try:
            if target.suffix.lower() == ".xlsx":
                import openpyxl

                openpyxl.load_workbook(target, read_only=True).close()
                return
            import pymupdf

            with pymupdf.open(target) as doc:
                # Opens, but no page can be read without the password.
                locked = doc.needs_pass
                unlocked = not locked or (password is not None and doc.authenticate(password))
        except Exception:
            kind = "Excel" if target.suffix.lower() == ".xlsx" else "PDF"
            raise JobError(f"{target.name} rusak atau bukan {kind}") from None
        if locked and password is None:
            raise JobError(f"{target.name} dikunci password")
        if not unlocked:
            raise JobError(f"Password {target.name} salah")

    def build(self, units: list[str], passwords: dict[str, str]) -> None:
        """build_packages.py on [units]; with none, only the APL sheets.
        passwords: the locked PDFs uploaded this run (see job_passwords)."""
        only = ["--only", *units] if units else ["--apl-only"]
        with tempfile.TemporaryDirectory() as tmp:
            secret = Path(tmp) / "passwords.json"
            secret.write_text(json.dumps(passwords), encoding="utf-8")
            subprocess.run([sys.executable, str(TOOLS / "build_packages.py"), str(self.source), str(self.dist),
                            *only, "--passwords", str(secret)], check=True)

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
        # APL sheets no longer listed (deleted, or renamed by a new title).
        new_paths = catalog_paths(new)
        removed += sorted(e["json"]["path"] for e in old.get("apl", []) if e["json"]["path"] not in new_paths)
        for key in removed:
            print(f"delete  {key}")
            self.bucket.delete(key)
        return to_upload

    def save_sheets(self, jobs: list[Job], folders: dict[str, Path]) -> None:
        """Writes the APL jobs' sheets to source/ (where sheets are kept).
        A sheet replaced or deleted goes to trash/ first, with where it was,
        so Kelola manual can put it back."""
        day = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        for job in jobs:
            if not job.apl:
                continue
            folder = folders[job.folder_key]
            prefix = SOURCE + folder.relative_to(self.source).as_posix() + "/"
            for action in job.actions:
                key = prefix + action["path"]
                if self.bucket.exists(key):
                    self.bucket.copy(key, f"{TRASH}{day}/{key}", metadata={
                        "apl": "1", "unit": job.unit, "section": job.section, "source_path": action["path"]})
                if action["op"] == "put":
                    self.bucket.upload(folder / action["path"], key)
                else:
                    self.bucket.delete(key)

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


def job_passwords(jobs: list[Job]) -> dict[str, str]:
    """{"UNIT/path in the unit folder": password} of the locked PDFs the
    jobs upload. Kept only in the job (inbox/, removed once published),
    never in the catalog or the settings."""
    return {f"{job.unit}/{a['path']}": a["password"]
            for job in jobs if not job.apl for a in job.actions if a.get("op") == "put" and "password" in a}


def apply_jobs(bucket, jobs: list[Job], folders: dict[str, Path], built: set[str], fetch) -> list[Job]:
    """Applies each job to its folder. A job that cannot be done (a broken
    upload, a missing file) fails alone and changes nothing; a unit whose
    jobs all failed leaves [built], so the others still go out.
    Returns the jobs that go on."""
    left = []
    for job in jobs:
        try:
            apply_actions(folders[job.folder_key], job.actions, fetch, job.suffix)
            left.append(job)
        except JobError as e:
            set_status(bucket, job, "failed", str(e), step="building")
    built.difference_update({job.unit for job in jobs if not job.apl} - {job.unit for job in left if not job.apl})
    return left


def run(bucket, work: Path, extra_units: list[str]) -> int:
    jobs = queued_jobs(bucket)
    if not jobs and not extra_units:
        print("Tidak ada antrean.")
        return 0
    job_run = Run(bucket, work)
    old = job_run.prepare()
    folders = job_run.folders(old, jobs)
    asked = {u.upper() for u in extra_units} | {job.unit.upper() for job in jobs if not job.apl}
    units = {d.name for d, _, _ in find_units(job_run.source)[0]} | {u["id"] for u in old["units"]}
    units |= {job.unit for job in jobs if not job.apl}
    built = {name for name in units if name.upper() in asked}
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
        if not jobs and not extra_units:
            return 1
        passwords = job_passwords(jobs)
        job_run.build(sorted(built), passwords)

        mark("verifying")
        new = json.loads((job_run.dist / CATALOG).read_text())
        problems = (catalog_problems(old, new, built, apl_changes(jobs))
                    + pdf_problems(job_run.dist, old, new, built, passwords))
        if problems:
            raise JobError("; ".join(problems))

        mark("publishing")
        uploaded = job_run.publish(old, new, built)
        job_run.save_sheets(jobs, folders)
        job_run.save_settings(folders, built)
    except Exception as e:  # every job must end as failed, whatever broke
        if isinstance(e, JobError):
            message = str(e)
        else:
            traceback.print_exc()
            message = "Error server, cek log Build manual di GitHub Actions"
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
