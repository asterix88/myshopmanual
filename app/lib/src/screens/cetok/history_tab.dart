/// The Riwayat tab: Cetok Online's history (Input, Ambil, Transfer), newest
/// first, grouped by day. Read only; editing stays on the website.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../cetok.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/excavator_loader.dart';
import 'widgets.dart';

class HistoryTab extends StatefulWidget {
  const HistoryTab({super.key, required this.cetok, required this.units, required this.active});

  final Cetok cetok;

  /// The chosen unit models (none = every unit), shared with Stok.
  final ValueNotifier<Set<String>> units;

  /// Whether the tab is on screen; it reads the history when first opened
  /// and again after the stock changed.
  final bool active;

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  CetokKind? _kind;
  CetokHistory? _history;
  bool _loading = false;
  String? _error;
  DateTime? _readAt;
  Timer? _typing;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    widget.units.addListener(_reload);
    _scroll.addListener(_nearEnd);
    if (widget.active) _reload();
  }

  @override
  void didUpdateWidget(HistoryTab old) {
    super.didUpdateWidget(old);
    final stale = _history == null || (widget.cetok.updated != null && widget.cetok.updated != _readAt);
    if (widget.active && !old.active && stale) _reload();
  }

  @override
  void dispose() {
    widget.units.removeListener(_reload);
    _typing?.cancel();
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _nearEnd() {
    if (_scroll.position.extentAfter < 600) _more();
  }

  Future<void> _reload() async {
    final run = ++_run;
    final history = CetokHistory(
      widget.cetok,
      units: widget.units.value.toList(),
      kind: _kind,
      search: _query.text,
    );
    _readAt = widget.cetok.updated;
    setState(() {
      _history = history;
      _error = null;
      _loading = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await _more(run: run);
  }

  Future<void> _more({int? run}) async {
    final history = _history;
    if (history == null || _loading || history.done) return;
    run ??= _run;
    setState(() => _loading = true);
    try {
      await history.more();
      if (run == _run) _error = null;
    } on CetokException catch (e) {
      if (run == _run) _error = e.message;
    } finally {
      if (mounted && run == _run) setState(() => _loading = false);
    }
  }

  Future<void> _pickKind() async {
    dropFocus();
    final picked = await showModalBottomSheet<(CetokKind?,)>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                child: Text('Jenis', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink)),
              ),
              for (final kind in [null, ...CetokKind.values])
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: kind == _kind ? AppColors.navySoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      key: Key('cetok-kind-${kind?.name ?? 'all'}'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.pop(context, (kind,)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        child: Row(
                          children: [
                            if (kind == null) const SizedBox(width: 32, height: 32) else KindIcon(kind, size: 32),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                kind == null ? 'Semua jenis' : kindLabel(kind),
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: kind == _kind ? FontWeight.w600 : FontWeight.w500,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            if (kind == _kind) Icon(Icons.check, size: 20, color: AppColors.navy),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && picked.$1 != _kind && mounted) {
      _kind = picked.$1;
      unawaited(_reload());
    }
  }

  @override
  Widget build(BuildContext context) {
    final history = _history;
    final entries = history?.entries ?? const <CetokEntry>[];
    final total = history?.total;
    final rows = <Object>[];
    String? day;
    for (final e in entries) {
      final d = dayLabel(e.time);
      if (d != day) rows.add(d);
      day = d;
      rows.add(e);
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: CetokSearchBox(
            controller: _query,
            hint: 'Cari part number, nama part, atau WO',
            onChanged: () {
              setState(() {});
              _typing?.cancel();
              _typing = Timer(const Duration(milliseconds: 400), _reload);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Flexible(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: UnitFilter(units: widget.cetok.units, picked: widget.units),
                ),
              ),
              const SizedBox(width: 8),
              _KindButton(
                label: _kind == null ? 'Semua jenis' : kindLabel(_kind!),
                active: _kind != null,
                onTap: _pickKind,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              total == null ? '' : countWithUnits(total, 'riwayat', widget.units.value),
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: entries.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(32),
                    children: [
                      if (_loading || history == null)
                        const ExcavatorLoader(label: 'Memuat riwayat…')
                      else if (_error != null)
                        _Empty(title: _error!, onRetry: _reload)
                      else
                        _Empty(
                          title: 'Tidak ada riwayat',
                          note: _query.text.trim().isNotEmpty || _kind != null || widget.units.value.isNotEmpty
                              ? 'Coba ganti pencarian, unit, atau jenis'
                              : null,
                        ),
                    ],
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: rows.length + 1,
                    itemBuilder: (context, i) {
                      if (i == rows.length) {
                        if (_error != null) return _Empty(title: _error!, onRetry: _more);
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: _loading
                                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                                : const SizedBox.shrink(),
                          ),
                        );
                      }
                      final row = rows[i];
                      if (row is String) {
                        return Padding(
                          padding: EdgeInsets.fromLTRB(2, i == 0 ? 4 : 10, 2, 8),
                          child: Text(row, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: HistoryCard(entry: row as CetokEntry),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

String kindLabel(CetokKind kind) => switch (kind) {
      CetokKind.input => 'Input',
      CetokKind.take => 'Ambil',
      CetokKind.move => 'Transfer',
    };

(Color, Color) _kindColors(CetokKind kind) => switch (kind) {
      CetokKind.input => (AppColors.greenSoft, AppColors.green),
      CetokKind.take => (AppColors.orangeSoft, AppColors.orangeText),
      CetokKind.move => (AppColors.navySoft, AppColors.navy),
    };

/// "Hari ini", "Kemarin", or "13 Des 2026".
String dayLabel(DateTime t) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final ago = today.difference(day).inDays;
  if (ago == 0) return 'Hari ini';
  if (ago == 1) return 'Kemarin';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  return '${t.day} ${months[t.month - 1]} ${t.year}';
}

class KindIcon extends StatelessWidget {
  const KindIcon(this.kind, {super.key, this.size = 36});

  final CetokKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _kindColors(kind);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size / 3)),
      child: Icon(
        switch (kind) {
          CetokKind.input => Icons.add,
          CetokKind.take => Icons.outbox_outlined,
          CetokKind.move => Icons.swap_horiz,
        },
        size: size / 2,
        color: fg,
      ),
    );
  }
}

/// One history line, like the website's card.
class HistoryCard extends StatelessWidget {
  const HistoryCard({super.key, required this.entry});

  final CetokEntry entry;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final (_, fg) = _kindColors(e.kind);
    final sign = switch (e.kind) {
      CetokKind.input => '+',
      CetokKind.take => '−',
      CetokKind.move => '',
    };
    final hm = '${e.time.hour.toString().padLeft(2, '0')}.${e.time.minute.toString().padLeft(2, '0')}';
    final meta = TextStyle(fontSize: 12, color: AppColors.inkSoft);
    Widget line(IconData icon, Widget child) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 14, color: AppColors.muted)),
              const SizedBox(width: 6),
              Expanded(child: child),
            ],
          ),
        );
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KindIcon(e.kind),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.desc, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink)),
                          Text(e.pn, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.navy)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(kindLabel(e.kind), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
                        Text(
                          '$sign${e.qty}',
                          style: TextStyle(
                            fontSize: 19,
                            height: 1.15,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: fg,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (e.unit.isNotEmpty) _Tag(e.unit),
                    if (e.status != null) StatusDot(e.status),
                    if (e.wo != null) _Tag('WO ${e.wo}', navy: true),
                    if (e.woTake != null) _Tag('WO AMBIL ${e.woTake}', navy: true),
                  ],
                ),
                const SizedBox(height: 5),
                line(
                  Icons.location_on_outlined,
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: e.loc.isEmpty ? '–' : e.loc),
                        if (e.dest != null) ...[
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(Icons.arrow_forward, size: 13, color: AppColors.muted),
                            ),
                          ),
                          TextSpan(text: e.dest),
                        ],
                      ],
                    ),
                    style: meta,
                  ),
                ),
                if (e.note != null) line(Icons.notes, Text(e.note!, style: meta)),
                line(
                  Icons.person_outline,
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          [if (e.name != null) e.name!, if (e.nrp != null) e.nrp!].join(' · '),
                          style: meta.copyWith(color: AppColors.muted),
                        ),
                      ),
                      Text(hm, style: meta.copyWith(color: AppColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.navy = false});

  final String text;
  final bool navy;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(color: AppColors.greySoft, borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: TextStyle(fontSize: 11, color: navy ? AppColors.navy : AppColors.inkSoft)),
      );
}

class _KindButton extends StatelessWidget {
  const _KindButton({required this.label, required this.active, required this.onTap});

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? Colors.white : AppColors.ink;
    return Pressable(
      child: Material(
        key: const Key('cetok-kind'),
        color: active ? AppColors.navy : AppColors.surface,
        shape: StadiumBorder(side: BorderSide(color: active ? AppColors.navy : AppColors.border)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 34,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.filter_list, size: 16, color: fg),
                  const SizedBox(width: 5),
                  Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
                  Icon(Icons.keyboard_arrow_down, size: 18, color: fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, this.note, this.onRetry});

  final String title;
  final String? note;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink),
          ),
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(note!, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ],
          if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Coba lagi')),
        ],
      ),
    );
  }
}
