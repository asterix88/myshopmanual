import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models.dart';
import '../../store.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/round_buttons.dart';
import '../desktop/layout.dart';
import '../shell.dart';
import '../viewer_screen.dart';
import 'update_info.dart';

/// One update on the phone, laid out like the unit page's manual cards: the
/// card opens the manual, the round button downloads it.
class UpdateCard extends StatelessWidget {
  const UpdateCard({super.key, required this.update, required this.fresh});

  final ManualUpdate update;

  /// Not seen before this visit of the list.
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final file = update.file;
    final progress = store.downloads[file.key];
    final upToDate = isUpToDate(store, update);
    // The web version reads manuals online only.
    final canDownload = !kIsWeb && update.kind != UpdateKind.withdrawn && !upToDate;
    final (change, color) = changeLabel(update.kind);
    final detail = progress != null
        ? 'Mengunduh ${(progress.fraction * 100).round()}%'
        : upToDate
            ? 'Siap dibuka offline'
            : canDownload
                ? formatSize(file.downloadSize)
                : null;

    final Widget? action;
    if (progress != null) {
      action = DownloadProgressButton(fraction: progress.fraction, onPressed: () => store.pauseDownload(file.key));
    } else if (canDownload) {
      action = RoundIconButton(
        tooltip: update.kind == UpdateKind.newVersion ? 'Perbarui' : 'Unduh',
        onPressed: () => _download(context, store),
        child: Icon(Icons.download_rounded, size: 22, color: AppColors.navy),
      );
    } else {
      action = null;
    }

    return AppCard(
      onTap: canOpenUpdate(store, update) ? () => openViewer(context, file) : null,
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      child: Row(
        children: [
          UpdatePreview(update: update, fresh: fresh, size: 56),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3),
                ),
                Text(
                  [update.unitName, if (file.updatedAt != null) shortDate(file.updatedAt!.toLocal())].join(' · '),
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: change, style: TextStyle(fontWeight: FontWeight.w600, color: color)),
                      if (detail != null) TextSpan(text: ' · $detail'),
                    ],
                  ),
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action],
        ],
      ),
    );
  }

  Future<void> _download(BuildContext context, AppStore store) async {
    try {
      await store.download(update.file, unitName: update.unitName);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}
