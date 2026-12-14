"""APL files for the app: source/APL/<MODEL>/*.xlsx -> dist/apl/<MODEL>/<id>.json.

The folder names the model (PC210, D85); the file name gives the APL code
and unit, e.g. "E5138 APL PC210-10M0 - OVH UC PART II PLAN JANUARI 2027.xlsx".
catalog.json lists them under "apl"; the app downloads every one in the
background and limits Cari opened from a sheet to that model's manuals.
A file is converted again only when the .xlsx changed.
"""

import hashlib
import json
from pathlib import Path

import apl_json

# The top folder in source/ holding the APL model folders (any case).
APL_FOLDER = "APL"


def apl_root(source: Path) -> Path | None:
    for d in source.iterdir():
        if d.is_dir() and d.name.upper() == APL_FOLDER:
            return d
    return None


def _sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def build_apl(source: Path, dist: Path, previous: list[dict]) -> list[dict]:
    """Every APL as a catalog entry, sorted by model then title. Excel's
    lock files (~$name.xlsx) and files loose in APL/ are skipped."""
    root = apl_root(source)
    if root is None:
        return []
    before = {(e.get("model"), e.get("file")): e for e in previous}
    entries = []
    for loose in sorted(root.glob("*.xlsx")):
        print(f"  PERINGATAN: {loose.name} langsung di folder APL diabaikan, taruh di APL\\<MODEL>\\")
    for model_dir in sorted(d for d in root.iterdir() if d.is_dir()):
        model = model_dir.name.strip().upper()
        for xlsx in sorted(model_dir.glob("*.xlsx")):
            if xlsx.name.startswith("~$"):
                continue
            source_sha = _sha(xlsx)
            old = before.get((model, xlsx.name))
            target = dist / "apl" / model / f"{apl_json.id_from_name(xlsx.stem)}.json"
            if old and old.get("source_sha256") == source_sha and target.exists():
                entries.append(old)
                continue
            try:
                data = apl_json.convert(xlsx)
            except Exception as e:  # a broken or password-protected file
                print(f"  GAGAL: {model}\\{xlsx.name}: {e}")
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
            entries.append({
                "id": data["id"],
                "file": xlsx.name,
                "code": data["code"],
                "unit": data["unit"] or model,
                "model": model,
                "title": data["title"],
                "parts": data["parts"],
                "json": {"path": f"apl/{model}/{target.name}", "size": target.stat().st_size,
                         "sha256": _sha(target)},
                "source_sha256": source_sha,
            })
            print(f"  APL {model}: {xlsx.name} ({data['parts']} part number)")
    entries.sort(key=lambda e: (e["model"], e["title"], e["id"]))
    return entries
