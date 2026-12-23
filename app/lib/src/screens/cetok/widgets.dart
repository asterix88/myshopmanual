/// Small building blocks used by more than one Cetok Online tab.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../cetok.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'style.dart';

/// Shrinks a little while pressed.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child});

  final Widget child;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (down != _down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          child: widget.child,
        ),
      );
}

class CetokSearchBox extends StatelessWidget {
  const CetokSearchBox({super.key, required this.controller, required this.hint, required this.onChanged, this.autofocus = false});

  final TextEditingController controller;
  final String hint;
  final VoidCallback onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      textInputAction: TextInputAction.search,
      onChanged: (_) => onChanged(),
      style: TextStyle(fontSize: 13, color: AppColors.ink),
      decoration: cetokInput(hint).copyWith(
        prefixIcon: Icon(Icons.search, size: 20, color: AppColors.muted),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Hapus',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  controller.clear();
                  onChanged();
                },
              ),
      ),
    );
  }
}

/// A round chip: navy when chosen.
class CetokChip extends StatelessWidget {
  const CetokChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.small = false,
    this.check = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool small;

  /// Shows a tick while chosen (one of several that can be chosen).
  final bool check;

  @override
  Widget build(BuildContext context) {
    final height = small ? 30.0 : 34.0;
    return Pressable(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        height: height,
        decoration: BoxDecoration(
          color: selected ? AppColors.navy : (small ? AppColors.navySoft : AppColors.surface),
          border: Border.all(color: selected ? AppColors.navy : (small ? AppColors.navySoft : AppColors.border)),
          borderRadius: BorderRadius.circular(height / 2),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(height / 2),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: small ? 10 : 14),
              child: Center(
                widthFactor: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (check && selected) ...[
                      const Icon(Icons.check, size: 15, color: Colors.white),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: small ? 12 : 13,
                        fontWeight: FontWeight.w500,
                        color: selected ? Colors.white : (small ? AppColors.navy : AppColors.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// RFU / NOT RFU / no status as a coloured dot and word.
class StatusDot extends StatelessWidget {
  const StatusDot(this.status, {super.key, this.size = 11});

  final String? status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(status);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(status ?? 'Tanpa status', style: TextStyle(fontSize: size, fontWeight: FontWeight.w600, color: color)),
      ],
    );
  }
}

/// A quantity with "pcs"; red when none is left.
class QtyText extends StatelessWidget {
  const QtyText(this.qty, {super.key, this.size = 22});

  final int qty;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          '$qty',
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: qty <= 0 ? AppColors.danger : AppColors.ink,
          ),
        ),
        const SizedBox(width: 3),
        Text('pcs', style: TextStyle(fontSize: 11, color: AppColors.muted)),
      ],
    );
  }
}

/// One stock row: part number(s), name and qty, then status, location and
/// unit under a thin line.
class PartCard extends StatelessWidget {
  const PartCard({super.key, required this.part, this.highlight = '', this.onTap});

  final CetokPart part;
  final String highlight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final n in part.numbers)
                      Text.rich(
                        _marked(n, highlight),
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.navy),
                      ),
                    const SizedBox(height: 2),
                    Text.rich(
                      _marked(part.desc, highlight),
                      style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              QtyText(part.qty),
            ],
          ),
          const SizedBox(height: 8),
          Divider(height: 1, thickness: 1, color: AppColors.divider),
          const SizedBox(height: 8),
          Row(
            children: [
              StatusDot(part.status),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  part.loc.isEmpty ? '–' : part.loc,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
                ),
              ),
              const SizedBox(width: 8),
              Text(part.unit, style: TextStyle(fontSize: 11, color: AppColors.muted)),
            ],
          ),
          if (part.remarks != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: AppColors.orangeSoft, borderRadius: BorderRadius.circular(8)),
                  child: Text('Ket: ${part.remarks}', style: TextStyle(fontSize: 11, color: AppColors.orangeText)),
                ),
              ),
            ),
        ],
      ),
    );
    return onTap == null ? card : Pressable(child: card);
  }
}

TextSpan _marked(String text, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return TextSpan(text: text);
  final lower = text.toLowerCase();
  final spans = <TextSpan>[];
  var at = 0;
  while (true) {
    final found = lower.indexOf(q, at);
    if (found < 0) break;
    if (found > at) spans.add(TextSpan(text: text.substring(at, found)));
    spans.add(TextSpan(
      text: text.substring(found, found + q.length),
      style: TextStyle(backgroundColor: AppColors.highlight, color: const Color(0xFF1F2328)),
    ));
    at = found + q.length;
  }
  if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
  return TextSpan(children: spans);
}

/// Drops the keyboard's focus, so it doesn't come back when a sheet over
/// the screen closes.
void dropFocus() => FocusManager.instance.primaryFocus?.unfocus(disposition: UnfocusDisposition.scope);

/// Excavator or bulldozer, from the model code (D375A-6R is a bulldozer).
String unitGroup(String unit) => unitModelCode(unit).startsWith('D') ? 'BULLDOZER' : 'EXCAVATOR';

/// "Semua unit" pill like "Semua lokasi": opens a sheet where several unit
/// models can be ticked, with a round × to clear the choice. Stok and
/// Riwayat share [picked]. [counts] (parts per unit) shows in the sheet.
class UnitFilter extends StatelessWidget {
  const UnitFilter({super.key, required this.units, required this.picked, this.counts});

  final List<String> units;
  final ValueNotifier<Set<String>> picked;
  final Map<String, int>? counts;

  Future<void> _open(BuildContext context) async {
    dropFocus();
    final chosen = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (_) => _UnitSheet(
        units: [...units, ...picked.value.where((u) => !units.contains(u))],
        counts: counts,
        chosen: picked.value,
      ),
    );
    if (chosen != null) picked.value = chosen;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: picked,
      builder: (context, chosen, _) {
        final active = chosen.isNotEmpty;
        final fg = active ? Colors.white : AppColors.ink;
        final label = switch (chosen.length) {
          0 => 'Semua unit',
          1 => chosen.first,
          final n => '$n unit',
        };
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Pressable(
                child: Material(
                  key: const Key('cetok-unit'),
                  color: active ? AppColors.navy : AppColors.surface,
                  shape: StadiumBorder(side: BorderSide(color: active ? AppColors.navy : AppColors.border)),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => _open(context),
                    child: SizedBox(
                      height: 34,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.agriculture_outlined, size: 16, color: fg),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
                              ),
                            ),
                            Icon(Icons.keyboard_arrow_down, size: 18, color: fg),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (active)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Tooltip(
                  message: 'Hapus filter unit',
                  child: Material(
                    color: AppColors.surface,
                    shape: CircleBorder(side: BorderSide(color: AppColors.border)),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => picked.value = const {},
                      child: SizedBox(width: 34, height: 34, child: Icon(Icons.close, size: 16, color: AppColors.inkSoft)),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Ticks unit models, grouped Excavator / Bulldozer; pops the choice.
class _UnitSheet extends StatefulWidget {
  const _UnitSheet({required this.units, required this.counts, required this.chosen});

  final List<String> units;
  final Map<String, int>? counts;
  final Set<String> chosen;

  @override
  State<_UnitSheet> createState() => _UnitSheetState();
}

class _UnitSheetState extends State<_UnitSheet> {
  late final _chosen = {...widget.chosen};

  @override
  Widget build(BuildContext context) {
    final counts = widget.counts;
    final groups = <String, List<String>>{'EXCAVATOR': [], 'BULLDOZER': []};
    for (final u in widget.units) {
      groups[unitGroup(u)]!.add(u);
    }
    final total = counts == null ? null : _chosen.fold<int>(0, (n, u) => n + (counts[u] ?? 0));
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Model unit',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink)),
                  ),
                  TextButton(
                    onPressed: _chosen.isEmpty ? null : () => setState(_chosen.clear),
                    child: const Text('Hapus pilihan'),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                children: [
                  for (final MapEntry(key: group, value: units) in groups.entries)
                    if (units.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
                        child: Text(group,
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: AppColors.muted)),
                      ),
                      for (final u in units)
                        Material(
                          key: ValueKey('unit-$u'),
                          color: _chosen.contains(u) ? AppColors.navySoft : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _chosen.contains(u) ? _chosen.remove(u) : _chosen.add(u));
                            },
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Row(
                                children: [
                                  _Tick(on: _chosen.contains(u)),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(u,
                                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.ink)),
                                  ),
                                  if (counts != null)
                                    Text('${counts[u] ?? 0} part', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                ],
              ),
            ),
            Divider(height: 1, thickness: 1, color: AppColors.divider),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: FilledButton(
                key: const Key('cetok-unit-apply'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.navyFill,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => Navigator.pop(context, {..._chosen}),
                child: Text(
                  _chosen.isEmpty
                      ? 'Tampilkan semua unit'
                      : total == null
                          ? 'Tampilkan ${_chosen.length} unit'
                          : 'Tampilkan $total part',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: on ? AppColors.navy : AppColors.surface,
          border: Border.all(color: on ? AppColors.navy : AppColors.faint, width: 2),
          borderRadius: BorderRadius.circular(6),
        ),
        child: on ? const Icon(Icons.check, size: 15, color: Colors.white) : null,
      );
}

/// "114 part · 2 unit": the count, plus how many units are chosen.
String countWithUnits(int n, String noun, Set<String> units) =>
    units.isEmpty ? '$n $noun' : '$n $noun · ${units.length} unit';
