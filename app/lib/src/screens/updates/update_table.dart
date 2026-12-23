import 'package:flutter/material.dart';

import '../../models.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/common.dart';
import '../desktop/layout.dart';
import '../shell.dart';
import '../viewer_screen.dart';
import 'update_info.dart';

/// The update list on the web on a PC: one table, the updates not seen
/// before this visit first.
class UpdateTable extends StatelessWidget {
  const UpdateTable({super.key, required this.groups});

  /// Heading (BARU, SEBELUMNYA) with its updates and whether they are fresh.
  final List<(String, bool, List<ManualUpdate>)> groups;

  @override
  Widget build(BuildContext context) {
    final band = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.muted);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Row(
            line: false,
            cells: [for (final head in const ['DOKUMEN', 'UNIT', 'PERUBAHAN', 'UKURAN', 'TANGGAL']) Text(head, style: band)],
          ),
          for (final (label, fresh, updates) in groups) ...[
            Container(
              color: AppColors.field,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(label, style: band),
            ),
            for (final update in updates) _UpdateRow(update: update, fresh: fresh),
          ],
        ],
      ),
    );
  }
}

class _UpdateRow extends StatelessWidget {
  const _UpdateRow({required this.update, required this.fresh});

  final ManualUpdate update;
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final file = update.file;
    final canOpen = canOpenUpdate(store, update);
    final (change, color) = changeLabel(update.kind);
    final cell = TextStyle(fontSize: 13, color: AppColors.inkSoft);
    return InkWell(
      key: Key('update-${file.key}'),
      onTap: canOpen ? () => openViewer(context, file) : null,
      child: _Row(
        cells: [
          Row(
            children: [
              UpdatePreview(update: update, fresh: fresh, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  file.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
              ),
            ],
          ),
          Text(update.unitName, style: cell),
          Text(change, style: cell.copyWith(fontWeight: FontWeight.w600, color: color)),
          Text(formatSize(file.pdf.size), style: cell),
          Text(file.updatedAt == null ? '-' : shortDate(file.updatedAt!.toLocal()), style: cell),
        ],
        trailing: canOpen ? AppIcon(AppGlyph.chevronRight, size: 18, color: AppColors.muted) : null,
      ),
    );
  }
}

/// Dokumen takes the room left by the other columns.
class _Row extends StatelessWidget {
  const _Row({required this.cells, this.trailing, this.line = true});

  final List<Widget> cells;
  final Widget? trailing;

  /// A line above the row; the header has none.
  final bool line;

  static const _widths = [160.0, 150.0, 100.0, 120.0];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(border: line ? Border(top: BorderSide(color: AppColors.divider)) : null),
      child: Row(
        children: [
          Expanded(child: Padding(padding: const EdgeInsets.only(right: 16), child: cells[0])),
          for (final (i, width) in _widths.indexed) SizedBox(width: width, child: cells[i + 1]),
          SizedBox(width: 24, child: trailing),
        ],
      ),
    );
  }
}
