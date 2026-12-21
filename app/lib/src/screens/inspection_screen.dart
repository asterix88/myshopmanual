/// Daily Inspection Monitoring. This file holds the screen itself (loading,
/// filters, the list layout); its pieces are part files under `inspection/`:
///
/// - `header.dart`         navy header, section tabs, model filter button
/// - `finding_list.dart`   unit cards, finding rows, status/age, model sheet
/// - `views.dart`          the Waktu (by date) and Jadwal (daily schedule) views
/// - `finding_sheet.dart`  one finding's detail sheet (fill Action to close)
/// - `add_screen.dart`     "+ Temuan": adding new findings
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../inspection.dart';
import '../theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import '../widgets/excavator_loader.dart';
import 'shell.dart';

part 'inspection/add_screen.dart';
part 'inspection/finding_list.dart';
part 'inspection/finding_sheet.dart';
part 'inspection/header.dart';
part 'inspection/views.dart';

Future<void> openInspection(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InspectionScreen()));

/// The navy of the header, the same in light and dark mode (as on Home).
const _headerNavy = AppColors.header;
const _headerSoft = AppColors.headerMuted;

/// "12/11/2026 9:10:00" -> "12/11 09:10".
String shortUpdate(String s) {
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})/\d{4}(?:\s+(\d{1,2}):(\d{2}))?').firstMatch(s.trim());
  if (m == null) return s;
  final day = '${m[1]!.padLeft(2, '0')}/${m[2]!.padLeft(2, '0')}';
  return m[3] == null ? day : '$day ${m[3]!.padLeft(2, '0')}:${m[4]}';
}

/// Uppercase as it is typed, like the sheet.
class _Upper extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}

/// Daily Inspection Monitoring: the findings of the NRP's section, with
/// ACTION filled in from the phone and new findings added to the sheet.
class InspectionScreen extends StatefulWidget {
  const InspectionScreen({super.key});

  @override
  State<InspectionScreen> createState() => _InspectionScreenState();
}

class _InspectionScreenState extends State<InspectionScreen> {
  final _search = TextEditingController();
  String? _section;
  String? _model;
  String? _flash;
  Timer? _flashTimer;
  _View _view = _View.waktu;
  bool _oldest = false;
  bool _viewRead = false;

  /// The weekday the Jadwal view shows; today whenever the screen opens.
  int _day = DateTime.now().weekday;

  /// The one unit folded open in the Jadwal view (null: none).
  String? _openUnit;

  /// Whether the last day change went forward, for the slide direction.
  bool _dayForward = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_viewRead) return;
    _viewRead = true;
    final store = StoreScope.read(context);
    _view = _View.named(store.dimView);
    _oldest = store.dimOldest;
  }

  void _setView(_View view, {bool? oldest}) {
    setState(() {
      _view = view;
      _oldest = oldest ?? _oldest;
    });
    StoreScope.read(context).setDimView(_view.name, oldest: _oldest);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) StoreScope.read(context).inspection.open();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _flashTimer?.cancel();
    super.dispose();
  }

  List<String> _sections(Inspection data) {
    if (data.sections.isNotEmpty) return data.sections;
    final s = StoreScope.read(context).session;
    final mine = [for (final x in s?.sections ?? const <String>[]) if (inspectionSections.contains(x.toUpperCase())) x.toUpperCase()];
    return (s?.admin ?? false) ? inspectionSections : (mine.isEmpty ? const ['TRACK'] : mine);
  }

  void _flashRow(String id) {
    _flashTimer?.cancel();
    setState(() => _flash = id);
    _flashTimer = Timer(const Duration(milliseconds: 1300), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  void _toast(String text, {VoidCallback? undo}) {
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    messenger.showSnackBar(AppSnackBar(
      content: Text(text),
      duration: const Duration(seconds: 3),
      action: undo == null ? null : SnackBarAction(label: 'Urungkan', onPressed: undo),
    ));
  }

  /// The search box lets go before a sheet or page opens, so closing it
  /// does not bring the keyboard back; a tap on the box does.
  void _dropKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  Future<void> _openRow(Inspection data, InspectionRow row) async {
    _dropKeyboard();
    final before = row.action;
    final result = await showModalBottomSheet<_Saved>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => _FindingSheet(row: row, inspection: data),
    );
    if (result == null || !mounted) return;
    final note = result.sent ? '' : ' · belum terkirim';
    final edited = result.problem;
    if (edited != null) {
      // PROBLEM edited: the row's id follows its new text.
      _flashRow('${row.section}:${row.row}:${inspectionUnitKey(row.unit)}:$edited');
      _toast('${row.unit} temuan diedit$note', undo: () async {
        try {
          await data.editProblem(section: row.section, row: row.row, unit: row.unit, from: edited, to: row.problem);
        } on InspectionException catch (e) {
          if (mounted) showError(context, e);
        }
      });
      return;
    }
    final status = result.action.isEmpty ? 'OPEN' : 'CLOSED';
    _flashRow(row.id);
    final text = before.isNotEmpty && result.action.isNotEmpty ? '${row.unit} action disimpan$note' : '${row.unit} $status$note';
    _toast(text, undo: () async {
      try {
        await data.setAction(row, before);
      } on InspectionException catch (e) {
        if (mounted) showError(context, e);
      }
    });
  }

  Future<void> _openFilter(List<InspectionRow> rows) async {
    _dropKeyboard();
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ModelSheet(rows: rows, current: _model),
    );
    if (picked == null || !mounted) return;
    setState(() => _model = picked.isEmpty ? null : picked);
  }

  Future<void> _add(Inspection data, String section) async {
    _dropKeyboard();
    final message = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => AddInspectionScreen(section: section)),
    );
    if (message != null && mounted) {
      setState(() {
        _model = null;
        _search.clear();
      });
      _toast(message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = StoreScope.of(context).inspection;
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final sections = _sections(data);
        final section = sections.contains(_section) ? _section! : sections.first;
        final tab = data.tabs[section];
        final all = tab?.rows ?? const <InspectionRow>[];
        final q = _search.text.trim().toUpperCase();
        final qKey = inspectionUnitKey(q);
        final shown = [
          for (final r in all)
            if ((_view != _View.model || _model == null || r.model == _model) &&
                (q.isEmpty || (qKey.isNotEmpty && inspectionUnitKey(r.unit).contains(qKey)) || r.problem.toUpperCase().contains(q)))
              r,
        ];
        final updated = tab == null || tab.updated.isEmpty ? '' : ' · Update ${shortUpdate(tab.updated)}';
        return Scaffold(
          backgroundColor: AppColors.background,
          body: Column(
            children: [
              _Header(
                subtitle: '$section$updated',
                sheetUrl: data.sheetUrl,
                sections: sections,
                section: section,
                openCounts: {
                  for (final s in sections) s: (data.tabs[s]?.rows ?? const <InspectionRow>[]).where((r) => !r.closed).length,
                },
                onSection: (s) => setState(() {
                  _section = s;
                  _model = null;
                }),
                search: _search,
                onSearch: () => setState(() {}),
                view: _view,
                onView: (v) {
                  _dropKeyboard();
                  _setView(v);
                },
                loading: data.loading,
                onRefresh: data.refresh,
              ),
              if (data.healthProblem != null) _Bar(text: 'Admin: ${data.healthProblem}', danger: true),
              if (data.pendingCount > 0)
                _Bar(text: '${data.pendingCount} update belum terkirim', icon: Icons.wifi_off_rounded)
              else if (data.error != null && data.tabs.isNotEmpty)
                _Bar(text: data.error!, icon: Icons.wifi_off_rounded),
              if (data.refused != null)
                _Bar(
                  text: 'Tidak tersimpan: ${data.refused}',
                  danger: true,
                  onClose: () => setState(() => data.refused = null),
                ),
              if (all.isNotEmpty && _view == _View.model)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      _ModelButton(
                        label: _model ?? 'Semua',
                        active: _model != null,
                        onTap: () => _openFilter(all),
                      ),
                      if (_model != null)
                        TextButton(
                          onPressed: () => setState(() => _model = null),
                          style: TextButton.styleFrom(foregroundColor: AppColors.muted),
                          child: const Text('Hapus filter', style: TextStyle(fontSize: 13)),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: data.refresh,
                  child: _list(data, section, all, shown),
                ),
              ),
            ],
          ),
          floatingActionButton: data.tabs.isEmpty
              ? null
              : _AddButton(onTap: () => _add(data, section)),
        );
      },
    );
  }

  /// The list under the header. [all] holds every finding of the section,
  /// [shown] only those that pass the search (and, in Model, the filter).
  Widget _list(Inspection data, String section, List<InspectionRow> all, List<InspectionRow> shown) {
    // Nothing read from the sheet yet: still loading, or no connection.
    if (data.tabs.isEmpty) return _notLoaded(data);
    switch (_view) {
      case _View.waktu:
        return _waktuList(data, section, all, shown);
      case _View.jadwal:
        return _jadwalList(data, section, all, shown);
      case _View.model:
        return _modelList(data, section, all, shown);
    }
  }

  Widget _notLoaded(Inspection data) {
    if (data.loading || (data.error == null && data.fetched == null)) {
      return ListView(children: const [SizedBox(height: 120), Center(child: ExcavatorLoader())]);
    }
    return ListView(children: [
      EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Data belum bisa dibuka',
        message: data.error,
        action: FilledButton(onPressed: data.refresh, child: const Text('Coba lagi')),
      ),
    ]);
  }

  /// No finding to show: the section has none yet, or the search finds none.
  Widget _noFindings(String section, List<InspectionRow> all, {required String hint}) => ListView(children: [
        EmptyState(
          icon: Icons.fact_check_outlined,
          title: all.isEmpty ? 'Belum ada temuan ${sectionLabel(section)}' : 'Tidak ada yang cocok',
          message: all.isEmpty ? 'Tambahkan dengan tombol + Temuan' : hint,
        ),
      ]);

  /// Model: a small heading per model, then one card per unit.
  Widget _modelList(Inspection data, String section, List<InspectionRow> all, List<InspectionRow> shown) {
    if (shown.isEmpty) return _noFindings(section, all, hint: 'Coba kata lain atau hapus filter model');
    final byModel = <String, List<InspectionRow>>{};
    for (final r in shown) {
      final model = r.model.isEmpty ? '-' : r.model;
      byModel.putIfAbsent(model, () => []).add(r);
    }
    final today = DateTime.now();
    return ListView(
      key: const Key('inspection-list'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      children: [
        for (final model in byModel.keys) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(model, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.navy, letterSpacing: 0.6)),
                const SizedBox(width: 8),
                Text(_summary(byModel[model]!), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
          // One frame per unit: all its findings together.
          for (final u in _byUnit(byModel[model]!))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _UnitCard(unit: u.key, rows: u.value, today: today, flash: _flash, onTap: (r) => _openRow(data, r)),
            ),
        ],
      ],
    );
  }

  /// Waktu: every finding under its date, newest first (or oldest first
  /// after a tap on the Terbaru button).
  Widget _waktuList(Inspection data, String section, List<InspectionRow> all, List<InspectionRow> shown) {
    if (shown.isEmpty) return _noFindings(section, all, hint: 'Coba kata lain');
    final today = DateTime.now();

    // "HARI INI · 11/12" -> the findings of that day, in the chosen order.
    final byDay = <String, List<InspectionRow>>{};
    for (final r in byDate(shown, oldest: _oldest)) {
      byDay.putIfAbsent(dayHeading(r.found, today), () => []).add(r);
    }
    final openCount = shown.where((r) => !r.closed).length;

    return ListView(
      key: const Key('inspection-list'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      children: [
        _ListHeading(
          title: 'SEMUA TEMUAN',
          top: 8,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$openCount open', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              const SizedBox(width: 8),
              _SortButton(oldest: _oldest, onTap: () => _setView(_view, oldest: !_oldest)),
            ],
          ),
        ),
        for (final day in byDay.keys) ...[
          _DateHeading(day),
          _Card(children: [
            for (final r in byDay[day]!)
              _TimeRow(
                row: r,
                today: today,
                flash: _flash == r.id,
                first: r == byDay[day]!.first,
                onTap: () => _openRow(data, r),
              ),
          ]),
        ],
      ],
    );
  }

  /// Jadwal: the day strip, then the units scheduled on [_day]; a tap on a
  /// unit folds its findings open.
  Widget _jadwalList(Inspection data, String section, List<InspectionRow> all, List<InspectionRow> shown) {
    final today = DateTime.now();
    final units = _scheduledUnits(data, section, shown);

    // Every finding of a unit (also those a problem search would hide).
    List<InspectionRow> findingsOf(String unit) => [
          for (final r in all)
            if (inspectionUnitKey(r.unit) == unit) r,
        ];
    var openCount = 0;
    for (final unit in units) {
      openCount += findingsOf(unit).where((r) => !r.closed).length;
    }
    final dayName = _dayNames[_day - 1];

    return ListView(
      key: const Key('inspection-list'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        _DayStrip(day: _day, today: today.weekday, onDay: _goToDay),
        if (data.schedule[section] == null)
          const EmptyState(icon: Icons.event_note_outlined, title: 'Jadwal belum ada', message: 'Admin belum mengunggah jadwal daily')
        else
          _DaySlide(
            day: _day,
            fromRight: _dayForward,
            onSwipe: (step) => _goToDay(_day + step),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ListHeading(
                  title: '${dayName.toUpperCase()} · ${units.length} UNIT',
                  trailing: Text('$openCount open', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ),
                if (units.isEmpty)
                  EmptyState(
                    icon: Icons.event_available_outlined,
                    title: _search.text.trim().isEmpty ? 'Tidak ada unit di jadwal $dayName' : 'Tidak ada yang cocok',
                  )
                else
                  _Card(children: [
                    for (final unit in units)
                      _ScheduledUnit(
                        unit: unit,
                        rows: findingsOf(unit),
                        open: unit == _openUnit,
                        first: unit == units.first,
                        today: today,
                        flash: _flash,
                        // One unit open at a time: opening this one closes the other.
                        onToggle: () => setState(() => _openUnit = unit == _openUnit ? null : unit),
                        onRow: (r) => _openRow(data, r),
                      ),
                  ]),
              ],
            ),
          ),
      ],
    );
  }

  /// Shows [day] (DateTime.monday..sunday) in the Jadwal view; the list
  /// slides in from the side of the new day and every unit is folded.
  void _goToDay(int day) {
    if (day < DateTime.monday || day > DateTime.sunday || day == _day) return;
    setState(() {
      _dayForward = day > _day;
      _day = day;
      _openUnit = null;
    });
  }

  /// The units on the schedule of [_day]. While searching, only those whose
  /// code matches or that have a matching finding in [shown].
  List<String> _scheduledUnits(Inspection data, String section, List<InspectionRow> shown) {
    final scheduled = data.scheduledOn(section, _day);
    final search = inspectionUnitKey(_search.text.trim());
    if (search.isEmpty) return scheduled;
    final unitsWithMatch = {for (final r in shown) inspectionUnitKey(r.unit)};
    return [
      for (final unit in scheduled)
        if (unit.contains(search) || unitsWithMatch.contains(unit)) unit,
    ];
  }
}

/// "+ Temuan": a compact orange button, 44 high (mockup v33).
class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.orange,
        elevation: 3,
        shadowColor: Colors.black38,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: const Key('inspection-add'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: const SizedBox(
            height: 44,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 0, 16, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add, size: 20, color: Colors.white),
                  SizedBox(width: 6),
                  Text('Temuan', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
                ],
              ),
            ),
          ),
        ),
      );
}
