"""Colours of an APL sheet as Excel shows them.

Two things the plain cell style does not give:

- Theme colours (the top rows of Excel's colour picker) are stored as a
  theme slot plus a lighter/darker tint, not as RGB. ThemeColors turns them
  (and the old indexed palette) into RGB.
- Conditional formatting colours cells by rules. conditional_styles works
  the common rules out on the values Excel saved: cell value comparisons,
  text contains / begins / ends, blanks, duplicates, top/bottom, above
  average, simple formulas ($H5="INDENT", $D5>10, ISNUMBER(SEARCH(..)))
  and 2/3-colour scales. Data bars and icon sets are not drawn.
"""

import colorsys
import re
import statistics
import xml.etree.ElementTree as ET

from openpyxl.styles.colors import COLOR_INDEX
from openpyxl.utils import column_index_from_string, range_boundaries

_A = "{http://schemas.openxmlformats.org/drawingml/2006/main}"
# Excel's theme slots: 0 and 1, 2 and 3 are swapped against the XML order.
_SLOTS = ["lt1", "dk1", "lt2", "dk2", "accent1", "accent2", "accent3", "accent4", "accent5", "accent6",
          "hlink", "folHlink"]
# Office's default theme, for files saved without one.
_OFFICE = ["FFFFFF", "000000", "E7E6E6", "44546A", "4472C4", "ED7D31", "A5A5A5", "FFC000", "5B9BD5", "70AD47",
           "0563C1", "954F72"]


def _theme_rgb(xml: bytes | None) -> list[str]:
    if not xml:
        return _OFFICE
    try:
        scheme = ET.fromstring(xml).find(f".//{_A}clrScheme")
    except ET.ParseError:
        return _OFFICE
    if scheme is None:
        return _OFFICE
    colors = {}
    for slot in scheme:
        name = slot.tag.replace(_A, "")
        for c in slot:
            value = c.get("val") if c.tag == f"{_A}srgbClr" else c.get("lastClr")
            if value:
                colors[name] = value.upper()
    return [colors.get(name, default) for name, default in zip(_SLOTS, _OFFICE)]


def _tinted(hexcolor: str, tint: float) -> str:
    """Excel's tint: towards white (positive) or black (negative)."""
    if not tint:
        return hexcolor
    r, g, b = (int(hexcolor[i:i + 2], 16) / 255 for i in (0, 2, 4))
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    l = l * (1 + tint) if tint < 0 else l * (1 - tint) + tint
    r, g, b = colorsys.hls_to_rgb(h, l, s)
    return "".join(f"{round(v * 255):02X}" for v in (r, g, b))


class ThemeColors:
    def __init__(self, workbook):
        self.theme = _theme_rgb(getattr(workbook, "loaded_theme", None))

    def rgb(self, color) -> str | None:
        """RRGGBB of an openpyxl Color, or None for none/automatic."""
        if color is None:
            return None
        kind = getattr(color, "type", None)
        tint = getattr(color, "tint", 0) or 0
        if kind == "rgb":
            v = color.rgb
            if isinstance(v, str) and len(v) == 8 and v != "00000000":
                return _tinted(v[2:].upper(), tint)
            return None
        if kind == "theme":
            i = color.theme
            return _tinted(self.theme[i], tint) if isinstance(i, int) and 0 <= i < len(self.theme) else None
        if kind == "indexed":
            i = color.indexed
            # 64 and up: the system's automatic colours (no fill).
            return _tinted(COLOR_INDEX[i][2:].upper(), tint) if isinstance(i, int) and i < 64 else None
        return None

    def fill(self, fill, differential: bool = False) -> str | None:
        """The colour of a solid fill. Conditional formats keep it in bgColor."""
        if fill is None:
            return None
        if differential:
            return self.rgb(fill.bgColor) or self.rgb(fill.fgColor)
        return self.rgb(fill.fgColor) if fill.fill_type == "solid" else None


# Conditional formatting --------------------------------------------------

_REF = re.compile(r"(\$?)([A-Z]{1,3})(\$?)(\d+)")
_COMPARE = re.compile(r"^\s*(.+?)\s*(<>|>=|<=|=|>|<)\s*(.+?)\s*$")
_SEARCH = re.compile(r'^\s*(NOT\()?\s*ISNUMBER\(\s*(SEARCH|FIND)\(\s*"([^"]*)"\s*,\s*([$A-Z0-9]+)\s*\)\s*\)\s*\)?\s*$', re.I)


def _number(v):
    if isinstance(v, bool):
        return None
    if isinstance(v, (int, float)):
        return float(v)
    return None


class _Values:
    """Cell values for rules, with references moved like Excel does when a
    rule written for the range's first cell is applied to another cell."""

    def __init__(self, ws_val):
        self.ws = ws_val

    def at(self, r: int, c: int):
        return self.ws.cell(r, c).value

    def operand(self, text: str, origin: tuple[int, int], cell: tuple[int, int]):
        text = text.strip().lstrip("=")
        if len(text) >= 2 and text[0] == text[-1] == '"':
            return text[1:-1]
        try:
            return float(text)
        except ValueError:
            pass
        if text.upper() in ("TRUE", "FALSE"):
            return text.upper() == "TRUE"
        m = _REF.fullmatch(text.upper())
        if m:
            return self.at(*self.ref(m, origin, cell))
        raise ValueError(text)

    @staticmethod
    def ref(m, origin, cell) -> tuple[int, int]:
        col_abs, col, row_abs, row = m.groups()
        r, c = int(row), column_index_from_string(col)
        if not row_abs:
            r += cell[0] - origin[0]
        if not col_abs:
            c += cell[1] - origin[1]
        return r, c


def _compare(a, op: str, b) -> bool:
    na, nb = _number(a), _number(b)
    if na is not None and nb is not None:
        x, y = na, nb
    elif op in ("=", "<>") or (na is None and nb is None):
        # Text: case-insensitive, alphabetical for < and >.
        x, y = str("" if a is None else a).strip().lower(), str("" if b is None else b).strip().lower()
    else:
        return False  # text against a number: never bigger or smaller
    return {"=": x == y, "<>": x != y, ">": x > y, "<": x < y, ">=": x >= y, "<=": x <= y}[op]


_CELL_IS = {"equal": "=", "notEqual": "<>", "greaterThan": ">", "lessThan": "<",
            "greaterThanOrEqual": ">=", "lessThanOrEqual": "<="}


def _expression(formula: str, values: _Values, origin, cell) -> bool:
    m = _SEARCH.match(formula)
    if m:
        negate, how, needle, ref = m.groups()
        found_ref = _REF.fullmatch(ref.upper())
        if not found_ref:
            raise ValueError(formula)
        hay = str(values.at(*values.ref(found_ref, origin, cell)) or "")
        found = (needle.lower() in hay.lower()) if how.upper() == "SEARCH" else (needle in hay)
        return found != bool(negate)
    m = _COMPARE.match(formula.lstrip("="))
    if m:
        left, op, right = m.groups()
        return _compare(values.operand(left, origin, cell), op, values.operand(right, origin, cell))
    raise ValueError(formula)


def _scale_color(colors: list[str], points: list[float], v: float) -> str:
    if v <= points[0]:
        return colors[0]
    for i in range(1, len(points)):
        if v <= points[i]:
            lo, hi = points[i - 1], points[i]
            t = 0 if hi == lo else (v - lo) / (hi - lo)
            a, b = colors[i - 1], colors[i]
            return "".join(f"{round(int(a[k:k + 2], 16) + (int(b[k:k + 2], 16) - int(a[k:k + 2], 16)) * t):02X}"
                           for k in (0, 2, 4))
    return colors[-1]


def _cfvo_value(cfvo, numbers: list[float]) -> float:
    kind = cfvo.type
    if kind == "min":
        return min(numbers)
    if kind == "max":
        return max(numbers)
    v = float(cfvo.val)
    if kind == "percent":
        lo, hi = min(numbers), max(numbers)
        return lo + (hi - lo) * v / 100
    if kind == "percentile":
        ordered = sorted(numbers)
        k = (len(ordered) - 1) * v / 100
        f = int(k)
        return ordered[f] + (ordered[min(f + 1, len(ordered) - 1)] - ordered[f]) * (k - f)
    return v  # num


def conditional_styles(ws_fmt, ws_val, colors: ThemeColors) -> dict:
    """{(row, col): {"bg": RRGGBB, "fg": RRGGBB, "b": 1}} from the sheet's
    conditional formatting; a rule with higher priority wins per property."""
    values = _Values(ws_val)
    rules = []
    for cf in ws_fmt.conditional_formatting:
        ranges = [range_boundaries(str(r)) for r in cf.sqref.ranges]
        for rule in cf.rules:
            rules.append((rule.priority or 0, ranges, rule))
    rules.sort(key=lambda x: x[0])
    out: dict[tuple[int, int], dict] = {}
    stopped: set[tuple[int, int]] = set()
    for _, ranges, rule in rules:
        cells = [(r, c) for (c0, r0, c1, r1) in ranges for r in range(r0, r1 + 1) for c in range(c0, c1 + 1)]
        origin = (ranges[0][1], ranges[0][0])
        try:
            hits = _rule_hits(rule, cells, origin, values, colors)
        except (ValueError, TypeError, IndexError, KeyError, statistics.StatisticsError):
            continue  # a formula or rule we can't work out: leave the cells as they are
        # openpyxl puts the rule's differential style (dxfId) on rule.dxf.
        style = _dxf_style(rule.dxf, colors) if rule.dxf is not None else {}
        for cell, own in hits.items():
            if cell in stopped:
                continue
            target = out.setdefault(cell, {})
            for k, v in (own or style).items():
                target.setdefault(k, v)
            if rule.stopIfTrue:
                stopped.add(cell)
    return {k: v for k, v in out.items() if v}


def _dxf_style(dxf, colors: ThemeColors) -> dict:
    s = {}
    bg = colors.fill(dxf.fill, differential=True) if dxf.fill is not None else None
    if bg:
        s["bg"] = bg
    if dxf.font is not None:
        fg = colors.rgb(dxf.font.color)
        if fg:
            s["fg"] = fg
        if dxf.font.b:
            s["b"] = 1
    return s


def _rule_hits(rule, cells, origin, values: _Values, colors: ThemeColors) -> dict:
    """The cells the rule colours; a colour scale gives each its own colour."""
    kind = rule.type
    val = {cell: values.at(*cell) for cell in cells}
    if kind == "colorScale":
        cs = rule.colorScale
        numbers = [n for n in (_number(v) for v in val.values()) if n is not None]
        if not numbers:
            return {}
        points = [_cfvo_value(v, numbers) for v in cs.cfvo]
        scale = [colors.rgb(c) or "FFFFFF" for c in cs.color]
        return {cell: {"bg": _scale_color(scale, points, n)}
                for cell, n in ((cell, _number(v)) for cell, v in val.items()) if n is not None}
    hit = set()
    if kind == "cellIs":
        f = rule.formula or []
        for cell, v in val.items():
            if v in (None, ""):
                continue
            if rule.operator in ("between", "notBetween"):
                lo, hi = (values.operand(x, origin, cell) for x in f[:2])
                inside = _compare(v, ">=", lo) and _compare(v, "<=", hi)
                if inside == (rule.operator == "between"):
                    hit.add(cell)
            elif _compare(v, _CELL_IS[rule.operator], values.operand(f[0], origin, cell)):
                hit.add(cell)
    elif kind in ("containsText", "notContainsText", "beginsWith", "endsWith"):
        needle = (rule.text or "").lower()
        for cell, v in val.items():
            t = str("" if v is None else v).lower()
            ok = {"containsText": needle in t, "notContainsText": needle not in t,
                  "beginsWith": t.startswith(needle), "endsWith": t.endswith(needle)}[kind]
            if ok:
                hit.add(cell)
    elif kind in ("containsBlanks", "notContainsBlanks"):
        for cell, v in val.items():
            if (str("" if v is None else v).strip() == "") == (kind == "containsBlanks"):
                hit.add(cell)
    elif kind in ("duplicateValues", "uniqueValues"):
        keys = {cell: str(v).strip().lower() for cell, v in val.items() if v not in (None, "")}
        counts: dict[str, int] = {}
        for k in keys.values():
            counts[k] = counts.get(k, 0) + 1
        for cell, k in keys.items():
            if (counts[k] > 1) == (kind == "duplicateValues"):
                hit.add(cell)
    elif kind == "top10":
        numbers = sorted(((n, cell) for cell, n in ((c, _number(v)) for c, v in val.items()) if n is not None),
                         reverse=not rule.bottom)
        rank = int(rule.rank or 10)
        if rule.percent:
            rank = max(1, len(numbers) * rank // 100)
        if numbers:
            edge = numbers[min(rank, len(numbers)) - 1][0]
            hit = {cell for n, cell in numbers if (n <= edge if rule.bottom else n >= edge)}
    elif kind == "aboveAverage":
        nums = {cell: n for cell, n in ((c, _number(v)) for c, v in val.items()) if n is not None}
        mean = statistics.mean(nums.values())
        above = rule.aboveAverage is not False
        for cell, n in nums.items():
            if n == mean and rule.equalAverage:
                hit.add(cell)
            elif (n > mean) if above else (n < mean):
                hit.add(cell)
    elif kind == "expression":
        formula = (rule.formula or [""])[0]
        for cell in cells:
            if _expression(formula, values, origin, cell):
                hit.add(cell)
    else:
        return {}  # data bars, icon sets: not drawn
    return {cell: None for cell in hit}
