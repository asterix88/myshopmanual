import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../simplex.dart';
import '../theme.dart';
import '../units.dart';
import '../widgets/common.dart' show cardShadow;
import 'desktop/layout.dart';
import 'desktop/top_bar.dart';
import 'shell.dart';

Future<void> openConvert(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConvertScreen()));

/// Konversi Satuan: pressure and torque, worked out on the phone as the
/// number is typed, and SimpleX: the pump pressure of a hydraulic torque
/// wrench for a wanted torque.
///
/// The keyboard opens only when the number box is tapped: no autofocus, and
/// every other control drops the focus before it acts, so closing a menu
/// cannot hand the focus back to the box.
class ConvertScreen extends StatefulWidget {
  const ConvertScreen({super.key});

  @override
  State<ConvertScreen> createState() => _ConvertScreenState();
}

const _simplexId = 'simplex';

class _ConvertScreenState extends State<ConvertScreen> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  /// 0 Tekanan, 1 Torsi, 2 SimpleX.
  int _tab = 0;

  UnitKind _kind = pressure;
  late UnitDef _from;
  late UnitDef _to;

  WrenchBrand _brand = enerpac;
  late WrenchSeries _series;
  TorqueSystem _system = TorqueSystem.metric;

  /// SimpleX: true when the torque is typed and the pressure worked out.
  bool _fromTorque = true;
  bool _tableOpen = false;

  @override
  void initState() {
    super.initState();
    final last = StoreScope.read(context).lastConvert;
    _series = _brand.series[1];
    if (last != null && last.kind == _simplexId) {
      _tab = 2;
      final parts = last.from.split('/');
      _brand = wrenchBrand(parts.first);
      _series = _brand.named(parts.length > 1 ? parts[1] : '');
      _system = last.to == 'imperial' ? TorqueSystem.imperial : TorqueSystem.metric;
    } else if (last != null) {
      _kind = unitKind(last.kind);
      _tab = unitKinds.indexOf(_kind);
    }
    _from = _kind.unit(last?.kind == _kind.id ? last!.from : _kind.from);
    _to = _kind.unit(last?.kind == _kind.id ? last!.to : _kind.to);
    if (_from == _to) _to = _kind.unit(_kind.to == _from.symbol ? _kind.from : _kind.to);
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _unfocus() => FocusManager.instance.primaryFocus?.unfocus();

  void _remember() {
    final store = StoreScope.read(context);
    if (_tab == 2) {
      store.setLastConvert(_simplexId, '${_brand.name}/${_series.name}', _system.name);
    } else {
      store.setLastConvert(_kind.id, _from.symbol, _to.symbol);
    }
  }

  void _setTab(int tab) {
    _unfocus();
    setState(() {
      _tab = tab;
      if (tab < 2 && unitKinds[tab] != _kind) {
        _kind = unitKinds[tab];
        _from = _kind.unit(_kind.from);
        _to = _kind.unit(_kind.to);
      }
    });
    _remember();
  }

  void _setUnits({UnitDef? from, UnitDef? to}) {
    setState(() {
      // Picking the unit on the other side swaps the two.
      if (from != null) {
        if (from == _to) _to = _from;
        _from = from;
      }
      if (to != null) {
        if (to == _from) _from = _to;
        _to = to;
      }
    });
    _remember();
  }

  void _setSimplex({WrenchBrand? brand, WrenchSeries? series, TorqueSystem? system}) {
    setState(() {
      if (brand != null && brand != _brand) {
        _brand = brand;
        _series = brand.series[brand == enerpac ? 1 : 0];
      }
      if (series != null) _series = series;
      if (system != null) _system = system;
    });
    _remember();
  }

  /// A small menu under [anchor]; the focus is dropped first so the
  /// keyboard does not come back when the menu closes.
  Future<void> _pick<T>(BuildContext anchor, List<(T, String)> items, T current, ValueChanged<T> onPick) async {
    _unfocus();
    final box = anchor.findRenderObject()! as RenderBox;
    final overlay = Navigator.of(anchor).overlay!.context.findRenderObject()! as RenderBox;
    final topLeft = box.localToGlobal(Offset(0, box.size.height + 4), ancestor: overlay);
    final topRight = box.localToGlobal(Offset(box.size.width, box.size.height + 4), ancestor: overlay);
    final picked = await showMenu<T>(
      context: anchor,
      position: RelativeRect.fromRect(Rect.fromPoints(topLeft, topRight), Offset.zero & overlay.size),
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      shadowColor: const Color(0x33101828),
      constraints: const BoxConstraints(minWidth: 144),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: AppColors.border)),
      items: [
        for (final (value, label) in items)
          PopupMenuItem<T>(
            value: value,
            height: 44,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: value == current ? FontWeight.w600 : FontWeight.w400,
                      color: value == current ? AppColors.navy : AppColors.ink,
                    ),
                  ),
                ),
                if (value == current) Icon(Icons.check, size: 18, color: AppColors.navy),
              ],
            ),
          ),
      ],
    );
    if (picked != null && mounted) onPick(picked);
  }

  @override
  Widget build(BuildContext context) {
    final wide = isDesktop(context);
    final tabs = [
      for (final (i, label) in [...unitKinds.map((k) => k.label), 'SimpleX'].indexed)
        _KindTab(key: Key('convert-tab-$i'), label: label, selected: i == _tab, onTap: () => _setTab(i)),
    ];
    final (:calculator, :table) = _tab == 2 ? _simplex(wide: wide) : _units(wide: wide);
    return Scaffold(
      appBar: const PageBar(title: 'Konversi Satuan'),
      body: wide
          // The web on a PC: tabs from the left, the calculator beside its
          // table, both in view without scrolling.
          ? PageWidth(
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Row(
                    children: [
                      for (final tab in tabs) Padding(padding: const EdgeInsets.only(right: 8), child: SizedBox(width: 140, child: tab)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: calculator)),
                      const SizedBox(width: 24),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: table)),
                    ],
                  ),
                ],
              ),
            )
          : Column(
              children: [
                Container(
                  color: AppColors.surface,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(
                    children: [
                      for (final (i, tab) in tabs.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: tab),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    children: [...calculator, ...table],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _input() => _NumberBox(
        controller: _text,
        focusNode: _focus,
        onClear: () {
          _text.clear();
          _unfocus();
        },
      );

  Widget _swap(VoidCallback onTap) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Material(
            color: AppColors.orange,
            shape: const CircleBorder(),
            elevation: 1,
            shadowColor: const Color(0x33101828),
            child: InkWell(
              key: const Key('convert-swap'),
              customBorder: const CircleBorder(),
              onTap: () {
                _unfocus();
                onTap();
              },
              child: const Tooltip(
                message: 'Tukar',
                child: SizedBox(width: 44, height: 44, child: Icon(Icons.swap_vert, color: Colors.white, size: 24)),
              ),
            ),
          ),
        ),
      );

  // ---- Tekanan / Torsi ----

  /// The calculator and, below it on a phone or beside it on a PC, the
  /// table of every unit.
  ({List<Widget> calculator, List<Widget> table}) _units({required bool wide}) {
    final value = parseNumber(_text.text);
    double? valueIn(UnitDef u) => value == null ? null : convertUnit(value, _from, u);
    final options = [for (final u in _kind.units) (u, u.symbol)];
    final calculator = [
      _FromCard(
        input: _input(),
        unit: Builder(
          builder: (anchor) => _UnitPill(
            key: const Key('convert-from'),
            label: _from.symbol,
            onTap: () => _pick(anchor, options, _from, (u) => _setUnits(from: u)),
          ),
        ),
        note: _from.name,
      ),
      _swap(() => _setUnits(from: _to, to: _from)),
      _ToCard(
        result: formatValue(valueIn(_to)),
        unit: Builder(
          builder: (anchor) => _UnitPill(
            key: const Key('convert-to'),
            label: _to.symbol,
            onDark: true,
            onTap: () => _pick(anchor, options, _to, (u) => _setUnits(to: u)),
          ),
        ),
        note: '1 ${_from.symbol} = ${formatValue(convertUnit(1, _from, _to))} ${_to.symbol}',
      ),
    ];
    final table = [
      _CapsLabel('SEMUA SATUAN', padding: EdgeInsets.fromLTRB(4, wide ? 0 : 24, 4, 8)),
      Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (i, u) in _kind.units.where((u) => u != _from).indexed)
              InkWell(
                onTap: () {
                  _unfocus();
                  _setUnits(to: u);
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: u == _to ? AppColors.navySoft : null,
                    border: i == 0 ? null : Border(top: BorderSide(color: AppColors.divider)),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 72,
                        child: Text(
                          u.symbol,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.navy),
                        ),
                      ),
                      Expanded(child: Text(u.name, style: TextStyle(fontSize: 12, color: AppColors.muted))),
                      Text(
                        formatValue(valueIn(u)),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: u == _to ? AppColors.navy : AppColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
    return (calculator: calculator, table: table);
  }

  // ---- SimpleX ----

  ({List<Widget> calculator, List<Widget> table}) _simplex({required bool wide}) {
    final factor = _series.factor(_system);
    final rows = _series.rows(_system);
    final maxPressure = _series.maxPressure(_system);
    final value = parseNumber(_text.text);
    final pressure = value == null ? null : (_fromTorque ? value / factor : value);
    final over = pressure != null && pressure > maxPressure;
    String result = '–';
    if (value != null && !over && value >= 0) {
      if (_fromTorque) {
        result = _system == TorqueSystem.metric ? formatValue(pressure) : groupDigits(pressure!.round());
      } else {
        result = groupDigits((value * factor).round());
      }
    }
    int? nearest;
    if (pressure != null && !over && pressure > 0) {
      nearest = rows.reduce((a, b) => (b.$1 - pressure).abs() < (a.$1 - pressure).abs() ? b : a).$1;
    }
    final fromUnit = _fromTorque ? _system.torque : _system.pressure;
    final toUnit = _fromTorque ? _system.pressure : _system.torque;
    final calculator = [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 0, 8),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 16, color: AppColors.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Torque Conversion Table', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ),
            Builder(
              builder: (anchor) => _UnitPill(
                key: const Key('simplex-brand'),
                label: _brand.name,
                height: 36,
                onTap: () => _pick(
                  anchor,
                  [for (final b in wrenchBrands) (b, b.name)],
                  _brand,
                  (b) => _setSimplex(brand: b),
                ),
              ),
            ),
          ],
        ),
      ),
      _SeriesBar(
        series: [for (final s in _brand.series) s.name],
        selected: _series.name,
        onPick: (name) {
          _unfocus();
          _setSimplex(series: _brand.named(name));
        },
      ),
      const SizedBox(height: 12),
      _FromCard(
        input: _input(),
        unit: Builder(
          builder: (anchor) => _UnitPill(
            key: const Key('convert-from'),
            label: fromUnit,
            onTap: () => _pick(
              anchor,
              [
                for (final s in TorqueSystem.values) (s, _fromTorque ? s.torque : s.pressure),
              ],
              _system,
              (s) => _setSimplex(system: s),
            ),
          ),
        ),
        note: _fromTorque ? 'Torque' : 'Pressure',
      ),
      _swap(() {
        // The result becomes the number typed, so the pair reads the other way.
        if (result != '–') _text.text = result.replaceAll(' ', '');
        setState(() => _fromTorque = !_fromTorque);
      }),
      _ToCard(
        result: result,
        unit: _UnitPill(label: toUnit, onDark: true),
        note: '${_fromTorque ? 'Pressure' : 'Torque'} · Torque factor ${factor.toStringAsFixed(4)}',
        warning: over ? 'Melebihi kapasitas (maks ${groupDigits(maxPressure)} ${_system.pressure})' : null,
      ),
    ];
    final table = [
      if (!wide) const SizedBox(height: 16),
      _ChartCard(
        title: 'TABEL ${_series.name}',
        open: _tableOpen,
        onToggle: () {
          _unfocus();
          setState(() => _tableOpen = !_tableOpen);
        },
        rows: rows,
        nearest: nearest,
        pressureUnit: _system.pressure,
        torqueUnit: _system.torque,
        formula: '${_system.pressureLabel} = Torque / ${factor.toStringAsFixed(4)}',
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Row(
          children: [
            Text('Sumber: ', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            InkWell(
              key: const Key('simplex-source'),
              onTap: () => launchUrl(Uri.parse(_brand.source), mode: LaunchMode.externalApplication)
                  .catchError((_) => false),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _brand.name,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.navy,
                    decoration: TextDecoration.underline,
                    decorationColor: AppColors.navy,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ];
    return (calculator: calculator, table: table);
  }
}

class _KindTab extends StatelessWidget {
  const _KindTab({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.navyFill : AppColors.surface,
      shape: StadiumBorder(side: BorderSide(color: selected ? AppColors.navyFill : AppColors.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: SizedBox(
          height: 40,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? Colors.white : AppColors.inkSoft,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The number box of the Dari card: grey at rest, white with a navy edge
/// while typing, a clear button once something is typed.
class _NumberBox extends StatelessWidget {
  const _NumberBox({required this.controller, required this.focusNode, required this.onClear});

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: focusNode,
      builder: (context, _) {
        final focused = focusNode.hasFocus;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            color: focused ? AppColors.surface : AppColors.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: focused ? AppColors.navy : Colors.transparent, width: 1.5),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('convert-input'),
                  controller: controller,
                  focusNode: focusNode,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: AppColors.ink),
                  decoration: InputDecoration(
                    hintText: '0',
                    hintStyle: TextStyle(color: AppColors.faint),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    filled: false,
                  ),
                ),
              ),
              if (controller.text.isNotEmpty)
                IconButton(
                  key: const Key('convert-clear'),
                  tooltip: 'Hapus',
                  onPressed: onClear,
                  icon: Icon(Icons.cancel, size: 20, color: AppColors.faint),
                )
              else
                const SizedBox(width: 12),
            ],
          ),
        );
      },
    );
  }
}

class _FromCard extends StatelessWidget {
  const _FromCard({required this.input, required this.unit, required this.note});

  final Widget input;
  final Widget unit;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: cardShadow,
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Dari', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: input),
              const SizedBox(width: 12),
              unit,
            ],
          ),
          const SizedBox(height: 8),
          Text(note, style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
    );
  }
}

class _ToCard extends StatelessWidget {
  const _ToCard({required this.result, required this.unit, required this.note, this.warning});

  final String result;
  final Widget unit;
  final String note;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.header,
        borderRadius: BorderRadius.circular(16),
        boxShadow: cardShadow,
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Ke', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.headerMuted)),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  result,
                  key: const Key('convert-result'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: Colors.white),
                ),
              ),
              const SizedBox(width: 12),
              unit,
            ],
          ),
          const SizedBox(height: 4),
          Text(note, style: const TextStyle(fontSize: 12, color: AppColors.headerMuted)),
          if (warning case final warning?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                warning,
                key: const Key('simplex-warning'),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFFDA29B)),
              ),
            ),
        ],
      ),
    );
  }
}

/// A unit (or brand) pill; with [onTap] it shows a chevron and opens a menu.
class _UnitPill extends StatelessWidget {
  const _UnitPill({super.key, required this.label, this.onTap, this.onDark = false, this.height = 40});

  final String label;
  final VoidCallback? onTap;
  final bool onDark;
  final double height;

  @override
  Widget build(BuildContext context) {
    final background = onDark ? AppColors.orange : AppColors.navySoft;
    final foreground = onDark ? const Color(0xFF1F2328) : AppColors.navy;
    return Material(
      color: background,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: height,
          padding: EdgeInsets.fromLTRB(16, 0, onTap == null ? 16 : 8, 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: foreground)),
              if (onTap != null) ...[
                const SizedBox(width: 2),
                Icon(Icons.expand_more, size: 20, color: foreground),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SeriesBar extends StatelessWidget {
  const _SeriesBar({required this.series, required this.selected, required this.onPick});

  final List<String> series;
  final String selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: cardShadow,
      ),
      child: Row(
        children: [
          for (final (i, name) in series.indexed) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Material(
                color: name == selected ? AppColors.navySoft : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  key: Key('simplex-series-$name'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onPick(name),
                  child: SizedBox(
                    height: 40,
                    child: Center(
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: name == selected ? FontWeight.w600 : FontWeight.w400,
                          color: name == selected ? AppColors.navy : AppColors.inkSoft,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CapsLabel extends StatelessWidget {
  const _CapsLabel(this.text, {this.padding = EdgeInsets.zero, this.color});

  final String text;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.66, color: color ?? AppColors.muted),
      ),
    );
  }
}

/// The maker's chart, folded by default; open it shows three columns side by
/// side, the row nearest to the result marked.
class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.open,
    required this.onToggle,
    required this.rows,
    required this.nearest,
    required this.pressureUnit,
    required this.torqueUnit,
    required this.formula,
  });

  final String title;
  final bool open;
  final VoidCallback onToggle;
  final List<(int, int)> rows;
  final int? nearest;
  final String pressureUnit;
  final String torqueUnit;
  final String formula;

  @override
  Widget build(BuildContext context) {
    final perColumn = (rows.length / 3).ceil();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const Key('simplex-table'),
            onTap: onToggle,
            child: SizedBox(
              height: 52,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(child: _CapsLabel(title, color: AppColors.navy)),
                    if (open) Text('Tutup', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    const SizedBox(width: 4),
                    Icon(open ? Icons.expand_less : Icons.expand_more, size: 18, color: AppColors.muted),
                  ],
                ),
              ),
            ),
          ),
          if (open) ...[
            Container(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.divider))),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var c = 0; c < 3; c++) ...[
                      if (c > 0) VerticalDivider(width: 1, thickness: 1, color: AppColors.divider),
                      Expanded(
                        child: Column(
                          children: [
                            _ChartRow(pressureUnit.toUpperCase(), torqueUnit.toUpperCase(), header: true),
                            for (final (p, t) in rows.skip(c * perColumn).take(perColumn))
                              _ChartRow(groupDigits(p), groupDigits(t), marked: p == nearest),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.divider))),
              alignment: Alignment.centerRight,
              child: Text(formula, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChartRow extends StatelessWidget {
  const _ChartRow(this.pressure, this.torque, {this.header = false, this.marked = false});

  final String pressure;
  final String torque;
  final bool header;
  final bool marked;

  @override
  Widget build(BuildContext context) {
    final style = header
        ? TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.66, color: AppColors.muted)
        : TextStyle(fontSize: 13, color: marked ? AppColors.navy : AppColors.muted);
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: marked ? AppColors.navySoft : null,
        border: header ? null : Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(pressure, maxLines: 1, style: style)),
          Text(
            torque,
            maxLines: 1,
            style: header
                ? style
                : style.copyWith(fontWeight: FontWeight.w600, color: marked ? AppColors.navy : AppColors.ink),
          ),
        ],
      ),
    );
  }
}
