import 'package:flutter/material.dart';

import '../../models.dart';
import '../../store.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/doc_preview.dart';
import '../shell.dart';

/// What changed, as the update list names it, in its status colour.
(String, Color) changeLabel(UpdateKind kind) => switch (kind) {
      UpdateKind.added => ('Baru', AppColors.green),
      UpdateKind.newVersion => ('Versi baru', AppColors.update),
      UpdateKind.withdrawn => ('Ditarik dari server', AppColors.muted),
    };

/// The manual can be opened: on the phone, or on the server while online.
bool canOpenUpdate(AppStore store, ManualUpdate update) =>
    store.isDownloaded(update.file.key) || (store.online == true && store.catalog.file(update.file.key) != null);

/// The phone holds the server's current version of the manual.
bool isUpToDate(AppStore store, ManualUpdate update) {
  final mine = store.localManual(update.file.key);
  return mine != null && update.kind != UpdateKind.withdrawn && mine.file.pdf.sha256 == update.file.pdf.sha256;
}

/// Page 1 of the manual, with an orange dot while the update is [fresh].
class UpdatePreview extends StatelessWidget {
  const UpdatePreview({super.key, required this.update, required this.fresh, required this.size});

  final ManualUpdate update;
  final bool fresh;
  final double size;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final file = update.file;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        DocPreview(path: store.readyThumbPath(file), glyph: docGlyph(file), size: size),
        if (fresh)
          Positioned(
            top: -3,
            right: -3,
            child: Container(
              key: const Key('update-fresh'),
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: AppColors.orange,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.surface, width: 2),
              ),
            ),
          ),
      ],
    );
  }
}
