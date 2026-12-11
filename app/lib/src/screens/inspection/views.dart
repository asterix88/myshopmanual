part of '../inspection_screen.dart';

// The Waktu and Jadwal views (mockup v31): findings by date, and the units
// scheduled on a weekday with their findings folded under each unit.

/// Waktu, Jadwal or Model, picked with the icons next to the search box.
enum _View {
  waktu('Waktu', AppGlyph.clock),
  jadwal('Jadwal', AppGlyph.calendar),
  model('Model', AppGlyph.stack);

  const _View(this.label, this.glyph);

  final String label;
  final AppGlyph glyph;

  static _View named(String name) => values.firstWhere((v) => v.name == name, orElse: () => waktu);
}

const _dayNames = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];

/// [rows] newest first (or oldest first), by DATE; a later sheet row counts
/// as newer on the same day. Rows without a readable date go last.
List<InspectionRow> byDate(List<InspectionRow> rows, {required bool oldest}) {
  final list = [...rows];
  list.sort((a, b) {
    final x = a.found, y = b.found;
    if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
    final c = oldest ? x.compareTo(y) : y.compareTo(x);
    if (c != 0) return c;
    return oldest ? a.row.compareTo(b.row) : b.row.compareTo(a.row);
  });
  return list;
}

/// "HARI INI · 11/12", "KEMARIN · 10/12", "SELASA · 08/12".
String dayHeading(DateTime? d, DateTime today) {
  if (d == null) return 'TANPA TANGGAL';
  final date = '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
  final days = DateTime(today.year, today.month, today.day).difference(d).inDays;
  final name = days == 0 ? 'HARI INI' : days == 1 ? 'KEMARIN' : _dayNames[d.weekday - 1].toUpperCase();
  return '$name · $date';
}

/// A small caps heading with something on the right.
class _ListHeading extends StatelessWidget {
  const _ListHeading({required this.title, this.trailing, this.top = 12});

  final String title;
  final Widget? trailing;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(4, top, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.navy)),
            ),
            ?trailing,
          ],
        ),
      );
}

/// A date's heading in the Waktu list: grey caps.
class _DateHeading extends StatelessWidget {
  const _DateHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.muted)),
      );
}

/// Terbaru / Terlama: one tap flips the Waktu order.
class _SortButton extends StatelessWidget {
  const _SortButton({required this.oldest, required this.onTap});

  final bool oldest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: AppColors.border)),
        child: InkWell(
          key: const Key('inspection-sort'),
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          onTap: onTap,
          child: SizedBox(
            height: 32,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppIcon(AppGlyph.sort, size: 16),
                  const SizedBox(width: 4),
                  Text(oldest ? 'Terlama' : 'Terbaru', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.navy)),
                ],
              ),
            ),
          ),
        ),
      );
}

/// White card with rows split by thin lines.
class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: cardShadow, color: AppColors.surface),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}

/// One finding in the Waktu list: "unit · model" on top, then the problem
/// and "HM · inspector"; age or CLOSED on the right.
class _TimeRow extends StatelessWidget {
  const _TimeRow({required this.row, required this.today, required this.flash, required this.first, required this.onTap});

  final InspectionRow row;
  final DateTime today;
  final bool flash;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 12, color: AppColors.muted);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: flash ? AppColors.greenSoft : AppColors.surface,
        border: first ? null : Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('finding-${row.id}'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(children: [
                          TextSpan(text: row.unit, style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.navy)),
                          if (row.model.isNotEmpty) TextSpan(text: ' · ${row.model}'),
                        ]),
                        style: muted,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        row.problem,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          height: 1.4,
                          color: row.closed ? AppColors.muted : AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text('HM ${row.hm} · ${_who(row)}', style: muted),
                      if (row.closed) ...[
                        const SizedBox(height: 4),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'ACTION  ',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: AppColors.green),
                              ),
                              TextSpan(text: row.action),
                            ],
                          ),
                          style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.ink),
                        ),
                      ],
                      if (row.pending) ...[
                        const SizedBox(height: 4),
                        Text('Belum terkirim', style: TextStyle(fontSize: 12, color: AppColors.amber)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: row.closed ? const _ClosedMark() : _AgeText(age: row.ageOn(today)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Senin..Minggu in one card. A navy block slides to the chosen day;
/// today is marked with a small orange line.
class _DayStrip extends StatelessWidget {
  const _DayStrip({required this.day, required this.today, required this.onDay});

  final int day;
  final int today;
  final ValueChanged<int> onDay;

  static const _slide = Duration(milliseconds: 320);

  @override
  Widget build(BuildContext context) => Container(
        height: 44,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), boxShadow: cardShadow, color: AppColors.surface),
        child: LayoutBuilder(
          builder: (context, box) {
            final cellWidth = box.maxWidth / 7;
            return Stack(
              children: [
                // The navy block under the chosen day; it slides when the day changes.
                AnimatedPositioned(
                  duration: _slide,
                  curve: Curves.easeOutCubic,
                  left: (day - 1) * cellWidth,
                  top: 0,
                  bottom: 0,
                  width: cellWidth,
                  child: Container(
                    decoration: BoxDecoration(color: AppColors.navyFill, borderRadius: BorderRadius.circular(9)),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var d = 1; d <= 7; d++)
                      Expanded(
                        child: GestureDetector(
                          key: Key('inspection-day-$d'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onDay(d),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              AnimatedDefaultTextStyle(
                                duration: _slide,
                                style: DefaultTextStyle.of(context).style.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: d == day ? Colors.white : AppColors.ink,
                                ),
                                child: Text(_dayNames[d - 1].substring(0, 3)),
                              ),
                              if (d == today)
                                Positioned(
                                  bottom: 4,
                                  child: Container(
                                    width: 12,
                                    height: 2,
                                    decoration: BoxDecoration(color: AppColors.orange, borderRadius: BorderRadius.circular(1)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      );
}

/// Slides the Jadwal list in when the day changes: the next day comes in
/// from the right, the day before from the left. A swipe on the list
/// changes the day too (left = next day, right = day before).
class _DaySlide extends StatelessWidget {
  const _DaySlide({required this.day, required this.fromRight, required this.onSwipe, required this.child});

  final int day;

  /// true when the new day is after the old one.
  final bool fromRight;

  /// +1 for the next day, -1 for the day before.
  final ValueChanged<int> onSwipe;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (drag) {
          final speed = drag.primaryVelocity ?? 0;
          if (speed < -300) onSwipe(1);
          if (speed > 300) onSwipe(-1);
        },
        child: ClipRect(
          child: AnimatedSwitcher(
            duration: _DayStrip._slide,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeOutCubic,
            // Only the new day's list is drawn: the old one disappears at
            // once, so it never floats across the screen while leaving.
            layoutBuilder: (current, previous) => current ?? const SizedBox.shrink(),
            transitionBuilder: (list, animation) {
              // A short slide (a third of the width) from the side of the
              // new day, fading in at the same time.
              final side = fromRight ? 0.3 : -0.3;
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(begin: Offset(side, 0), end: Offset.zero).animate(animation),
                  child: list,
                ),
              );
            },
            child: KeyedSubtree(key: ValueKey(day), child: child),
          ),
        ),
      );
}

/// A scheduled unit: its code and open count; a tap folds its findings
/// open underneath.
class _ScheduledUnit extends StatelessWidget {
  const _ScheduledUnit({
    required this.unit,
    required this.rows,
    required this.open,
    required this.first,
    required this.today,
    required this.flash,
    required this.onToggle,
    required this.onRow,
  });

  final String unit;
  final List<InspectionRow> rows;
  final bool open;
  final bool first;
  final DateTime today;
  final String? flash;
  final VoidCallback onToggle;
  final ValueChanged<InspectionRow> onRow;

  @override
  Widget build(BuildContext context) {
    final openCount = rows.where((r) => !r.closed).length;
    final count = openCount > 0
        ? '$openCount open'
        : rows.isEmpty
            ? 'Tidak ada temuan'
            : '${rows.length} close';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key('scheduled-$unit'),
            onTap: rows.isEmpty ? null : onToggle,
            child: Container(
              decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: AppColors.divider))),
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      unit,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: openCount == 0 ? AppColors.muted : AppColors.navy),
                    ),
                  ),
                  Text(count, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: AppIcon(AppGlyph.chevronDown, size: 18, color: rows.isEmpty ? AppColors.divider : (open ? AppColors.navy : AppColors.muted)),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open)
          for (final r in rows) _FindingRow(row: r, today: today, flash: flash == r.id, onTap: () => onRow(r)),
      ],
    );
  }
}
