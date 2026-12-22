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
