import 'package:flutter/material.dart';

import '../../apl.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/common.dart';
import '../apl_screen.dart';

/// The APL list on the web on a PC: one table row per part list, grouped
/// like the phone's list.
class AplTable extends StatelessWidget {
  const AplTable({super.key, required this.groups, required this.read, required this.onOpen});

  final Map<String, List<AplEntry>> groups;
  final AplReader read;
  final ValueChanged<AplEntry> onOpen;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Row(line: false, cells: [_Head('DOKUMEN'), _Head('KODE'), _Head('PART NUMBER')]),
          for (final MapEntry(key: group, value: entries) in groups.entries) ...[
            Container(
              color: AppColors.field,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                group,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.muted),
              ),
            ),
            for (final e in entries)
              InkWell(
                key: Key('apl-${e.id}'),
                onTap: () => onOpen(e),
                child: _Row(
                  cells: [
                    Row(
                      children: [
                        SizedBox.square(dimension: 40, child: FittedBox(child: AplPreview(entry: e, read: read))),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            tidyAplTitle(e.title),
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
                          ),
                        ),
                      ],
                    ),
                    Text(e.code.isEmpty ? '-' : e.code, style: TextStyle(fontSize: 13, color: AppColors.muted)),
                    Text('${e.parts}', style: TextStyle(fontSize: 13, color: AppColors.ink)),
                  ],
                  trailing: AppIcon(AppGlyph.chevronRight, size: 18, color: AppColors.muted),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Dokumen takes the room left by Kode and Part number.
class _Row extends StatelessWidget {
  const _Row({required this.cells, this.trailing, this.line = true});

  final List<Widget> cells;
  final Widget? trailing;

  /// A line above the row; the header has none.
  final bool line;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(border: line ? Border(top: BorderSide(color: AppColors.divider)) : null),
      child: Row(
        children: [
          Expanded(child: cells[0]),
          SizedBox(width: 180, child: cells[1]),
          SizedBox(width: 120, child: cells[2]),
          SizedBox(width: 24, child: trailing),
        ],
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: AppColors.muted));
  }
}
