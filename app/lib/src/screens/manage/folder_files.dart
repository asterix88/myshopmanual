import 'package:flutter/material.dart';

import '../../models.dart' show formatSize;
import '../../platform/file_picker.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/common.dart';
import '../desktop/layout.dart' show shortDate;
import 'manage_controller.dart';

/// The middle column: where files go in (the drop zone, and for a unit
/// the subfolder), the uploads on their way, and the folder's files with
/// Ganti and Hapus.
class FolderFiles extends StatelessWidget {
  const FolderFiles({super.key, required this.controller});

  final ManageController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final folder = c.folder!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DropZone(
          kind: folder.kind,
          // A unit picks the subfolder; an APL model has none.
          destination: folder.apl ? null : _SubfolderPicker(controller: c),
          into: folder.label,
          onPick: () async => c.addFiles(await pickFiles(folder.kind)),
        ),
        for (final task in c.folderUploads) ...[
          const SizedBox(height: 12),
          if (task.waitsForPassword)
            _PasswordCard(
              key: ObjectKey(task),
              task: task,
              onUpload: (password) => c.unlock(task, password),
              onCancel: () => c.cancel(task),
            )
          else
            _UploadCard(task: task, onClose: () => task.error == null ? c.cancel(task) : c.dismiss(task)),
        ],
        const SizedBox(height: 12),
        _FileTable(controller: c),
      ],
    );
  }
}

/// Where files go in: "Folder tujuan" (a unit's subfolders) above a
/// drop area that also opens the file dialog.
class _DropZone extends StatelessWidget {
  const _DropZone({required this.kind, required this.destination, required this.into, required this.onPick});

  final FileKind kind;
  final Widget? destination;

  /// Named under the drop area when there is no [destination] ("APL PC210").
  final String into;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(fontSize: 12, color: AppColors.muted);
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (destination != null) ...[
            Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 6, right: 12),
                  child: Text('Folder tujuan', style: small),
                ),
                destination!,
              ],
            ),
            const SizedBox(height: 12),
          ],
          Material(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const Key('manage-pick'),
              onTap: onPick,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const AppIcon(AppGlyph.upload, size: 26),
                    const SizedBox(width: 14),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            kind == FileKind.sheet ? 'Tarik file Excel (.xlsx) ke sini' : 'Tarik PDF ke sini',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          Text.rich(
                            TextSpan(
                              style: small,
                              children: [
                                const TextSpan(text: 'atau '),
                                TextSpan(
                                  text: 'pilih file',
                                  style: TextStyle(color: AppColors.navy, fontWeight: FontWeight.w600),
                                ),
                                if (destination == null) TextSpan(text: ' · masuk ke $into'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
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

/// A PDF locked with a password: sent once its password is typed.
class _PasswordCard extends StatefulWidget {
  const _PasswordCard({super.key, required this.task, required this.onUpload, required this.onCancel});

  final UploadTask task;
  final ValueChanged<String> onUpload;
  final VoidCallback onCancel;

  @override
  State<_PasswordCard> createState() => _PasswordCardState();
}

class _PasswordCardState extends State<_PasswordCard> {
  final _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    _password.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _upload() {
    if (_password.text.isNotEmpty) widget.onUpload(_password.text);
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 16),
      decoration: BoxDecoration(
        color: AppColors.orangeSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.orange.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _FileIcon(locked: true, onTint: true),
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
                    const SizedBox(height: 2),
                    Text(
                      'Dikunci password · ${formatSize(task.file.size)}',
                      style: TextStyle(fontSize: 12, color: AppColors.orangeText),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Batalkan upload',
                onPressed: widget.onCancel,
                icon: AppIcon(AppGlyph.close, size: 16, color: AppColors.inkSoft),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('manage-password'),
                    controller: _password,
                    obscureText: true,
                    autofocus: true,
                    onSubmitted: (_) => _upload(),
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      labelText: 'Password dokumen',
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.surface,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  key: const Key('manage-password-upload'),
                  onPressed: _password.text.isEmpty ? null : _upload,
                  child: const Text('Upload'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text('Dipakai sekali untuk membuat indeks, tidak disimpan', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
    );
  }
}

class _FileIcon extends StatelessWidget {
  const _FileIcon({this.locked = false, this.onTint = false});

  final bool locked;

  /// On the orange card of a locked upload: a white tile.
  final bool onTint;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: !locked ? AppColors.navySoft : onTint ? AppColors.surface : AppColors.orangeSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: locked
        ? AppIcon(AppGlyph.lock, size: 18, color: AppColors.orangeText)
        : const AppIcon(AppGlyph.document, size: 18),
  );
}

/// FILE, UKURAN, DIPERBARUI and the actions; the file name is the one in
/// the folder, with its subfolder under it.
class _FileTable extends StatelessWidget {
  const _FileTable({required this.controller});

  final ManageController controller;

  Future<void> _replace(FolderFile file) async {
    final picked = await pickFiles(controller.folder!.kind, multiple: false);
    if (picked.isNotEmpty) await controller.replace(file, picked.first);
  }

  Future<void> _delete(BuildContext context, FolderFile file) async {
    final ok = await showDialog<bool>(context: context, builder: (_) => _DeleteDialog(file: file));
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

  final FolderFile file;
  final VoidCallback onReplace;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final folder = file.subfolder.replaceAll('/', ' / ');
    final small = TextStyle(fontSize: 12, color: AppColors.muted);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          _FileIcon(locked: file.locked),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                Text(folder.isEmpty ? file.detail : '$folder · ${file.detail}', style: small),
              ],
            ),
          ),
          SizedBox(width: 80, child: Text(file.size == 0 ? '-' : formatSize(file.size), style: small)),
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

/// Where a unit's next PDFs go: the unit folder, one of its subfolders, or
/// a new one ("Sub folder baru…"). Subfolders show as folders on the unit's
/// page in the app.
class _SubfolderPicker extends StatelessWidget {
  const _SubfolderPicker({required this.controller});

  final ManageController controller;

  /// The "Sub folder baru…" item.
  static const _new = '\u0000';

  Future<void> _pick(BuildContext context, String? path) async {
    if (path == null) return;
    if (path != _new) return controller.pickSubfolder(path);
    await showDialog<void>(
      context: context,
      builder: (_) => _NewSubfolderDialog(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Container(
      width: 320,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: DropdownButton<String>(
        key: const Key('manage-subfolder'),
        value: c.subfolder,
        isExpanded: true,
        isDense: true,
        underline: const SizedBox.shrink(),
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13, color: AppColors.ink),
        items: [
          DropdownMenuItem(value: '', child: Text(c.folder!.id)),
          for (final s in c.subfolders)
            DropdownMenuItem(value: s, child: Text('${c.folder!.id} / ${s.replaceAll('/', ' / ')}')),
          const DropdownMenuItem(value: _new, child: Text('Sub folder baru…')),
        ],
        onChanged: (path) => _pick(context, path),
      ),
    );
  }
}

class _NewSubfolderDialog extends StatefulWidget {
  const _NewSubfolderDialog({required this.controller});

  final ManageController controller;

  @override
  State<_NewSubfolderDialog> createState() => _NewSubfolderDialogState();
}

class _NewSubfolderDialogState extends State<_NewSubfolderDialog> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    final error = widget.controller.addSubfolder(_name.text);
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sub folder baru'),
      content: SizedBox(
        width: 380,
        child: TextField(
          key: const Key('manage-new-subfolder'),
          controller: _name,
          autofocus: true,
          decoration: InputDecoration(labelText: 'Nama', hintText: 'Contoh: Wiring Diagram', errorText: _error),
          onSubmitted: (_) => _create(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(onPressed: _create, child: const Text('Buat')),
      ],
    );
  }
}

/// Asks before a file goes to the Tempat sampah: a short title, the file as
/// it looks in the table (a long name wraps), then where it goes.
class _DeleteDialog extends StatelessWidget {
  const _DeleteDialog({required this.file});

  final FolderFile file;

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(fontSize: 12, color: AppColors.muted);
    return Dialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Hapus file?', style: Theme.of(context).dialogTheme.titleTextStyle),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.line),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    _FileIcon(locked: file.locked),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            file.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            file.size == 0 ? file.detail : '${file.detail} · ${formatSize(file.size)}',
                            style: small,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text('Disimpan di Tempat sampah selama 30 hari', style: Theme.of(context).dialogTheme.contentTextStyle),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const Key('manage-delete-ok'),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Hapus'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
