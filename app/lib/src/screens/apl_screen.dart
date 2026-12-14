import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../apl.dart';
import '../theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import '../widgets/excavator_loader.dart';
import '../widgets/tool_icons.dart';
import 'search_screen.dart';

Future<void> openApl(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AplListScreen()));

/// The APL files, grouped by unit model.
class AplListScreen extends StatefulWidget {
  const AplListScreen({super.key, this.bundle});

  /// Tests pass their own files.
  final AssetBundle? bundle;

  @override
  State<AplListScreen> createState() => _AplListScreenState();
}

class _AplListScreenState extends State<AplListScreen> {
  late final Future<List<AplEntry>> _index = loadAplIndex(widget.bundle);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('APL')),
      body: FutureBuilder<List<AplEntry>>(
        future: _index,
        builder: (context, snap) {
          if (snap.hasError) return const _Empty('APL belum tersedia');
          final list = snap.data;
          if (list == null) return const Center(child: ExcavatorLoader());
          if (list.isEmpty) return const _Empty('APL belum tersedia');
          final units = <String, List<AplEntry>>{};
          for (final e in list) {
            units.putIfAbsent(e.unit.isEmpty ? 'LAINNYA' : e.unit, () => []).add(e);
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              for (final MapEntry(key: unit, value: files) in units.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                  child: Text(
                    unit,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.muted),
                  ),
                ),
                for (final e in files)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppCard(
                      key: Key('apl-${e.id}'),
                      padding: const EdgeInsets.all(14),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => AplDocScreen(entry: e, bundle: widget.bundle)),
                      ),
                      child: Row(
                        children: [
                          const ToolIcon.sheet(size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tidyAplTitle(e.title),
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink, height: 1.35),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [if (e.code.isNotEmpty) e.code, '${e.parts} part number'].join(' · '),
                                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right, color: AppColors.muted),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// "OVH UC PART II PLAN JANUARI 2027" -> "OVH UC Part II Plan Januari 2027":
/// short capital words (OVH, UC, II) stay as they are.
String tidyAplTitle(String title) => title
    .split(RegExp(r'\s+'))
    .map((w) => w.length <= 3 || RegExp(r'\d').hasMatch(w) ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
    .join(' ');

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Center(child: Text(text, style: TextStyle(fontSize: 13, color: AppColors.muted)));
}

/// One APL file, drawn like the Excel sheet: column letters, row numbers,
/// gridlines, the file's own fills and merged cells. Drag to move, pinch to
/// zoom. A tapped part number cell gets a search button beside it.
class AplDocScreen extends StatefulWidget {
  const AplDocScreen({super.key, required this.entry, this.bundle});

  final AplEntry entry;
  final AssetBundle? bundle;

  @override
  State<AplDocScreen> createState() => _AplDocScreenState();
}

class _AplDocScreenState extends State<AplDocScreen> {
  late final Future<AplDoc> _doc = loadApl(widget.entry, widget.bundle).then((d) {
    _sheet = d.start;
    return d;
  });
  int _sheet = 0;
  AplCell? _selected;

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tidyAplTitle(e.title), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              [if (e.code.isNotEmpty) e.code, if (e.unit.isNotEmpty) e.unit].join(' · '),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: AppColors.muted),
            ),
          ],
        ),
      ),
      body: FutureBuilder<AplDoc>(
        future: _doc,
        builder: (context, snap) {
          if (snap.hasError) return const _Empty('File APL tidak bisa dibuka');
          final doc = snap.data;
          if (doc == null) return const Center(child: ExcavatorLoader());
          if (doc.sheets.isEmpty) return const _Empty('File APL kosong');
          final sheet = doc.sheets[_sheet];
          return Column(
            children: [
              _NameBar(cell: _selected),
              Expanded(
                child: AplGrid(
                  key: ValueKey('apl-sheet-$_sheet'),
                  sheet: sheet,
                  selected: _selected,
                  onSelect: (c) => setState(() => _selected = c),
                  onSearch: (c) => openPartSearch(context, c.text),
                ),
              ),
              if (doc.sheets.length > 1)
                _SheetTabs(
                  names: [for (final s in doc.sheets) s.name],
                  current: _sheet,
                  onPick: (i) => setState(() {
                    _sheet = i;
                    _selected = null;
                  }),
                ),
              SizedBox(height: MediaQuery.paddingOf(context).bottom),
            ],
          );
        },
      ),
    );
  }
}

/// Cari, opened over the APL with the part number already searched; back
/// returns to the sheet.
Future<void> openPartSearch(BuildContext context, String partNumber) => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SearchScreen(initialQuery: partNumber.trim())),
    );

/// Excel's name box and formula bar: which cell is picked and its text.
class _NameBar extends StatelessWidget {
  const _NameBar({required this.cell});

  final AplCell? cell;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 34,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: _gridLine), top: BorderSide(color: _gridLine)),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            alignment: Alignment.center,
            decoration: const BoxDecoration(border: Border(right: BorderSide(color: _gridLine))),
            child: Text(cell?.ref ?? '', style: const TextStyle(fontSize: 12, color: Color(0xFF444444))),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Text('fx', style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Color(0xFF6B7178))),
          ),
          Expanded(
            child: Text(
              cell?.text ?? '',
              key: const Key('apl-formula'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Color(0xFF1F2328)),
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetTabs extends StatelessWidget {
  const _SheetTabs({required this.names, required this.current, required this.onPick});

  final List<String> names;
  final int current;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      decoration: const BoxDecoration(color: _headerFill, border: Border(top: BorderSide(color: _gridLine))),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final (i, name) in names.indexed)
            InkWell(
              onTap: () => onPick(i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: i == current
                    ? const BoxDecoration(
                        color: Colors.white,
                        border: Border(bottom: BorderSide(color: Color(0xFFF08A1C), width: 3)),
                      )
                    : null,
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: i == current ? FontWeight.w600 : FontWeight.w400,
                    color: i == current ? const Color(0xFF1E3A64) : const Color(0xFF6B7178),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// The sheet keeps Excel's own look (white paper, grey headers) in dark mode
// too, like a document page.
const _gridLine = Color(0xFFD9D9D9);
const _headerFill = Color(0xFFF3F3F3);
const _headerText = Color(0xFF555555);
const _selFill = Color(0xFFFFF4E8);
const _selLine = Color(0xFFF08A1C);
const _headerSel = Color(0xFFDDE3EC);
const _cellFont = 'Roboto';
const _cellSize = 12.5;

/// The sheet with frozen column letters and row numbers.
class AplGrid extends StatefulWidget {
  const AplGrid({super.key, required this.sheet, required this.selected, required this.onSelect, required this.onSearch});

  final AplSheet sheet;
  final AplCell? selected;
  final ValueChanged<AplCell?> onSelect;
  final ValueChanged<AplCell> onSearch;

  @override
  State<AplGrid> createState() => _AplGridState();
}

class _AplGridState extends State<AplGrid> {
  static const _head = 22.0;
  static const _gutter = 34.0;
  static const _lens = 36.0;

  final _view = TransformationController();
  late _SheetLayout _layout = _SheetLayout(widget.sheet);

  @override
  void didUpdateWidget(AplGrid old) {
    super.didUpdateWidget(old);
    if (old.sheet != widget.sheet) _layout = _SheetLayout(widget.sheet);
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  void _tap(TapUpDetails d) {
    final cell = widget.sheet.cellAt(d.localPosition);
    widget.onSelect(cell == null || cell.text.isEmpty ? null : cell);
  }

  @override
  Widget build(BuildContext context) {
    final sheet = widget.sheet;
    final sel = widget.selected;
    return ColoredBox(
      color: Colors.white,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            left: _gutter,
            top: _head,
            right: 0,
            bottom: 0,
            child: ClipRect(
              child: InteractiveViewer(
                transformationController: _view,
                constrained: false,
                minScale: 0.3,
                maxScale: 4,
                boundaryMargin: const EdgeInsets.only(right: 60, bottom: 80),
                child: GestureDetector(
                  key: const Key('apl-grid'),
                  onTapUp: _tap,
                  child: CustomPaint(
                    size: Size(sheet.width, sheet.height),
                    painter: _SheetPainter(_layout, sel),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: _gutter,
            top: 0,
            right: 0,
            height: _head,
            child: ClipRect(
              child: CustomPaint(painter: _ColumnsPainter(sheet, _view, sel)),
            ),
          ),
          Positioned(
            left: 0,
            top: _head,
            width: _gutter,
            bottom: 0,
            child: ClipRect(
              child: CustomPaint(painter: _RowsPainter(sheet, _view, sel)),
            ),
          ),
          const Positioned(
            left: 0,
            top: 0,
            width: _gutter,
            height: _head,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: _headerFill,
                border: Border(right: BorderSide(color: _gridLine), bottom: BorderSide(color: _gridLine)),
              ),
            ),
          ),
          if (sel != null && sel.partNumber)
            AnimatedBuilder(
              animation: _view,
              builder: (context, _) {
                final m = _view.value;
                final s = m.getMaxScaleOnAxis();
                final t = m.getTranslation();
                final r = sheet.rectOf(sel);
                final left = _gutter + r.right * s + t.x + 4;
                final top = _head + r.center.dy * s + t.y - _lens / 2;
                return Positioned(
                  left: left,
                  top: top,
                  child: _SearchLens(onTap: () => widget.onSearch(sel)),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// The search button beside a picked part number: a magnifier on orange.
class _SearchLens extends StatelessWidget {
  const _SearchLens({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Cari part number',
      child: Material(
        key: const Key('apl-search'),
        color: const Color(0xFFF08A1C),
        shape: const CircleBorder(),
        elevation: 2,
        shadowColor: const Color(0x55101828),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: const SizedBox.square(
            dimension: _AplGridState._lens,
            child: Center(child: AppIcon(AppGlyph.search, size: 20, color: Colors.white)),
          ),
        ),
      ),
    );
  }
}

/// The cells' text laid out once per sheet.
class _SheetLayout {
  _SheetLayout(this.sheet) {
    for (final c in sheet.cells) {
      if (c.text.isEmpty) continue;
      final r = sheet.rectOf(c);
      var width = r.width;
      for (var k = c.col - 1 + c.colSpan; k < c.col - 1 + c.spill && k < sheet.columns; k++) {
        width += sheet.widths[k];
      }
      final tp = TextPainter(
        text: TextSpan(
          text: c.text,
          style: TextStyle(
            fontFamily: _cellFont,
            fontSize: _cellSize,
            height: 1.2,
            color: c.style.color ?? const Color(0xFF1F2328),
            fontWeight: c.style.bold ? FontWeight.w700 : FontWeight.w400,
            fontStyle: c.style.italic ? FontStyle.italic : FontStyle.normal,
          ),
        ),
        textAlign: c.style.align,
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: null,
      )..layout(maxWidth: math.max(0, width - 6));
      texts[c] = (tp, Rect.fromLTWH(r.left, r.top, width, r.height));
    }
  }

  final AplSheet sheet;
  final texts = <AplCell, (TextPainter, Rect)>{};
}

class _SheetPainter extends CustomPainter {
  _SheetPainter(this.layout, this.selected);

  final _SheetLayout layout;
  final AplCell? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final sheet = layout.sheet;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final line = Paint()
      ..color = _gridLine
      ..strokeWidth = 1;
    for (final x in [...sheet.colLeft.skip(1), sheet.width]) {
      canvas.drawLine(Offset(x - 0.5, 0), Offset(x - 0.5, sheet.height), line);
    }
    for (final y in [...sheet.rowTop.skip(1), sheet.height]) {
      canvas.drawLine(Offset(0, y - 0.5), Offset(sheet.width, y - 0.5), line);
    }
    // Fills and merged cells hide the gridlines under them, as in Excel.
    for (final c in sheet.cells) {
      final fill = c.style.fill;
      if (fill == null && c.colSpan == 1 && c.rowSpan == 1) continue;
      final r = sheet.rectOf(c);
      // A filled cell covers its gridlines; a plain merged cell keeps its
      // outer edge.
      final box = fill != null ? r : Rect.fromLTRB(r.left, r.top, r.right - 1, r.bottom - 1);
      canvas.drawRect(box, Paint()..color = fill ?? Colors.white);
    }
    final sel = selected;
    if (sel != null) {
      final r = sheet.rectOf(sel);
      canvas.drawRect(r, Paint()..color = _selFill);
    }
    for (final MapEntry(key: c, value: (tp, box)) in layout.texts.entries) {
      final dy = box.top + (box.height - tp.height) / 2;
      final double dx;
      switch (c.style.align) {
        case TextAlign.center:
          dx = box.left + (box.width - tp.width) / 2;
        case TextAlign.right:
          dx = box.right - 3 - tp.width;
        default:
          dx = box.left + 3;
      }
      canvas.save();
      canvas.clipRect(box);
      tp.paint(canvas, Offset(dx, dy));
      canvas.restore();
    }
    if (sel != null) {
      canvas.drawRect(
        sheet.rectOf(sel).deflate(1),
        Paint()
          ..color = _selLine
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_SheetPainter old) => old.layout != layout || old.selected != selected;
}

TextPainter _headerLabel(String text, bool selected) => TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: _cellFont,
          fontSize: 11,
          color: selected ? const Color(0xFF1E3A64) : _headerText,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

/// Column letters, moving and zooming with the sheet.
class _ColumnsPainter extends CustomPainter {
  _ColumnsPainter(this.sheet, this.view, this.selected) : super(repaint: view);

  final AplSheet sheet;
  final TransformationController view;
  final AplCell? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final s = view.value.getMaxScaleOnAxis();
    final tx = view.value.getTranslation().x;
    canvas.drawRect(Offset.zero & size, Paint()..color = _headerFill);
    final line = Paint()..color = _gridLine;
    canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), line);
    final sel = selected;
    for (var i = 0; i < sheet.columns; i++) {
      final left = sheet.colLeft[i] * s + tx;
      final w = sheet.widths[i] * s;
      if (left > size.width || left + w < 0 || w <= 0) continue;
      final on = sel != null && i + 1 >= sel.col && i + 1 < sel.col + sel.colSpan;
      if (on) canvas.drawRect(Rect.fromLTWH(left, 0, w, size.height - 1), Paint()..color = _headerSel);
      canvas.drawLine(Offset(left + w - 0.5, 0), Offset(left + w - 0.5, size.height), line);
      final tp = _headerLabel(columnName(i + 1), on);
      tp.paint(canvas, Offset(left + (w - tp.width) / 2, (size.height - tp.height) / 2));
    }
  }

  @override
  bool shouldRepaint(_ColumnsPainter old) => old.sheet != sheet || old.selected != selected;
}

/// Row numbers, moving and zooming with the sheet.
class _RowsPainter extends CustomPainter {
  _RowsPainter(this.sheet, this.view, this.selected) : super(repaint: view);

  final AplSheet sheet;
  final TransformationController view;
  final AplCell? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final s = view.value.getMaxScaleOnAxis();
    final ty = view.value.getTranslation().y;
    canvas.drawRect(Offset.zero & size, Paint()..color = _headerFill);
    final line = Paint()..color = _gridLine;
    canvas.drawLine(Offset(size.width - 0.5, 0), Offset(size.width - 0.5, size.height), line);
    final sel = selected;
    for (var i = 0; i < sheet.rows; i++) {
      final top = sheet.rowTop[i] * s + ty;
      final h = sheet.heights[i] * s;
      if (top > size.height || top + h < 0 || h <= 0) continue;
      final on = sel != null && i + 1 >= sel.row && i + 1 < sel.row + sel.rowSpan;
      if (on) canvas.drawRect(Rect.fromLTWH(0, top, size.width - 1, h), Paint()..color = _headerSel);
      canvas.drawLine(Offset(0, top + h - 0.5), Offset(size.width, top + h - 0.5), line);
      if (h < 9) continue;
      final tp = _headerLabel('${i + 1}', on);
      tp.paint(canvas, Offset((size.width - tp.width) / 2, top + (h - tp.height) / 2));
    }
  }

  @override
  bool shouldRepaint(_RowsPainter old) => old.sheet != sheet || old.selected != selected;
}
