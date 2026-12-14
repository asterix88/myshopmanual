"""APL folders in source/: built into dist/apl and listed in the catalog."""

import json
import tempfile
import unittest
from pathlib import Path

import openpyxl

from apl_build import build_apl
from sections import find_units


def xlsx(path: Path, rows: list[list]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    wb = openpyxl.Workbook()
    ws = wb.active
    for row in rows:
        ws.append(row)
    wb.save(path)


class BuildApl(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.source = Path(self.tmp.name) / "source"
        self.dist = Path(self.tmp.name) / "dist"
        rows = [["NO", "PART NUMBER", "DESCRIPTION", "QTY"], [1, "20Y-30-00750", "TRACK ROLLER", 2],
                [2, "6754-61-4111", "TENSIONER", 1]]
        xlsx(self.source / "APL" / "PC210" / "E5138 APL PC210-10M0 - OVH UC.xlsx", rows)
        xlsx(self.source / "APL" / "PC210" / "~$E5138 APL PC210-10M0 - OVH UC.xlsx", rows)
        xlsx(self.source / "APL" / "D85" / "D5842 APL D85ESS-2 - OVH ENGINE.xlsx", rows)
        (self.source / "PC210").mkdir()
        (self.source / "PC210" / "sm.pdf").write_bytes(b"%PDF")

    def tearDown(self):
        self.tmp.cleanup()

    def test_entries_and_files(self):
        apl = build_apl(self.source, self.dist, [])
        self.assertEqual([(e["model"], e["code"], e["unit"]) for e in apl],
                         [("D85", "D5842", "D85ESS-2"), ("PC210", "E5138", "PC210-10M0")])
        pc = apl[1]
        self.assertEqual(pc["parts"], 2)
        self.assertEqual(pc["json"]["path"], "apl/PC210/e5138-apl-pc210-10m0-ovh-uc.json")
        data = json.loads((self.dist / pc["json"]["path"]).read_text(encoding="utf-8"))
        self.assertEqual(sum(1 for c in data["sheets"][0]["cells"] if c.get("pn")), 2)

    def test_unchanged_file_is_not_converted_again(self):
        first = build_apl(self.source, self.dist, [])
        target = self.dist / first[0]["json"]["path"]
        target.write_text("kept")
        again = build_apl(self.source, self.dist, first)
        self.assertEqual(again, first)
        self.assertEqual(target.read_text(), "kept")

    def test_apl_folder_is_not_a_unit(self):
        units, _ = find_units(self.source)
        self.assertEqual([u.name for u, _, _ in units], ["PC210"])

    def test_no_apl_folder(self):
        empty = Path(self.tmp.name) / "empty"
        empty.mkdir()
        self.assertEqual(build_apl(empty, self.dist, []), [])


if __name__ == "__main__":
    unittest.main()
