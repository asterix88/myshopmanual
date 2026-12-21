import 'package:flutter/material.dart';

import '../../models.dart';
import '../../platform/pdf_picker.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/common.dart';
import '../desktop/layout.dart' show shortDate;
import 'manage_controller.dart';

/// The middle column: where PDFs go in (the drop zone), the uploads on
/// their way, and the unit's files with Ganti and Hapus.
class UnitFiles extends StatelessWidget {
  const UnitFiles({super.key, required this.controller});

  final ManageController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DropZone(unit: c.unit!.id, onPick: () async => c.addFiles(await pickPdfs())),
        for (final task in c.unitUploads) ...[
          const SizedBox(height: 12),
          _UploadCard(task: task, onClose: () => task.error == null ? c.cancel(task) : c.dismiss(task)),
        ],
        const SizedBox(height: 12),
        _FileTable(controller: c),
      ],
    );
  }
}

class _DropZone extends StatelessWidget {
  const _DropZone({required this.unit, required this.onPick});

  final String unit;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const Key('manage-pick'),
      onTap: onPick,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const AppIcon(AppGlyph.upload, size: 26),
          const SizedBox(width: 14),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Tarik PDF ke sini', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                Text.rich(
                  TextSpan(
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                    children: [
                      const TextSpan(text: 'atau '),
                      TextSpan(
                        text: 'pilih file',
                        style: TextStyle(color: AppColors.navy, fontWeight: FontWeight.w600),
                      ),
                      TextSpan(text: ' · masuk ke $unit. Nama file yang sama menggantikan file lama'),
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

class _UploadCard extends StatelessWidget {
  const _UploadCard({required this.task, required this.onClose});

  final UploadTask task;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final error = task.error;
    final line = error ?? '${(task.progress * 100).round()}% dari ${formatSize(task.file.size)}';
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        children: [
          const _FileIcon(),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.file.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: task.progress,
                          minHeight: 6,
                          color: error == null ? AppColors.navy : AppColors.danger,
                          backgroundColor: AppColors.line,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      line,
                      style: TextStyle(fontSize: 12, color: error == null ? AppColors.muted : AppColors.danger),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: error == null ? 'Batalkan upload' : 'Tutup',
            onPressed: onClose,
            icon: AppIcon(AppGlyph.close, size: 16, color: AppColors.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _FileIcon extends StatelessWidget {
  const _FileIcon();

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: AppColors.navySoft, borderRadius: BorderRadius.circular(12)),
    child: const AppIcon(AppGlyph.document, size: 18),
  );
}

/// FILE, UKURAN, DIPERBARUI and the actions; the file name is the one in
/// the unit folder, with its subfolder under it.
class _FileTable extends StatelessWidget {
  const _FileTable({required this.controller});

  final ManageController controller;

  Future<void> _replace(ManualFile file) async {
    final picked = await pickPdfs(multiple: false);
    if (picked.isNotEmpty) await controller.replace(file, picked.first);
  }

  Future<void> _delete(BuildContext context, ManualFile file) async {
    final name = file.sourcePath.split('/').last;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Hapus $name?'),
        content: const Text('File hilang dari aplikasi dan disimpan di Tempat sampah selama 30 hari'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(
            key: const Key('manage-delete-ok'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok ?? false) await controller.delete(file);
  }

  @override
  Widget build(BuildContext context) {
    final files = controller.files;
    final head = TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: .6, color: AppColors.muted);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Row(
              children: [
                Expanded(child: Text('FILE', style: head)),
                SizedBox(width: 80, child: Text('UKURAN', style: head)),
                SizedBox(width: 110, child: Text('DIPERBARUI', style: head)),
                const SizedBox(width: _actionsWidth),
              ],
            ),
          ),
          if (files.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              child: Text('Belum ada file', style: TextStyle(fontSize: 13, color: AppColors.muted)),
            ),
          for (final f in files) _FileRow(file: f, onReplace: () => _replace(f), onDelete: () => _delete(context, f)),
        ],
      ),
    );
  }
}

const _actionsWidth = 150.0;

class _FileRow extends StatelessWidget {
  const _FileRow({required this.file, required this.onReplace, required this.onDelete});

  final ManualFile file;
  final VoidCallback onReplace;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final parts = file.sourcePath.split('/');
    final folder = parts.length > 1 ? parts.sublist(0, parts.length - 1).join(' / ') : '';
    final small = TextStyle(fontSize: 12, color: AppColors.muted);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          const _FileIcon(),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  parts.last,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                Text(folder.isEmpty ? '${file.pages} halaman' : '$folder · ${file.pages} halaman', style: small),
              ],
            ),
          ),
          SizedBox(width: 80, child: Text(formatSize(file.pdf.size), style: small)),
          SizedBox(
            width: 110,
            child: Text(file.updatedAt == null ? '-' : shortDate(file.updatedAt!.toLocal()), style: small),
          ),
          SizedBox(
            width: _actionsWidth,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(key: Key('manage-replace-${file.id}'), onPressed: onReplace, child: const Text('Ganti')),
                IconButton(
                  key: Key('manage-delete-${file.id}'),
                  tooltip: 'Hapus',
                  onPressed: onDelete,
                  icon: AppIcon(AppGlyph.trash, size: 18, color: AppColors.danger),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
