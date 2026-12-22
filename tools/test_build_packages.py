"""Tests for build_packages.py helpers:
python -m unittest discover -s tools -p 'test_*.py'"""

import sqlite3
import tempfile
import unittest
from pathlib import Path

import build_packages as bp

ARGS = ("SM PC210", "shop", ["Engine oil", "Hydraulic pump"], [[1, "Engine", 1]], True)


class UpdateIndexTest(unittest.TestCase):
    def test_same_content_keeps_the_old_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "sm.sqlite"
            bp.write_index(path, *ARGS)
            # Another SQLite version writes other bytes for the same rows.
            db = sqlite3.connect(path)
            db.execute("PRAGMA user_version = 7")
            db.close()
            before = {"sha256": bp.sha256_of(path)}

            bp.update_index(path, before, *ARGS)
            self.assertEqual(bp.sha256_of(path), before["sha256"])
            self.assertEqual([p.name for p in Path(tmp).iterdir()], ["sm.sqlite"])

    def test_changed_content_replaces_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "sm.sqlite"
            bp.write_index(path, *ARGS)
            before = {"sha256": bp.sha256_of(path)}

            bp.update_index(path, before, "SM PC210", "shop", ["Engine oil", "Swing motor"], [[1, "Engine", 1]], True)
            self.assertNotEqual(bp.sha256_of(path), before["sha256"])

    def test_a_file_not_from_the_last_run_is_rewritten(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "sm.sqlite"
            path.write_bytes(b"stale")
            bp.update_index(path, {"sha256": "x"}, *ARGS)
            self.assertEqual(len(bp.index_content(path)), 64)


if __name__ == "__main__":
    unittest.main()


class LockedPdfTest(unittest.TestCase):
    def test_locked_pdf_is_indexed_with_its_password_and_shipped_locked(self):
        import pymupdf

        with tempfile.TemporaryDirectory() as tmp:
            unit_dir = Path(tmp) / "src" / "PC210"
            (unit_dir / "Training").mkdir(parents=True)
            pdf = unit_dir / "Training" / "Hydraulic.pdf"
            doc = pymupdf.open()
            doc.new_page().insert_text((72, 72), "Main relief valve limits the highest pressure of the circuit to 31.4 MPa")
            doc.save(pdf, encryption=pymupdf.PDF_ENCRYPT_AES_256, user_pw="trainer", owner_pw="o")
            dist = Path(tmp) / "dist"

            unit = bp.build_unit(unit_dir, dist, True, {}, "now", None, {"PC210/Training/Hydraulic.pdf": "trainer"})
            entry, = unit["files"]
            self.assertTrue(entry["locked"])
            self.assertNotIn("thumb", entry)
            with pymupdf.open(dist / entry["pdf"]["path"]) as shipped:
                self.assertTrue(shipped.needs_pass)
            db = sqlite3.connect(dist / entry["index"]["path"])
            self.assertEqual(db.execute("SELECT page FROM pages WHERE pages MATCH 'relief'").fetchall(), [(1,)])
            db.close()
            self.assertEqual(list((dist / ".unlocked").iterdir()), [])

            # The next build of the unit has no password: the entry stays.
            again = bp.build_unit(unit_dir, dist, True, unit, "later", None)
            self.assertEqual(again["files"], unit["files"])
            # Without the last build's files it can't be read: left out.
            fresh = bp.build_unit(unit_dir, Path(tmp) / "dist2", True, {}, "now", None)
            self.assertEqual(fresh["files"], [])
