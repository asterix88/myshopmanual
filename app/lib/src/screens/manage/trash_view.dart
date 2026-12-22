import 'package:flutter/material.dart';

import '../../manage_api.dart';
import '../../models.dart' show formatSize;
import '../../theme.dart';
import '../../widgets/common.dart';
import 'manage_controller.dart';

/// Tempat sampah: manuals and APL sheets replaced or deleted in the last
/// 30 days, each
/// with Pulihkan (a job that puts it back where it was).
class TrashView extends StatelessWidget {
  const TrashView({super.key, required this.controller});

  final ManageController controller;

  @override
  Widget build(BuildContext context) {
    final items = controller.trash;
    final now = controller.now();
    final head = TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: .6, color: AppColors.muted);
    final small = TextStyle(fontSize: 12, color: AppColors.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Tempat sampah', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        Text('Terhapus permanen ${TrashItem.keepDays} hari setelah masuk', style: small),
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: Row(
                  children: [
                    Expanded(child: Text('FILE', style: head)),
                    SizedBox(width: 120, child: Text('UNIT', style: head)),
                    SizedBox(width: 80, child: Text('UKURAN', style: head)),
                    SizedBox(width: 120, child: Text('SISA WAKTU', style: head)),
                    const SizedBox(width: 100),
                  ],
                ),
              ),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                  child: Text('Tempat sampah kosong', style: TextStyle(fontSize: 13, color: AppColors.muted)),
                ),
              for (final item in items)
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: AppColors.divider)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                      SizedBox(width: 120, child: Text(item.place, style: small)),
                      SizedBox(width: 80, child: Text(formatSize(item.size), style: small)),
                      SizedBox(width: 120, child: Text('${item.daysLeft(now)} hari', style: small)),
                      SizedBox(
                        width: 100,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton(
                            onPressed: item.path.isEmpty || controller.sending ? null : () => controller.restore(item),
                            child: const Text('Pulihkan'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
