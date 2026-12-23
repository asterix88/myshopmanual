"""APL sheets keep Excel's theme colours and conditional formatting."""

import tempfile
import unittest
from pathlib import Path

import openpyxl
from openpyxl.formatting.rule import CellIsRule, ColorScaleRule, FormulaRule, Rule
from openpyxl.styles import Font, PatternFill
from openpyxl.styles.colors import Color
from openpyxl.styles.differential import DifferentialStyle

import apl_json
from apl_colors import _tinted


def cell(sheet: dict, ref: str) -> dict:
    col = openpyxl.utils.column_index_from_string(ref.rstrip("0123456789"))
    row = int(ref[len(ref.rstrip("0123456789")):])
    return next(c for c in sheet["cells"] if (c["r"], c["c"]) == (row, col))


class AplColorsTest(unittest.TestCase):
    def convert(self, build) -> dict:
        wb = openpyxl.Workbook()
        ws = wb.active
        ws.append(["NO", "PART NUMBER", "DESCRIPTION", "QTY", "STOCK"])
        ws.append([1, "20Y-30-00750", "TRACK ROLLER", 4, "INDENT"])
        ws.append([2, "20Y-27-77110", "SPROCKET", 18, "TJE"])
        ws.append([3, "07000-12145", "O-RING", 2, "KMSI PLB"])
        build(ws)
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "E1 APL PC210-10M0 - TES.xlsx"
            wb.save(path)
            data = apl_json.convert(path)
        sheet = data["sheets"][0]
        return sheet, lambda ref: sheet["styles"][cell(sheet, ref)["s"]]

    def test_theme_fill_and_tint(self):
        def build(ws):
            ws["C2"].fill = PatternFill("solid", fgColor=Color(theme=5))  # accent2
            ws["C3"].fill = PatternFill("solid", fgColor=Color(theme=4, tint=0.7999))
        _, style = self.convert(build)
        self.assertEqual(style("C2")["bg"], "C0504D")  # the file's own theme (openpyxl: Office 2007)
        self.assertEqual(style("C3")["bg"], _tinted("4F81BD", 0.7999))
        self.assertNotIn("bg", style("C4"))

    def test_conditional_rules(self):
        def build(ws):
            yellow = PatternFill(start_color="FFFF00", end_color="FFFF00", fill_type="solid")
            ws.conditional_formatting.add("D2:D4", CellIsRule(operator="greaterThan", formula=["10"], fill=yellow))
            # The whole row of parts that are still INDENT.
            red = DifferentialStyle(fill=PatternFill(bgColor="FFC7CE", fill_type="solid"), font=Font(color="9C0006", b=True))
            ws.conditional_formatting.add("A2:E4", Rule(type="expression", formula=['$E2="INDENT"'], dxf=red))
            text = DifferentialStyle(fill=PatternFill(bgColor="C6EFCE", fill_type="solid"))
            ws.conditional_formatting.add("C2:C4", Rule(type="containsText", operator="containsText", text="ring",
                                                        formula=['NOT(ISERROR(SEARCH("ring",C2)))'], dxf=text))
        _, style = self.convert(build)
        self.assertEqual(style("D3")["bg"], "FFFF00")
        self.assertNotIn("bg", style("D4"))
        self.assertEqual((style("A2")["bg"], style("A2")["fg"], style("A2").get("b")), ("FFC7CE", "9C0006", 1))
        self.assertEqual(style("E2")["bg"], "FFC7CE")
        self.assertNotIn("bg", style("A3"))
        self.assertEqual(style("C4")["bg"], "C6EFCE")

    def test_color_scale(self):
        def build(ws):
            ws.conditional_formatting.add("D2:D4", ColorScaleRule(start_type="min", start_color="FFFFFF",
                                                                  end_type="max", end_color="FF000000"))
        _, style = self.convert(build)
        self.assertEqual(style("D4")["bg"], "FFFFFF")  # 2, the smallest
        self.assertEqual(style("D3")["bg"], "000000")  # 18, the biggest

    def test_formula_we_cannot_read_leaves_cells(self):
        def build(ws):
            red = DifferentialStyle(fill=PatternFill(bgColor="FF0000", fill_type="solid"))
            ws.conditional_formatting.add("A2:E4", Rule(type="expression", formula=["VLOOKUP(B2,X:Y,2,0)>1"], dxf=red))
        sheet, style = self.convert(build)
        self.assertNotIn("bg", style("B2"))
        self.assertTrue(cell(sheet, "B2")["t"])


if __name__ == "__main__":
    unittest.main()
