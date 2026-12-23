import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../apl.dart';
import '../apl_widget.dart';
import '../cetok.dart' show unitModelCode;
import '../store.dart';
import '../theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import '../widgets/excavator_loader.dart';
import '../widgets/tool_icons.dart';
import 'desktop/apl_table.dart';
import 'desktop/layout.dart';
import 'desktop/top_bar.dart';
import 'desktop/web_address.dart';
import 'search_screen.dart';
import 'shell.dart' show StoreScope;

Future<void> openApl(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AplListScreen()));

/// The APL files of the phone's sections, grouped by unit model; they are
/// downloaded in the background after the catalog is refreshed.
class AplListScreen extends StatefulWidget {
  const AplListScreen({super.key, this.pickFor});

  /// The home-screen widget the user picks an APL for (none: the APL menu).
  final int? pickFor;

  @override
  State<AplListScreen> createState() => _AplListScreenState();
}

class _AplListScreenState extends State<AplListScreen> {
  bool _retrying = false;

  Future<void> _retry(AppStore store) async {
    setState(() => _retrying = true);
    await store.refresh();
    if (mounted) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final list = store.catalog.apl;
    final Widget body;
    if (list.isNotEmpty) {
      body = _list(list, store);
    } else if (_retrying) {
      body = const Center(child: ExcavatorLoader());
    } else if (store.catalog.generatedAt == null || store.online == false) {
      body = _AplEmpty(
        key: const Key('apl-offline'),
        cloud: true,
        title: 'APL belum diunduh',
        message: 'Perlu koneksi internet',
        onRetry: () => _retry(store),
      );
    } else {
      final sections = store.sections;
      body = _AplEmpty(
        key: const Key('apl-empty'),
        title: 'Belum ada APL',
        message: sections.length == 1 ? 'APL section ${sections.single} akan tampil di sini' : 'APL akan tampil di sini',
      );
    }
    return Scaffold(appBar: PageBar(title: widget.pickFor == null ? 'APL' : 'Pilih APL'), body: body);
  }

  Future<void> _pick(AppStore store, AplEntry e) async {
    final navigator = Navigator.of(context);
    try {
      await AplWidgets.bind(store, widget.pickFor!, e);
    } catch (err) {
      if (mounted) showError(context, err);
      return;
    }
    navigator.pop();
    await AplWidgets.toBack();
  }

  Widget _list(List<AplEntry> list, AppStore store) {
    final read = store.readApl;
    final groups = <String, List<AplEntry>>{};
    for (final e in list) {
      groups.putIfAbsent(e.group.isEmpty ? 'LAINNYA' : e.group, () => []).add(e);
    }
    if (isDesktop(context)) {
      return PageWidth(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            AplTable(groups: groups, read: read, onOpen: (e) => Navigator.of(context).push(aplDocRoute(e, store))),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        for (final MapEntry(key: group, value: files) in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
            child: Text(
              group,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.muted),
            ),
          ),
          for (final e in files)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                key: Key('apl-${e.id}'),
                padding: const EdgeInsets.all(14),
                onTap: widget.pickFor != null
                    ? () => _pick(store, e)
                    : () => Navigator.of(context).push(aplDocRoute(e, store)),
                child: Row(
                  children: [
                    AplPreview(entry: e, read: read),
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
  }
}

/// "OVH UC PART II PLAN JANUARI 2027" -> "OVH UC Part II Plan Januari 2027":
/// short capital words (OVH, UC, II) stay as they are.
String tidyAplTitle(String title) => title
    .split(RegExp(r'\s+'))
    .map((w) => w.length <= 3 || RegExp(r'\d').hasMatch(w) ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
    .join(' ');

/// The APL list with nothing to show: a sheet (or cloud) in a white tile,
/// a title and one muted line, as in mockup v5.
class _AplEmpty extends StatelessWidget {
  const _AplEmpty({super.key, required this.title, required this.message, this.cloud = false, this.onRetry});

  final String title;
  final String message;
  final bool cloud;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(40, 0, 40, 80),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Color(0x14101828), blurRadius: 4, offset: Offset(0, 1))],
              ),
              child: cloud
                  ? Icon(Icons.cloud_download_outlined, size: 30, color: AppColors.navy)
                  : SheetGlyph(color: AppColors.navy),
            ),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink)),
            const SizedBox(height: 4),
            Text(message, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted, height: 1.5)),
            if (onRetry != null) ...[
              const SizedBox(height: 8),
              TextButton(
                key: const Key('apl-retry'),
                onPressed: onRetry,
                child: const Text('Coba lagi', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Center(child: Text(text, style: TextStyle(fontSize: 13, color: AppColors.muted)));
}

/// An APL sheet as a page, at `/apl/<id>` on the web version.
Route<void> aplDocRoute(AplEntry entry, AppStore store) => MaterialPageRoute(
  settings: RouteSettings(name: webPath(['apl', entry.id])),
  builder: (_) => AplDocScreen(entry: entry, read: store.readApl),
);

/// One APL file, drawn like the Excel sheet: column letters, row numbers,
/// gridlines, the file's own fills and merged cells. Drag to move, pinch to
/// zoom. A tapped part number cell gets a search button beside it; the
/// magnifier in the app bar finds text in the sheet.
class AplDocScreen extends StatefulWidget {
  const AplDocScreen({
    super.key,
    required this.entry,
    required this.read,
    this.fromWidget = false,
    this.startFind = false,
    this.startCell,
  });

  final AplEntry entry;
  final AplReader read;

  /// Opened from the home-screen widget: back returns to the home screen.
  final bool fromWidget;

  /// Opens with Cari di sheet ready (the widget's search button).
  final bool startFind;

  /// Opens at this cell (A12), picked (a part number on the widget).
  final String? startCell;

  @override
  State<AplDocScreen> createState() => _AplDocScreenState();
}

class _AplDocScreenState extends State<AplDocScreen> {
  late final Future<AplDoc> _doc = loadAplCached(widget.entry, widget.read).then((d) {
    _sheet = d.start;
    final ref = widget.startCell;
    if (ref != null && d.sheets.isNotEmpty) {
      _selected = d.sheets[d.start].cells.where((c) => c.ref == ref).firstOrNull;
      if (_selected != null) _revealSoon(_selected!, 3);
    }
    return d;
  });
  int _sheet = 0;
  AplCell? _selected;

  // Finding text in the sheet.
  late bool _finding = widget.startFind;
  final _findText = TextEditingController();
  List<AplCell> _hits = const [];
  int _hit = 0;
  final _grid = GlobalKey<_AplGridState>();

  @override
  void dispose() {
    _findText.dispose();
    super.dispose();
  }

  /// Scrolls to [cell] once the grid is drawn.
  void _revealSoon(AplCell cell, int tries) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final grid = _grid.currentState;
      if (grid != null) {
        grid.reveal(cell);
      } else if (tries > 0 && mounted) {
        _revealSoon(cell, tries - 1);
      }
    });
  }

  Future<void> _addWidget() async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!await AplWidgets.supported()) {
      messenger.showSnackBar(const AppSnackBar(content: Text('Tambahkan widget MyManual dari daftar widget HP')));
      return;
    }
    try {
      await AplWidgets.pin(store, widget.entry);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _find(AplSheet sheet, String text) {
    final hits = sheet.find(text);
    setState(() {
      _hits = hits;
      _hit = 0;
      _selected = hits.isEmpty ? null : hits.first;
    });
    if (hits.isNotEmpty) _grid.currentState?.reveal(hits.first);
  }

  void _step(int by) {
    if (_hits.isEmpty) return;
    final i = (_hit + by) % _hits.length;
    setState(() {
      _hit = i;
      _selected = _hits[i];
    });
    _grid.currentState?.reveal(_hits[i]);
  }

  void _closeFind() => setState(() {
        _finding = false;
        _findText.clear();
        _hits = const [];
      });

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final page = Scaffold(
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
        actions: [
          IconButton(
            key: const Key('apl-widget'),
            tooltip: 'Tambah ke layar utama',
            onPressed: _addWidget,
            icon: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: AppColors.navySoft, shape: BoxShape.circle),
              child: Icon(Icons.add, size: 22, color: AppColors.navy),
            ),
          ),
          IconButton(
            key: const Key('apl-find'),
            tooltip: 'Cari di sheet',
            onPressed: () => _finding ? _closeFind() : setState(() => _finding = true),
            icon: _finding ? const Icon(Icons.close) : AppIcon(AppGlyph.search, size: 22, color: AppColors.ink),
          ),
        ],
      ),
      body: FutureBuilder<AplDoc>(
        future: _doc,
        builder: (context, snap) {
          if (snap.hasError) {
            return _Empty(widget.entry.json == null ? 'File APL tidak bisa dibuka' : 'APL belum diunduh. Perlu koneksi internet');
          }
          final doc = snap.data;
          if (doc == null) return const Center(child: ExcavatorLoader());
          if (doc.sheets.isEmpty) return const _Empty('File APL kosong');
          final sheet = doc.sheets[_sheet];
          return Column(
            children: [
              if (_finding)
                _FindBar(
                  controller: _findText,
                  count: _hits.length,
                  index: _hit,
                  onChanged: (t) => _find(sheet, t),
                  onStep: _step,
                )
              else
                _NameBar(cell: _selected),
              Expanded(
                child: AplGrid(
                  key: _grid,
                  sheet: sheet,
                  selected: _selected,
                  hits: _hits,
                  onSelect: (c) => setState(() => _selected = c),
                  onSearch: (c) => openPartSearch(context, c.text, model: aplModel(widget.entry)),
                ),
              ),
              if (doc.sheets.length > 1)
                _SheetTabs(
                  names: [for (final s in doc.sheets) s.name],
                  current: _sheet,
                  onPick: (i) {
                    _closeFind();
                    setState(() {
                      _sheet = i;
                      _selected = null;
                    });
                  },
                ),
              SizedBox(height: MediaQuery.paddingOf(context).bottom),
            ],
          );
        },
      ),
    );
    if (!widget.fromWidget) return page;
    // Opened from the widget: back goes to the home screen, as it came.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop();
        unawaited(AplWidgets.toBack());
      },
      child: page,
    );
  }
}

/// Cari, opened over the APL with the part number already searched; back
/// returns to the sheet.
Future<void> openPartSearch(BuildContext context, String partNumber, {String? model}) =>
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SearchScreen(initialQuery: partNumber.trim(), model: model)),
    );

/// The unit model an APL belongs to (PC210-10M0 -> PC210), which limits Cari
/// to that model's manuals; null when the APL names no unit.
String? aplModel(AplEntry entry) {
  if (entry.group.trim().isEmpty) return null;
  return unitModelCode(entry.group);
}

/// Excel's name box and formula bar: which cell is picked and its text.
class _NameBar extends StatelessWidget {
  const _NameBar({required this.cell});

  final AplCell? cell;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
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
              style: const TextStyle(fontSize: 13, color: Color(0xFF1F2328)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Find in the sheet: the box, "3/14", previous and next.
class _FindBar extends StatelessWidget {
  const _FindBar({required this.controller, required this.count, required this.index, required this.onChanged, required this.onStep});

  final TextEditingController controller;
  final int count;
  final int index;
  final ValueChanged<String> onChanged;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final typed = controller.text.trim().isNotEmpty;
    return Container(
      height: 52,
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: _gridLine), top: BorderSide(color: _gridLine)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('apl-find-field'),
              controller: controller,
              autofocus: true,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => onStep(1),
              style: const TextStyle(fontSize: 13, color: Color(0xFF1F2328)),
              decoration: const InputDecoration(
                isDense: true,
                filled: true,
                fillColor: Color(0xFFF1F2F4),
                hintText: 'Part number atau nama part',
                hintStyle: TextStyle(fontSize: 13, color: Color(0xFF9AA0A6)),
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 44,
            child: Text(
              !typed ? '' : (count == 0 ? '0' : '${index + 1}/$count'),
              key: const Key('apl-find-count'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Color(0xFF6B7178)),
            ),
          ),
          IconButton(
            tooltip: 'Sebelumnya',
            onPressed: count == 0 ? null : () => onStep(-1),
            icon: const Icon(Icons.keyboard_arrow_up),
          ),
          IconButton(
            key: const Key('apl-find-next'),
            tooltip: 'Berikutnya',
            onPressed: count == 0 ? null : () => onStep(1),
            icon: const Icon(Icons.keyboard_arrow_down),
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
const _hitFill = Color(0xFFFFE066);
const _headerSel = Color(0xFFDDE3EC);
const _cellFont = 'Roboto';
const _cellSize = 13.0;

/// The sheet with frozen column letters and row numbers.
class AplGrid extends StatefulWidget {
  const AplGrid({
    super.key,
    required this.sheet,
    required this.selected,
    required this.onSelect,
    required this.onSearch,
    this.hits = const [],
  });

  final AplSheet sheet;
  final AplCell? selected;
  final List<AplCell> hits;
  final ValueChanged<AplCell?> onSelect;
  final ValueChanged<AplCell> onSearch;

  @override
  State<AplGrid> createState() => _AplGridState();
}

class _AplGridState extends State<AplGrid> {
  static const _head = 24.0;
  static const _gutter = 36.0;
  static const _lens = 36.0;

  final _view = TransformationController();
  late _SheetLayout _layout = _SheetLayout(widget.sheet);
  Size _viewport = Size.zero;

  @override
  void didUpdateWidget(AplGrid old) {
    super.didUpdateWidget(old);
    if (old.sheet != widget.sheet) {
      _layout = _SheetLayout(widget.sheet);
      _view.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  double get _scale => _view.value.getMaxScaleOnAxis();
  Offset get _shift {
    final t = _view.value.getTranslation();
    return Offset(t.x, t.y);
  }

  /// Where a cell is on screen (inside the sheet area).
  Rect _onScreen(AplCell c) {
    final r = _layout.sheet.rectOf(c);
    final s = _scale;
    return Rect.fromLTWH(r.left * s + _shift.dx, r.top * s + _shift.dy, r.width * s, r.height * s);
  }

  /// Moves the sheet so [c] is in view.
  void reveal(AplCell c) {
    final s = _scale;
    final r = _layout.sheet.rectOf(c);
    final shift = _shift;
    var tx = shift.dx;
    var ty = shift.dy;
    final view = _viewport;
    // Right edge in view (room for the search button), but the start of
    // the text wins when the cell is wider than the screen.
    if (r.right * s + tx > view.width - _lens - 8) tx = view.width - _lens - 8 - r.right * s;
    if (r.left * s + tx < 0) tx = 8 - r.left * s;
    if (r.top * s + ty < 0 || r.bottom * s + ty > view.height) ty = view.height / 3 - r.top * s;
    final maxX = 0.0;
    final minX = math.min(0.0, view.width - _layout.sheet.width * s - 60);
    final minY = math.min(0.0, view.height - _layout.sheet.height * s - 80);
    _view.value = Matrix4.identity()
      ..translateByDouble(tx.clamp(minX, maxX), ty.clamp(minY, 0.0), 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  void _tap(Offset p) {
    final sheetPos = (p - _shift) / _scale;
    final cell = _layout.sheet.cellAt(sheetPos);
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
            child: LayoutBuilder(
              builder: (context, box) {
                _viewport = box.biggest;
                return GestureDetector(
                  key: const Key('apl-grid'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _tap(d.localPosition),
                  child: ClipRect(
                    child: Stack(
                      children: [
                        InteractiveViewer(
                          transformationController: _view,
                          constrained: false,
                          minScale: 0.3,
                          maxScale: 4,
                          // A drag moves along one axis only, like scrolling a table.
                          panAxis: PanAxis.aligned,
                          boundaryMargin: const EdgeInsets.only(right: 60, bottom: 80),
                          child: CustomPaint(
                            size: Size(sheet.width, _layout.height),
                            painter: _SheetPainter(_layout, sel, widget.hits),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Positioned(
            left: _gutter,
            top: 0,
            right: 0,
            height: _head,
            child: ClipRect(child: CustomPaint(painter: _ColumnsPainter(_layout, _view, sel))),
          ),
          Positioned(
            left: 0,
            top: _head,
            width: _gutter,
            bottom: 0,
            child: ClipRect(child: CustomPaint(painter: _RowsPainter(_layout, _view, sel))),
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
                final r = _onScreen(sel);
                return Positioned(
                  left: _gutter + r.right + 4,
                  top: _head + r.center.dy - _lens / 2,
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

/// The sheet as drawn: rows at least [minRowHeight] tall, the cells' text
/// laid out once.
class _SheetLayout {
  _SheetLayout(this.sheet) {
    for (final c in sheet.cells) {
      final r = rectOf(c);
      if (c.text.isEmpty) continue;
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
      )..layout(maxWidth: math.max(0, width - 8));
      texts[c] = (tp, Rect.fromLTWH(r.left, r.top, width, r.height));
    }
  }

  final AplSheet sheet;
  List<double> get rowTop => sheet.rowTop;
  List<double> get rowHeight => sheet.rowHeight;
  double get height => sheet.height;
  final texts = <AplCell, (TextPainter, Rect)>{};

  Rect rectOf(AplCell c) => sheet.rectOf(c);

  /// Draws the cells that [only] lets through (all when null).
  void paint(Canvas canvas, Size size, AplCell? selected, List<AplCell> hits, {bool Function(AplCell)? only, Rect? area}) {
    final box = area ?? Offset.zero & size;
    canvas.drawRect(box, Paint()..color = Colors.white);
    final line = Paint()
      ..color = _gridLine
      ..strokeWidth = 1;
    for (final x in [...sheet.colLeft.skip(1), sheet.width]) {
      if (x < box.left || x > box.right + 1) continue;
      canvas.drawLine(Offset(x - 0.5, box.top), Offset(x - 0.5, box.bottom), line);
    }
    for (final y in [...rowTop.skip(1), height]) {
      if (y < box.top || y > box.bottom + 1) continue;
      canvas.drawLine(Offset(box.left, y - 0.5), Offset(box.right, y - 0.5), line);
    }
    final hitSet = hits.toSet();
    for (final c in sheet.cells) {
      if (only != null && !only(c)) continue;
      final fill = hitSet.contains(c) ? _hitFill : (c == selected ? _selFill : c.style.fill);
      if (fill == null && c.colSpan == 1 && c.rowSpan == 1) continue;
      final r = rectOf(c);
      // A filled cell covers its gridlines; a plain merged cell keeps its
      // outer edge.
      final cover = c.style.fill != null ? r : Rect.fromLTRB(r.left, r.top, r.right - 1, r.bottom - 1);
      canvas.drawRect(cover, Paint()..color = fill ?? Colors.white);
    }
    for (final MapEntry(key: c, value: (tp, b)) in texts.entries) {
      if (only != null && !only(c)) continue;
      final dy = b.top + (b.height - tp.height) / 2;
      final double dx;
      switch (c.style.align) {
        case TextAlign.center:
          dx = b.left + (b.width - tp.width) / 2;
        case TextAlign.right:
          dx = b.right - 4 - tp.width;
        default:
          dx = b.left + 4;
      }
      canvas.save();
      canvas.clipRect(b);
      tp.paint(canvas, Offset(dx, dy));
      canvas.restore();
    }
    if (selected != null && (only == null || only(selected))) {
      canvas.drawRect(
        rectOf(selected).deflate(1),
        Paint()
          ..color = _selLine
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }
}

class _SheetPainter extends CustomPainter {
  _SheetPainter(this.layout, this.selected, this.hits);

  final _SheetLayout layout;
  final AplCell? selected;
  final List<AplCell> hits;

  @override
  void paint(Canvas canvas, Size size) => layout.paint(canvas, size, selected, hits);

  @override
  bool shouldRepaint(_SheetPainter old) => old.layout != layout || old.selected != selected || old.hits != hits;
}

/// A column letter or row number; zoomed out, it shrinks with the sheet
/// (as in Excel) so it stays within its row.
TextPainter _headerLabel(String text, bool selected, double scale) => TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: _cellFont,
          fontSize: (11 * scale).clamp(5.0, 11.0),
          color: selected ? const Color(0xFF1E3A64) : _headerText,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

/// Column letters, moving and zooming with the sheet.
class _ColumnsPainter extends CustomPainter {
  _ColumnsPainter(this.layout, this.view, this.selected) : super(repaint: view);

  final _SheetLayout layout;
  final TransformationController view;
  final AplCell? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final sheet = layout.sheet;
    final s = view.value.getMaxScaleOnAxis();
    final tx = view.value.getTranslation().x;
    canvas.drawRect(Offset.zero & size, Paint()..color = _headerFill);
    final line = Paint()..color = _gridLine;
    canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), line);
    final sel = selected;
    void column(int i, double left) {
      final w = sheet.widths[i] * s;
      if (left > size.width || left + w < 0 || w <= 0) return;
      final on = sel != null && i + 1 >= sel.col && i + 1 < sel.col + sel.colSpan;
      canvas.drawRect(Rect.fromLTWH(left, 0, w, size.height - 1), Paint()..color = on ? _headerSel : _headerFill);
      canvas.drawLine(Offset(left + w - 0.5, 0), Offset(left + w - 0.5, size.height), line);
      final tp = _headerLabel(columnName(i + 1), on, s);
      tp.paint(canvas, Offset(left + (w - tp.width) / 2, (size.height - tp.height) / 2));
    }

    for (var i = 0; i < sheet.columns; i++) {
      column(i, sheet.colLeft[i] * s + tx);
    }
  }

  @override
  bool shouldRepaint(_ColumnsPainter old) => old.layout != layout || old.selected != selected;
}

/// Row numbers, moving and zooming with the sheet.
class _RowsPainter extends CustomPainter {
  _RowsPainter(this.layout, this.view, this.selected) : super(repaint: view);

  final _SheetLayout layout;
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
    void row(int i, double top) {
      final h = layout.rowHeight[i] * s;
      if (top > size.height || top + h < 0 || h <= 0) return;
      final on = sel != null && i + 1 >= sel.row && i + 1 < sel.row + sel.rowSpan;
      canvas.drawRect(Rect.fromLTWH(0, top, size.width - 1, h), Paint()..color = on ? _headerSel : _headerFill);
      canvas.drawLine(Offset(0, top + h - 0.5), Offset(size.width, top + h - 0.5), line);
      if (h < 6) return;
      final tp = _headerLabel('${i + 1}', on, s);
      tp.paint(canvas, Offset((size.width - tp.width) / 2, top + (h - tp.height) / 2));
    }

    for (var i = 0; i < layout.sheet.rows; i++) {
      row(i, layout.rowTop[i] * s + ty);
    }
  }

  @override
  bool shouldRepaint(_RowsPainter old) => old.layout != layout || old.selected != selected;
}

/// A small picture of the sheet for the APL list, like the first-page
/// previews of the manuals: the table from its header row, top left.
class AplPreview extends StatefulWidget {
  const AplPreview({super.key, required this.entry, required this.read});

  final AplEntry entry;
  final AplReader read;

  static const double size = 56;

  @override
  State<AplPreview> createState() => _AplPreviewState();
}

class _AplPreviewState extends State<AplPreview> {
  late final Future<AplDoc> _doc = loadAplCached(widget.entry, widget.read);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AplPreview.size,
      height: AplPreview.size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: FutureBuilder<AplDoc>(
        future: _doc,
        builder: (context, snap) {
          final doc = snap.data;
          if (doc == null || doc.sheets.isEmpty) return const ToolIcon.sheet(size: AplPreview.size);
          return CustomPaint(painter: _PreviewPainter(_SheetLayout(doc.sheets[doc.start])));
        },
      ),
    );
  }
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.layout);

  final _SheetLayout layout;

  @override
  void paint(Canvas canvas, Size size) {
    // About 360 sheet pixels square: the first columns and a dozen rows.
    final header = layout.sheet.headerRow;
    final top = header == null ? 0.0 : layout.rowTop[header - 1];
    final side = math.min(360.0, layout.sheet.width);
    final s = size.width / side;
    canvas.scale(s);
    canvas.translate(0, -top);
    layout.paint(canvas, size, null, const [], area: Rect.fromLTWH(0, top, side, side));
  }

  @override
  bool shouldRepaint(_PreviewPainter old) => old.layout != layout;
}

/// The widget's preview of [doc]: the list preview drawn to a PNG, 168 px.
Future<Uint8List?> aplThumbPng(AplDoc doc) async {
  if (doc.sheets.isEmpty) return null;
  const side = 168.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final box = RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, side, side), const Radius.circular(36));
  canvas.clipRRect(box);
  canvas.drawRect(const Rect.fromLTWH(0, 0, side, side), Paint()..color = Colors.white);
  _PreviewPainter(_SheetLayout(doc.sheets[doc.start])).paint(canvas, const Size.square(side));
  final image = await recorder.endRecording().toImage(side.toInt(), side.toInt());
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes?.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
