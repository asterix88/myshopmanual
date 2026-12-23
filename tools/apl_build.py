"""APL files for the app, kept like the manuals: per section.

    source/SECTION TRACK/APL/PC210/E5138 APL PC210-10M0 - OVH UC ....xlsx
    source/SECTION WHEEL/APL/HD785/....xlsx
    source/APL/PC210/....xlsx          (no section folder: TRACK)

become dist/apl/<SECTION>/<MODEL>/<id>.json, listed in catalog.json under
"apl" with their section; the server gives each phone only its sections'
APL (ai-worker/src/sections.ts). The model folder (PC210) limits Cari
opened from a sheet to that model's manuals. A file is converted again
only when the .xlsx (or apl_json.VERSION) changed.
"""

import hashlib
import json
from pathlib import Path

import apl_json
from sections import APL_FOLDER, DEFAULT_SECTION, section_name


def apl_folders(source: Path) -> list[tuple[Path, str]]:
    """Every APL folder with its section, sorted by section."""
    found = []
    for top in source.iterdir():
        if not top.is_dir():
            continue
        if top.name.upper() == APL_FOLDER:
            found.append((top, DEFAULT_SECTION))
            continue
        section = section_name(top)
        if section is None:
            continue
        for sub in top.iterdir():
            if sub.is_dir() and sub.name.upper() == APL_FOLDER:
                found.append((sub, section))
    return sorted(found, key=lambda f: (f[1], str(f[0])))


def _sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def build_apl(source: Path, dist: Path, previous: list[dict], now: str) -> list[dict]:
    """Every APL as a catalog entry, sorted by section, model, title. Excel's
    lock files (~$name.xlsx) and files loose in an APL folder are skipped.
    size and updated_at (the .xlsx's) are for Kelola manual."""
    before = {(e.get("section"), e.get("model"), e.get("file")): e for e in previous}
    entries = []
    for root, section in apl_folders(source):
        for loose in sorted(root.glob("*.xlsx")):
            print(f"  PERINGATAN: {loose.name} langsung di folder APL diabaikan, taruh di APL\\<MODEL>\\")
        for model_dir in sorted(d for d in root.iterdir() if d.is_dir()):
            model = model_dir.name.strip().upper()
            for xlsx in sorted(model_dir.glob("*.xlsx")):
                if xlsx.name.startswith("~$"):
                    continue
                source_sha = _sha(xlsx)
                old = before.get((section, model, xlsx.name))
                target = dist / "apl" / section / model / f"{apl_json.id_from_name(xlsx.stem)}.json"
                unchanged = (old is not None and old.get("source_sha256") == source_sha
                             and old.get("converter") == apl_json.VERSION)
                if unchanged and target.exists():
                    entries.append(old)
                    continue
                try:
                    data = apl_json.convert(xlsx)
                except Exception as e:  # a broken or password-protected file
                    print(f"  GAGAL: {section} {model}\\{xlsx.name}: {e}")
                    continue
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
                entries.append({
                    "id": data["id"],
                    "file": xlsx.name,
                    "code": data["code"],
                    "unit": data["unit"] or model,
                    "model": model,
                    "section": section,
                    "title": data["title"],
                    "parts": data["parts"],
                    "json": {"path": f"apl/{section}/{model}/{target.name}", "size": target.stat().st_size,
                             "sha256": _sha(target)},
                    "source_sha256": source_sha,
                    "converter": apl_json.VERSION,
                    "size": xlsx.stat().st_size,
                    # A server build converts every sheet again (no dist/ kept): same file, same date.
                    "updated_at": old.get("updated_at", now) if unchanged else now,
                })
                print(f"  APL {section} {model}: {xlsx.name} ({data['parts']} part number)")
    entries.sort(key=lambda e: (e["section"], e["model"], e["title"], e["id"]))
    return entries
