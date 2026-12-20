import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/unit_icon.dart';
import 'shell.dart';
import 'viewer_screen.dart';

/// The navy "Lanjutkan membaca" card: on Home for the manual read last,
/// on a unit page for that unit's manual read last. The × hides it until
/// the next page is read.
class ContinueReadingCard extends StatelessWidget {
  const ContinueReadingCard({super.key, required this.read, required this.onClose});

  final LastRead read;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final file = store.fileByKey(read.fileKey);
    // A manual read online can only be continued while online.
    if (file == null || (store.localManual(file.key) == null && store.online != true)) {
      return const SizedBox.shrink();
    }
    final progress = file.pages == 0 ? 0.0 : (read.page / file.pages).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Material(
        color: AppColors.header,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openViewer(context, file, page: read.page),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                // The unit's machine picture, like in its folder.
                Container(
                  width: 52,
                  height: 40,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                  child: UnitIcon(unitId: file.unitId, width: 46, height: 34),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Lanjutkan membaca',
                        style: TextStyle(color: Color(0xFFF5B26B), fontSize: 11, fontWeight: FontWeight.w500),
                      ),
                      Text(
                        [file.title, 'hlm ${read.page}'].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3,
                          color: AppColors.orange,
                          backgroundColor: const Color(0xFF3A5582),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  onPressed: onClose,
                  icon: const Icon(Icons.close, size: 20, color: AppColors.headerMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
