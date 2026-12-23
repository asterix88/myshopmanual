#!/usr/bin/env python3
"""Turn APL Excel files (.xlsx) into the JSON the app's APL menu draws.

The app shows each sheet like Excel: column widths, merged cells, fill
(theme colours and conditional formatting too, see apl_colors.py) and bold,
text that spills into empty cells to its right, and numbers in the
cell's own format (Rp 2.425.000,00). Formulas are not worked out here: the
values Excel saved with the file are used, so save the file in Excel first.

The PART NUMBER column is found from its header (PART NUMBER, PART NO,
P/N); the app offers a search on the cells under it.

    python tools/apl_json.py OUT_DIR file1.xlsx [file2.xlsx ...]

writes OUT_DIR/<id>.json per file and OUT_DIR/index.json listing them.
The unit code (PC210-10M0) and the APL code (E5138) are read from the
file name, e.g. "E5138 APL PC210-10M0 - OVH UC PART II PLAN JANUARI 2027".
"""

import json
import re
import sys
from pathlib import Path

import openpyxl

from apl_colors import ThemeColors, conditional_styles
from openpyxl.utils import get_column_letter

# Raised when the output changes, so files converted before are converted again.
VERSION = 2

PN_HEADER = re.compile(r"^\s*(PART\s*(NUMBER|NO\.?|NUM)|P\s*/\s*N|PN)\s*$", re.I)
# Excel column width (characters) to pixels at 100 %.
CHAR_PX = 7


def id_from_name(stem: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", stem.lower()).strip("-")[:80]


def name_parts(stem: str) -> dict:
    """E5138 APL PC210-10M0 - OVH UC PART II PLAN JANUARI 2027."""
    m = re.match(r"\s*(\S+)\s+APL\s+(\S+)\s*-\s*(.+)$", stem, re.I)
    if not m:
        return {"code": "", "unit": "", "title": stem.strip()}
    return {"code": m.group(1), "unit": m.group(2).upper(), "title": m.group(3).strip()}


def id_number(v: float, decimals: int) -> str:
    s = f"{v:,.{decimals}f}"
    return s.replace(",", "X").replace(".", ",").replace("X", ".")


def fmt(value, number_format: str) -> str:
    if value is None:
        return ""
    if isinstance(value, bool):
        return "TRUE" if value else "FALSE"
    if isinstance(value, (int, float)):
        nf = number_format or "General"
        decimals = 2 if "0.00" in nf else 0
        if "Rp" in nf:
            return "Rp -" if value == 0 else "Rp " + id_number(value, decimals)
        if "#,##0" in nf:
            return "-" if value == 0 and '"-"' in nf else id_number(value, decimals)
        if float(value).is_integer():
            return str(int(value))
        return id_number(value, 2).rstrip("0").rstrip(",")
    if hasattr(value, "strftime"):
        return value.strftime("%d/%m/%Y")
    return str(value).strip()


def dark(hexcolor: str) -> bool:
    r, g, b = (int(hexcolor[i:i + 2], 16) for i in (0, 2, 4))
    return 0.299 * r + 0.587 * g + 0.114 * b < 140


def sheet_json(ws_val, ws_fmt, colors: ThemeColors) -> dict | None:
    max_r, max_c = ws_fmt.max_row, ws_fmt.max_column
    # Trim empty trailing rows and columns (Excel keeps formatted blanks).
    last_r = last_c = 0
    for r in range(1, max_r + 1):
        for c in range(1, max_c + 1):
            if ws_val.cell(r, c).value not in (None, ""):
                last_r, last_c = max(last_r, r), max(last_c, c)
    if not last_r:
        return None

    widths = []
    for c in range(1, last_c + 1):
        dim = ws_fmt.column_dimensions.get(get_column_letter(c))
        w = dim.width if dim is not None and dim.width else 8.43
        hidden = dim is not None and dim.hidden
        widths.append(0 if hidden else round(w * CHAR_PX + 5))

    heights = []
    for r in range(1, last_r + 1):
        dim = ws_fmt.row_dimensions.get(r)
        h = dim.height if dim is not None and dim.height else 15
        hidden = dim is not None and dim.hidden
        heights.append(0 if hidden else round(h * 4 / 3))

    merged = {}
    covered = set()
    for m in ws_fmt.merged_cells.ranges:
        if m.min_row > last_r or m.min_col > last_c:
            continue
        merged[(m.min_row, m.min_col)] = (min(m.max_col, last_c) - m.min_col + 1, min(m.max_row, last_r) - m.min_row + 1)
        for r in range(m.min_row, m.max_row + 1):
            for c in range(m.min_col, m.max_col + 1):
                if (r, c) != (m.min_row, m.min_col):
                    covered.add((r, c))

    styles: list[dict] = []
    style_ids: dict[str, int] = {}

    conditional = conditional_styles(ws_fmt, ws_val, colors)

    def style_of(cell, value) -> int:
        rule = conditional.get((cell.row, cell.column), {})
        fill = rule.get("bg") or colors.fill(cell.fill)
        font_color = rule.get("fg") or (colors.rgb(cell.font.color) if cell.font is not None else None)
        if font_color == "000000":
            font_color = None  # Excel's automatic text colour
        if font_color is None and fill and dark(fill):
            font_color = "FFFFFF"
        align = cell.alignment.horizontal if cell.alignment is not None else None
        if align in ("center", "centerContinuous"):
            al = "c"
        elif align == "right" or (align in (None, "general") and isinstance(value, (int, float))):
            al = "r"
        else:
            al = "l"
        s = {"al": al}
        if rule.get("b") or (cell.font is not None and cell.font.b):
            s["b"] = 1
        if cell.font is not None and cell.font.i:
            s["i"] = 1
        if fill:
            s["bg"] = fill
        if font_color and font_color != "000000":
            s["fg"] = font_color
        key = json.dumps(s, sort_keys=True)
        if key not in style_ids:
            style_ids[key] = len(styles)
            styles.append(s)
        return style_ids[key]

    pn_col = None
    pn_header_row = None
    cells = []
    for r in range(1, last_r + 1):
        for c in range(1, last_c + 1):
            if (r, c) in covered:
                continue
            cf = ws_fmt.cell(r, c)
            value = ws_val.cell(r, c).value
            text = fmt(value, cf.number_format)
            st = style_of(cf, value)
            span = merged.get((r, c), (1, 1))
            if not text and "bg" not in styles[st] and span == (1, 1):
                continue
            if pn_col is None and text and PN_HEADER.match(text):
                pn_col, pn_header_row = c, r
            # Excel lets left-aligned text run on into empty cells to its right.
            spill = span[0]
            if text and styles[st]["al"] == "l" and span == (1, 1):
                while c + spill <= last_c and ws_val.cell(r, c + spill).value in (None, "") and (r, c + spill) not in covered and (r, c + spill) not in merged:
                    spill += 1
            cell = {"r": r, "c": c, "t": text, "s": st}
            if span != (1, 1):
                cell["cs"], cell["rs"] = span
            if spill != span[0]:
                cell["sp"] = spill
            cells.append(cell)

    for cell in cells:
        if pn_col is not None and cell["c"] == pn_col and cell["r"] > pn_header_row and cell["t"]:
            cell["pn"] = 1

    return {
        "name": ws_fmt.title.strip(),
        "widths": widths,
        "heights": heights,
        "styles": styles,
        "cells": cells,
    }


def convert(path: Path) -> dict:
    wb_val = openpyxl.load_workbook(path, data_only=True)
    wb_fmt = openpyxl.load_workbook(path)
    colors = ThemeColors(wb_fmt)
    sheets = []
    for ws_fmt in wb_fmt.worksheets:
        if ws_fmt.sheet_state != "visible":
            continue
        sj = sheet_json(wb_val[ws_fmt.title], ws_fmt, colors)
        if sj:
            sheets.append(sj)
    # Open on the sheet with part numbers, like the planner usually does.
    first = next((i for i, s in enumerate(sheets) if any(c.get("pn") for c in s["cells"])), 0)
    parts = name_parts(path.stem)
    pn = sum(1 for s in sheets for c in s["cells"] if c.get("pn"))
    return {"id": id_from_name(path.stem), "file": path.name, **parts, "parts": pn, "start": first, "sheets": sheets}


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print(__doc__)
        return 2
    out = Path(argv[1])
    out.mkdir(parents=True, exist_ok=True)
    index = []
    for name in argv[2:]:
        data = convert(Path(name))
        (out / f"{data['id']}.json").write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        index.append({k: data[k] for k in ("id", "file", "code", "unit", "title", "parts")})
        print(f"{data['file']}: {len(data['sheets'])} sheet, {data['parts']} part number")
    index.sort(key=lambda e: (e["unit"], e["title"]))
    (out / "index.json").write_text(json.dumps(index, ensure_ascii=False, indent=1), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
