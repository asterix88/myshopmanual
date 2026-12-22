"""APL folders in source/: built into dist/apl and listed in the catalog."""

import json
import tempfile
import unittest
from pathlib import Path

import openpyxl

from apl_build import build_apl
from sections import find_units

NOW = "2026-12-22T00:00:00+00:00"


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
        track = self.source / "SECTION TRACK"
        xlsx(track / "APL" / "PC210" / "E5138 APL PC210-10M0 - OVH UC.xlsx", rows)
        xlsx(track / "APL" / "PC210" / "~$E5138 APL PC210-10M0 - OVH UC.xlsx", rows)
        xlsx(track / "APL" / "D85" / "D5842 APL D85ESS-2 - OVH ENGINE.xlsx", rows)
        xlsx(self.source / "Section Wheel" / "apl" / "hd785" / "W100 APL HD785-7 - OVH TM.xlsx", rows)
        (track / "EXCAVATOR" / "PC210").mkdir(parents=True)
        (track / "EXCAVATOR" / "PC210" / "sm.pdf").write_bytes(b"%PDF")

    def tearDown(self):
        self.tmp.cleanup()

    def test_entries_and_files(self):
        apl = build_apl(self.source, self.dist, [], NOW)
        self.assertEqual([(e["section"], e["model"], e["code"], e["unit"]) for e in apl],
                         [("TRACK", "D85", "D5842", "D85ESS-2"), ("TRACK", "PC210", "E5138", "PC210-10M0"),
                          ("WHEEL", "HD785", "W100", "HD785-7")])
        pc = apl[1]
        self.assertEqual(pc["parts"], 2)
        self.assertEqual(pc["json"]["path"], "apl/TRACK/PC210/e5138-apl-pc210-10m0-ovh-uc.json")
        data = json.loads((self.dist / pc["json"]["path"]).read_text(encoding="utf-8"))
        self.assertEqual(sum(1 for c in data["sheets"][0]["cells"] if c.get("pn")), 2)

    def test_unchanged_file_is_not_converted_again(self):
        first = build_apl(self.source, self.dist, [], NOW)
        target = self.dist / first[0]["json"]["path"]
        target.write_text("kept")
        again = build_apl(self.source, self.dist, first, NOW)
        self.assertEqual(again, first)
        self.assertEqual(target.read_text(), "kept")

    def test_apl_folder_is_not_a_unit(self):
        units, _ = find_units(self.source)
        self.assertEqual([(u.name, s, k) for u, s, k in units], [("PC210", "TRACK", "EXCAVATOR")])

    def test_apl_without_section_is_track(self):
        xlsx(self.source / "APL" / "PC500" / "E1 APL PC500LC-10 - OVH.xlsx", [["PART NUMBER"], ["208-70-00001"]])
        apl = build_apl(self.source, self.dist, [], NOW)
        self.assertIn(("TRACK", "PC500"), [(e["section"], e["model"]) for e in apl])

    def test_no_apl_folder(self):
        empty = Path(self.tmp.name) / "empty"
        empty.mkdir()
        self.assertEqual(build_apl(empty, self.dist, [], NOW), [])


if __name__ == "__main__":
    unittest.main()
