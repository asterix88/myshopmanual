import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

/// APL (Excel part lists for overhauls), drawn like the Excel file.
///
/// tools/apl_json.py turns each .xlsx into JSON: per sheet the column
/// widths and row heights in pixels at 100 %, cell styles, and the cells
/// with their text already formatted the way Excel shows it. For the first
/// trial the files ship inside the app (assets/apl/); later they come from
/// the server like the manuals.
class AplEntry {
  const AplEntry({required this.id, required this.code, required this.unit, required this.title, required this.parts});

  factory AplEntry.fromJson(Map<String, dynamic> j) => AplEntry(
        id: j['id'] as String,
        code: (j['code'] as String?) ?? '',
        unit: (j['unit'] as String?) ?? '',
        title: (j['title'] as String?) ?? '',
        parts: (j['parts'] as num?)?.toInt() ?? 0,
      );

  final String id;

  /// The unit's code number (E5138).
  final String code;

  /// The model (PC210-10M0).
  final String unit;
  final String title;

  /// How many part number cells the file has.
  final int parts;
}

class AplStyle {
  const AplStyle({this.align = TextAlign.left, this.bold = false, this.italic = false, this.fill, this.color});

  factory AplStyle.fromJson(Map<String, dynamic> j) => AplStyle(
        align: switch (j['al']) { 'c' => TextAlign.center, 'r' => TextAlign.right, _ => TextAlign.left },
        bold: j['b'] == 1,
        italic: j['i'] == 1,
        fill: _hex(j['bg']),
        color: _hex(j['fg']),
      );

  final TextAlign align;
  final bool bold;
  final bool italic;
  final Color? fill;
  final Color? color;

  static Color? _hex(Object? v) => v is String && v.length == 6 ? Color(0xFF000000 | int.parse(v, radix: 16)) : null;
}

class AplCell {
  const AplCell({
    required this.row,
    required this.col,
    required this.text,
    required this.style,
    this.colSpan = 1,
    this.rowSpan = 1,
    this.spill = 1,
    this.partNumber = false,
  });

  /// 1-based, like Excel.
  final int row;
  final int col;
  final String text;
  final AplStyle style;
  final int colSpan;
  final int rowSpan;

  /// Columns the text may run across (empty cells to its right).
  final int spill;

  /// A cell under the PART NUMBER header: it can be searched.
  final bool partNumber;

  /// A1-style name: B7.
  String get ref => '${columnName(col)}$row';
}

/// Excel's column letters: 1 A, 26 Z, 27 AA.
String columnName(int col) {
  var n = col;
  var s = '';
  while (n > 0) {
    final m = (n - 1) % 26;
    s = String.fromCharCode(65 + m) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

/// The least height a sheet row is drawn at, in pixels at 100 %.
const minRowHeight = 26.0;

class AplSheet {
  AplSheet({required this.name, required this.widths, required this.heights, required this.cells}) {
    var x = 0.0;
    for (final w in widths) {
      colLeft.add(x);
      x += w;
    }
    width = x;
    var y = 0.0;
    for (final h in heights) {
      rowTop.add(y);
      // Excel's 15 pt rows (20 px) are small for a finger: rows are drawn
      // at least [minRowHeight] tall. Hidden rows stay hidden.
      final drawn = h <= 0 ? 0.0 : math.max(h, minRowHeight);
      rowHeight.add(drawn);
      y += drawn;
    }
    height = y;
    for (final c in cells) {
      if (c.partNumber) {
        pnCol ??= c.col;
      }
    }
    final col = pnCol;
    if (col != null) {
      for (final c in cells) {
        if (c.col == col && _pnHeader.hasMatch(c.text)) {
          headerRow = c.row;
          break;
        }
      }
    }
  }

  static final _pnHeader = RegExp(r'^\s*(PART\s*(NUMBER|NO\.?|NUM)|P\s*/\s*N|PN)\s*$', caseSensitive: false);

  /// The PART NUMBER column, and the row of its header: these stay in
  /// view while the sheet is moved (like Excel's freeze panes).
  int? pnCol;
  int? headerRow;

  /// Cells whose text holds [query], top to bottom, left to right.
  List<AplCell> find(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final hits = [for (final c in cells) if (c.text.toLowerCase().contains(q)) c];
    hits.sort((a, b) => a.row != b.row ? a.row.compareTo(b.row) : a.col.compareTo(b.col));
    return hits;
  }

  factory AplSheet.fromJson(Map<String, dynamic> j) {
    final styles = [for (final s in j['styles'] as List) AplStyle.fromJson(s as Map<String, dynamic>)];
    return AplSheet(
      name: j['name'] as String,
      widths: [for (final w in j['widths'] as List) (w as num).toDouble()],
      heights: [for (final h in j['heights'] as List) (h as num).toDouble()],
      cells: [
        for (final c in (j['cells'] as List).cast<Map<String, dynamic>>())
          AplCell(
            row: c['r'] as int,
            col: c['c'] as int,
            text: c['t'] as String,
            style: styles[c['s'] as int],
            colSpan: (c['cs'] as int?) ?? 1,
            rowSpan: (c['rs'] as int?) ?? 1,
            spill: (c['sp'] as int?) ?? (c['cs'] as int?) ?? 1,
            partNumber: c['pn'] == 1,
          ),
      ],
    );
  }

  final String name;
  final List<double> widths;
  final List<double> heights;
  final List<AplCell> cells;
  final List<double> colLeft = [];
  final List<double> rowTop = [];
  final List<double> rowHeight = [];
  late final double width;
  late final double height;

  int get columns => widths.length;
  int get rows => heights.length;

  /// The cell's box (merged cells cover all their columns and rows).
  Rect rectOf(AplCell c) {
    final left = colLeft[c.col - 1];
    final top = rowTop[c.row - 1];
    final right = c.col - 1 + c.colSpan < columns ? colLeft[c.col - 1 + c.colSpan] : width;
    final bottom = c.row - 1 + c.rowSpan < rows ? rowTop[c.row - 1 + c.rowSpan] : height;
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// The cell under [p] (sheet pixels at 100 %), merged cells included.
  AplCell? cellAt(Offset p) {
    for (final c in cells) {
      if (rectOf(c).contains(p)) return c;
    }
    return null;
  }
}

class AplDoc {
  AplDoc({required this.entry, required this.sheets, required this.start});

  final AplEntry entry;
  final List<AplSheet> sheets;

  /// The sheet to open first: the one with part numbers.
  final int start;
}

const _dir = 'assets/apl';

Future<List<AplEntry>> loadAplIndex([AssetBundle? bundle]) async {
  final text = await (bundle ?? rootBundle).loadString('$_dir/index.json');
  return [for (final e in jsonDecode(text) as List) AplEntry.fromJson(e as Map<String, dynamic>)];
}

Future<AplDoc> loadApl(AplEntry entry, [AssetBundle? bundle]) async {
  final text = await (bundle ?? rootBundle).loadString('$_dir/${entry.id}.json');
  return parseApl(entry, jsonDecode(text) as Map<String, dynamic>);
}

AplDoc parseApl(AplEntry entry, Map<String, dynamic> j) {
  final sheets = [for (final s in j['sheets'] as List) AplSheet.fromJson(s as Map<String, dynamic>)];
  final start = (j['start'] as num?)?.toInt() ?? 0;
  return AplDoc(entry: entry, sheets: sheets, start: start.clamp(0, sheets.isEmpty ? 0 : sheets.length - 1));
}

final _cache = <String, Future<AplDoc>>{};

/// [loadApl], read once per file while the app runs (the list's previews
/// and the opened sheet share it).
Future<AplDoc> loadAplCached(AplEntry entry, [AssetBundle? bundle]) =>
    _cache.putIfAbsent('${identityHashCode(bundle)}/${entry.id}', () => loadApl(entry, bundle));
