"""Sheets of jadwal.xlsx (upload_jadwal.parse)."""

import unittest

from upload_jadwal import parse

HEADER = ["MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY", "SUNDAY"]


class Parse(unittest.TestCase):
    def test_title_row_then_days_and_units(self):
        rows = [["SCHEDULE INSPECTION TRACK"], [""], HEADER, ["E51230", "E51228", "", "E51230", "D5133", "", "E2028"],
                ["e-52027", "", "", "", "D5133", "", ""]]
        schedule, problems = parse({"SCHEDULE INSPECTION TRACK": rows})
        self.assertEqual(problems, [])
        self.assertEqual(schedule["TRACK"][0], ["E51230", "E52027"])
        self.assertEqual(schedule["TRACK"][3], ["E51230"])
        self.assertEqual(schedule["TRACK"][4], ["D5133"])
        self.assertEqual(schedule["TRACK"][2], [])

    def test_indonesian_days_in_any_order(self):
        rows = [["MINGGU", "Senin", "SELASA", "RABU", "KAMIS", "JUMAT", "SABTU"], ["X1", "X2", "", "", "", "", ""]]
        schedule, _ = parse({"Wheel": rows})
        self.assertEqual(schedule["WHEEL"][6], ["X1"])
        self.assertEqual(schedule["WHEEL"][0], ["X2"])

    def test_unknown_sheet_and_missing_header(self):
        schedule, problems = parse({"Catatan": [["a"]], "SUPPORT": [["SENIN", "SELASA"]]})
        self.assertEqual(schedule, {})
        self.assertEqual(len(problems), 2)


if __name__ == "__main__":
    unittest.main()
