import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';
import '../platform/io.dart';
import '../platform/runtime.dart';
import '../public_downloads.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import '../widgets/unit_icon.dart';
import 'continue_reading.dart';
import 'shell.dart';
import 'viewer_screen.dart';

/// A unit's folder: its subfolders first, each opened on its own page, then
/// one card per manual, each downloaded on its own.
class UnitScreen extends StatefulWidget {
  const UnitScreen({super.key, required this.unitId, this.folder = const [], this.focus});

  final String unitId;

  /// The subfolder shown, as its path inside the unit folder (empty: the
  /// unit folder itself).
  final List<String> folder;

  /// A manual to scroll to (from the download notification).
  final String? focus;

  @override
  State<UnitScreen> createState() => _UnitScreenState();
}

class _UnitScreenState extends State<UnitScreen> {
  bool _editing = false;
  final Set<String> _selected = {};
  final _filter = TextEditingController();
  final _focusKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Opened: this unit's updates count as seen (badges and bell clear).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) StoreScope.read(context).markUnitUpdatesSeen(widget.unitId);
    });
    if (widget.focus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _focusKey.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(target, alignment: 0.2, duration: const Duration(milliseconds: 300));
        }
      });
    }
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  /// Shown when the folder holds this many manuals or more.
  static const _filterFrom = 6;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final unit = store.units.where((u) => u.id == widget.unitId).firstOrNull;
    if (unit == null) {
      return Scaffold(appBar: AppBar(), body: const EmptyState(icon: Icons.folder_off, title: 'Unit tidak ditemukan'));
    }
    final all = store.filesOf(unit);
    final inFolder = all.where((f) => _startsWith(f.folder, widget.folder)).toList();
    final query = _filter.text.trim().toLowerCase();
    // Typing a name lists the matching manuals of this folder and every
    // folder inside it, without the folders themselves.
    final files = query.isEmpty
        ? all.where((f) => _sameList(f.folder, widget.folder)).toList()
        : inFolder.where((f) => f.title.toLowerCase().contains(query)).toList();
    final subfolders = query.isEmpty ? _subfolders(all, widget.folder) : const <(String, List<ManualFile>)>[];
    final onPhone = files.where((f) => store.isDownloaded(f.key)).toList();
    final atTop = widget.folder.isEmpty && query.isEmpty && !_editing;
    // CAT units always show their 7 SIS books, also the ones not uploaded yet.
    final slots = atTop && isCat(unit) ? catSlots(files) : null;

    return PopScope(
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_exitEdit);
      },
      child: Scaffold(
        appBar: _editing ? _editBar(onPhone) : _normalBar(unit, onPhone.isNotEmpty, inFolder),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          children: [
            if (_editing)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(
                  'Pilih file yang akan dihapus',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ),
            if (atTop)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _SummaryCard(unit: unit, count: inFolder.length),
              ),
            if (atTop)
              if (store.lastReadIn(unit.id) case final read? when !read.hidden)
                ContinueReadingCard(read: read, onClose: () => store.hideLastRead(unitId: unit.id)),
            if (!_editing && inFolder.length >= _filterFrom)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: TextField(
                  controller: _filter,
                  onChanged: (_) => setState(() {}),
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.surface,
                    hintText: widget.folder.isEmpty ? 'Cari file di ${unit.name}' : 'Cari file di ${widget.folder.last}',
                    prefixIcon: Icon(Icons.search, size: 20, color: AppColors.muted),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Hapus',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setState(_filter.clear),
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            if (!_editing)
              for (final (name, inside) in subfolders)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _FolderCard(
                    name: name,
                    files: inside,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => UnitScreen(unitId: unit.id, folder: [...widget.folder, name]),
                    )),
                  ),
                ),
            // Below the subfolders, the folder's own files get a heading, so
            // they don't read as part of the last subfolder.
            if (!_editing && subfolders.isNotEmpty && files.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: SectionLabel('Manual'),
              ),
            if (slots != null)
              for (final (title, file) in slots)
                Padding(
                  key: file != null && file.key == widget.focus ? _focusKey : null,
                  padding: const EdgeInsets.only(bottom: 10),
                  child: file == null ? _WaitingCard(title: title) : _FileCard(file: file, unit: unit),
                )
            else
              for (final file in files)
                Padding(
                  key: file.key == widget.focus ? _focusKey : null,
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _editing
                      ? _SelectableFile(
                          file: file,
                          enabled: store.isDownloaded(file.key),
                          selected: _selected.contains(file.key),
                          onChanged: (v) => setState(() => v ? _selected.add(file.key) : _selected.remove(file.key)),
                        )
                      : _FileCard(file: file, unit: unit),
                ),
            if (files.isEmpty && subfolders.isEmpty && slots == null)
              query.isEmpty
                  ? const EmptyState(icon: Icons.folder_off_outlined, title: 'Folder ini kosong')
                  : const EmptyState(icon: Icons.search_off, title: 'Tidak ada file dengan nama itu'),
          ],
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        floatingActionButton: _editing && _selected.isNotEmpty
            ? FloatingActionButton.extended(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
                onPressed: () => _deleteSelected(store, files),
                icon: const Icon(Icons.delete_outline),
                label: Text(
                  'Hapus dari HP (${formatSize(files.where((f) => _selected.contains(f.key)).fold(0, (s, f) => s + f.downloadSize))})',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              )
            : null,
      ),
    );
  }

  PreferredSizeWidget _normalBar(Unit unit, bool canEdit, List<ManualFile> inFolder) => AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.folder.isEmpty ? unit.name : widget.folder.last),
            // Inside a subfolder the line below says whose folder it is.
            if (widget.folder.isNotEmpty || unit.kind.isNotEmpty)
              Text(
                widget.folder.isEmpty ? unit.kind : [unit.name, ...widget.folder.take(widget.folder.length - 1)].join(' / '),
                style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w400),
              ),
          ],
        ),
        actions: [
          _downloadAllButton(unit, inFolder),
          if (canEdit)
            TextButton(
              onPressed: () => setState(() => _editing = true),
              child: const Text('Edit', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          const SizedBox(width: 8),
        ],
      );

  /// Every manual of this folder and the folders inside it that is not on
  /// the phone yet, one tap away.
  Widget _downloadAllButton(Unit unit, List<ManualFile> inFolder) {
    final store = StoreScope.of(context);
    final missing = inFolder.where((f) => !store.isDownloaded(f.key)).toList();
    // The web version reads manuals online only.
    if (missing.isEmpty || kIsWeb) return const SizedBox.shrink();
    final running = missing.any((f) => store.downloadQueue.contains(f.key) || store.downloads.containsKey(f.key));
    // Icon above a small label: narrow, so the unit's name stays whole.
    final color = running ? AppColors.muted : AppColors.navy;
    return InkWell(
      key: const Key('download-all'),
      borderRadius: BorderRadius.circular(10),
      onTap: running ? null : () => _confirmDownloadAll(unit, missing),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            running
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(Icons.download_rounded, size: 22, color: color),
            const SizedBox(height: 2),
            Text(
              running ? 'Mengunduh…' : 'Unduh semua',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDownloadAll(Unit unit, List<ManualFile> missing) async {
    final store = StoreScope.read(context);
    final size = missing.fold(0, (s, f) => s + f.downloadSize);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Unduh ${missing.length} file?', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        content: Text('Total ${formatSize(size)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Unduh')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await store.downloadAll(missing, unitName: unit.name);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  PreferredSizeWidget _editBar(List<ManualFile> onPhone) => AppBar(
        leading: IconButton(
          tooltip: 'Selesai edit',
          icon: const Icon(Icons.close),
          onPressed: () => setState(_exitEdit),
        ),
        title: Text('${_selected.length} dipilih'),
        actions: [
          TextButton(
            onPressed: () => setState(() => _selected.addAll(onPhone.map((f) => f.key))),
            child: const Text('Pilih semua', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 8),
        ],
      );

  void _exitEdit() {
    _editing = false;
    _selected.clear();
  }

  Future<void> _deleteSelected(AppStore store, List<ManualFile> files) async {
    final count = _selected.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Hapus $count file dari HP?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await store.deleteManuals(_selected);
    if (mounted) setState(_exitEdit);
  }
}

/// Page 1 of the manual in a rounded square, or its icon until the preview
/// has been fetched; the same size for every file.
class _DocPreview extends StatelessWidget {
  const _DocPreview({required this.path, required this.glyph});

  final String? path;
  final AppGlyph glyph;

  static const double size = 56;

  @override
  Widget build(BuildContext context) {
    final path = this.path;
    if (path == null) return DocTile(glyph, size: size);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: imageFile(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: 192,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => DocTile(glyph, size: size),
      ),
    );
  }
}

class _FileCard extends StatelessWidget {
  const _FileCard({required this.file, required this.unit});

  final ManualFile file;
  final Unit unit;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final downloaded = store.isDownloaded(file.key);
    final progress = store.downloads[file.key];
    final remote = store.catalog.file(file.key);
    final hasNewVersion = downloaded && remote != null &&
        remote.pdf.sha256 != store.localManual(file.key)!.file.pdf.sha256;
    final withdrawn = downloaded && remote == null;
    final unitRead = store.lastReadIn(unit.id);
    final lastPage = unitRead?.fileKey == file.key ? unitRead!.page : null;
    // Not downloaded: still readable straight from the server while online.
    final canRead = downloaded || (store.online == true && remote != null);
    final partial = downloaded || progress != null ? 0 : store.partialBytes(file);

    // Option A: the card itself opens the manual (online when not on the
    // phone); one round button on the right downloads, shows progress and,
    // once the manual is on the phone, copies it to the Download folder.
    return AppCard(
      onTap: canRead ? () => openViewer(context, file, page: lastPage) : null,
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      child: ListenableBuilder(
        listenable: PublicDownloads.instance,
        builder: (context, _) {
          final name = PublicDownloads.fileName(file.title);
          // Not for CAT's SIS books: they stay inside the app.
          final canSave = downloaded && !hasNewVersion && !isCat(unit) && PublicDownloads.instance.canSave(name);
          final Widget? status;
          if (progress != null) {
            status = Text(
              'Mengunduh ${(progress.fraction * 100).round()}%',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.navy),
            );
          } else if (!downloaded) {
            status = partial > 0
                ? Text(
                    'Terunduh ${formatSize(partial)} dari ${formatSize(file.downloadSize)}',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  )
                : null;
          } else if (hasNewVersion) {
            status = Text(
              'Versi baru tersedia',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.update),
            );
          } else if (withdrawn) {
            status = Text('Sudah ditarik dari server', style: TextStyle(fontSize: 12, color: AppColors.muted));
          } else if (lastPage != null) {
            status = Text('Terakhir dibuka: hlm $lastPage', style: TextStyle(fontSize: 12, color: AppColors.muted));
          } else {
            status = Row(
              children: [
                Icon(Icons.check_circle, size: 14, color: AppColors.green),
                const SizedBox(width: 4),
                Text(
                  'Siap dibuka offline',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.green),
                ),
              ],
            );
          }
          final Widget? action;
          if (progress != null) {
            action = _ProgressButton(fraction: progress.fraction, onPressed: () => store.pauseDownload(file.key));
          } else if ((!downloaded || hasNewVersion) && !kIsWeb) {
            action = _RoundButton(
              tooltip: hasNewVersion ? 'Perbarui' : partial > 0 ? 'Lanjutkan unduhan' : 'Unduh',
              onPressed: () => _download(context, store),
              child: Icon(Icons.download_rounded, size: 22, color: AppColors.navy),
            );
          } else if (canSave) {
            action = _RoundButton(
              tooltip: 'Simpan file',
              onPressed: () => _saveToDownloads(context, store, name),
              child: const _SaveToFolderIcon(),
            );
          } else {
            action = null;
          }
          return Row(
            children: [
              _DocPreview(path: store.readyThumbPath(remote ?? file), glyph: docGlyph(file)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(file.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3)),
                    if (progress == null && !downloaded)
                      Text(
                        '${file.pages} halaman · ${formatSize(file.downloadSize)}',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    if (!file.searchable)
                      Text(
                        'Dokumen hasil scan, tidak bisa melakukan pencarian pada dokumen ini',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    if (status != null) ...[const SizedBox(height: 2), status],
                  ],
                ),
              ),
              if (action != null) ...[const SizedBox(width: 8), action],
            ],
          );
        },
      ),
    );
  }

  Future<void> _saveToDownloads(BuildContext context, AppStore store, String name) async {
    final downloads = PublicDownloads.instance;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        // Wider than other dialogs: close to the screen edges.
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
        title: const Text('Simpan file?'),
        content: const SizedBox(
          width: double.maxFinite,
          child: Text('Tersimpan di /Download/MyManual'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Tidak')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.navyFill),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ya'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await downloads.save(store.pdfPath(file), name);
      final shown = messenger.showSnackBar(AppSnackBar(
        content: Text('Tersimpan di Download/MyManual/$name'),
        action: SnackBarAction(
          label: 'BUKA',
          onPressed: () async {
            if (!await downloads.open(name)) {
              messenger.showSnackBar(const AppSnackBar(content: Text('Tidak ada aplikasi untuk membuka PDF')));
            }
          },
        ),
      ));
      // Some phones keep a snackbar with a button up (accessibility
      // settings); close it ourselves after the 2 seconds.
      var open = true;
      unawaited(shown.closed.then((_) => open = false));
      Timer(const Duration(seconds: 2), () {
        if (open) shown.close();
      });
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _download(BuildContext context, AppStore store) async {
    try {
      await store.download(store.catalog.file(file.key) ?? file, unitName: unit.name);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}

/// CAT's SIS books, in the order the unit page lists them.
const catBooks = [
  ('Operation & Maintenance Manual', AppGlyph.omm),
  ('Partsbook', AppGlyph.partsbook),
  ('System Operation', AppGlyph.systemOperation),
  ('Testing & Adjusting', AppGlyph.testing),
  ('Disassembly & Assembly', AppGlyph.disassembly),
  ('Troubleshooting', AppGlyph.troubleshooting),
  ('Schematic Diagram', AppGlyph.diagram),
];

bool isCat(Unit unit) => UnitIcon.modelCode(unit.id).startsWith('CAT');

/// One row per SIS book with its manual (null: not uploaded yet), then the
/// unit's other manuals, so none goes missing.
List<(String, ManualFile?)> catSlots(List<ManualFile> files) {
  final left = [...files];
  final rows = <(String, ManualFile?)>[];
  for (final (title, glyph) in catBooks) {
    final i = left.indexWhere((f) => docGlyph(f) == glyph);
    rows.add((title, i < 0 ? null : left.removeAt(i)));
  }
  return [...rows, for (final f in left) (f.title, f)];
}

/// The top of a unit page: how many documents it has and its picture; for
/// CAT also a link to Caterpillar's own SIS.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.unit, required this.count});

  final Unit unit;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: AppColors.navyFill, borderRadius: BorderRadius.circular(16)),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'DOKUMEN TEKNIS',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1, color: AppColors.headerMuted),
                ),
                const SizedBox(height: 6),
                Text(
                  '$count dokumen',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white),
                ),
                if (isCat(unit)) ...[
                  const SizedBox(height: 10),
                  const Text('Lihat lebih lengkap di', style: TextStyle(fontSize: 11, color: AppColors.headerMuted)),
                  const SizedBox(height: 6),
                  Material(
                    color: Colors.white.withValues(alpha: 0.14),
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => _openSis(context),
                      child: const Padding(
                        padding: EdgeInsets.fromLTRB(8, 5, 10, 5),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.language, size: 14, color: Colors.white),
                            SizedBox(width: 6),
                            Text(
                              'sis2.cat.com',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                            ),
                            SizedBox(width: 6),
                            Icon(Icons.north_east, size: 13, color: Color(0xFFF5B26B)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          UnitIcon(unitId: unit.id, width: 124, height: 76),
        ],
      ),
    );
  }

  static Future<void> _openSis(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await launchUrl(Uri.parse('https://sis2.cat.com'), mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (!ok) messenger.showSnackBar(const AppSnackBar(content: Text('Tidak bisa membuka browser')));
  }
}

/// A SIS book that is not on the server yet.
class _WaitingCard extends StatelessWidget {
  const _WaitingCard({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DashedBorder(AppColors.border),
      child: Material(
        color: AppColors.field,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _explain(context),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                DocTile(catBooks.firstWhere((b) => b.$1 == title).$2, muted: true),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.muted),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.schedule, size: 14, color: AppColors.faint),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Waiting for update from server',
                              style: TextStyle(fontSize: 12, color: AppColors.muted),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _explain(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(color: AppColors.orangeSoft, borderRadius: BorderRadius.circular(16)),
                alignment: Alignment.center,
                child: const _Spinner(size: 30, width: 3),
              ),
              const SizedBox(height: 14),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                'Waiting for update from server',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 18),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.navyFill,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Mengerti'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner({required this.size, required this.width});

  final double size;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CircularProgressIndicator(strokeWidth: width, color: AppColors.orange, backgroundColor: AppColors.border),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final outline = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)).deflate(0.75));
    for (final metric in outline.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}

/// The round 44 px button on the right of a file card.
class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.tooltip, required this.onPressed, required this.child});

  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      style: IconButton.styleFrom(
        fixedSize: const Size(44, 44),
        minimumSize: const Size(44, 44),
        shape: CircleBorder(side: BorderSide(color: AppColors.border, width: 1.5)),
      ),
      icon: child,
      onPressed: onPressed,
    );
  }
}

/// A download in progress: a ring that fills up; tapping it pauses.
class _ProgressButton extends StatelessWidget {
  const _ProgressButton({required this.fraction, required this.onPressed});

  final double fraction;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Jeda',
      style: IconButton.styleFrom(fixedSize: const Size(44, 44), minimumSize: const Size(44, 44)),
      onPressed: onPressed,
      icon: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.square(
            dimension: 40,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: fraction),
              duration: const Duration(milliseconds: 250),
              builder: (context, value, _) => CircularProgressIndicator(
                value: value,
                strokeWidth: 3,
                color: AppColors.navy,
                backgroundColor: AppColors.divider,
              ),
            ),
          ),
          Icon(Icons.pause_rounded, size: 18, color: AppColors.navy),
        ],
      ),
    );
  }
}

class _SelectableFile extends StatelessWidget {
  const _SelectableFile({
    required this.file,
    required this.enabled,
    required this.selected,
    required this.onChanged,
  });

  final ManualFile file;
  final bool enabled;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? AppColors.ink : AppColors.faint;
    return AppCard(
      color: selected ? AppColors.navySoft : null,
      onTap: enabled ? () => onChanged(!selected) : null,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Row(
        children: [
          Checkbox(value: selected, onChanged: enabled ? (v) => onChanged(v ?? false) : null),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(file.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: color)),
                Text(
                  enabled ? 'Di HP · ${formatSize(file.downloadSize)}' : 'Belum diunduh',
                  style: TextStyle(fontSize: 12, color: enabled ? AppColors.muted : color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A subfolder of the unit folder: tapping it opens its files on their own
/// page.
class _FolderCard extends StatelessWidget {
  const _FolderCard({required this.name, required this.files, required this.onTap});

  final String name;

  /// Every manual inside the folder, its own subfolders included.
  final List<ManualFile> files;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final onPhone = files.where((f) => store.isDownloaded(f.key)).length;
    final keys = {for (final f in files) f.key};
    final hasUpdate = store.unseenUpdates.any((u) => keys.contains(u.file.key));
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        children: [
          Icon(Icons.folder, size: 34, color: AppColors.orange),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                Text(
                  hasUpdate
                      ? 'Ada update manual'
                      : [
                          '${files.length} file',
                          if (onPhone > 0) '$onPhone di HP',
                        ].join(' · '),
                  style: TextStyle(
                    fontSize: 12,
                    color: hasUpdate ? AppColors.update : AppColors.muted,
                    fontWeight: hasUpdate ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: AppColors.faint),
        ],
      ),
    );
  }
}

/// The subfolders directly inside [folder], each with every manual it holds,
/// in the order their files come ([ManualFile.pageOrder], A-Z).
List<(String, List<ManualFile>)> _subfolders(List<ManualFile> files, List<String> folder) {
  final inside = <String, List<ManualFile>>{};
  for (final f in files) {
    final path = f.folder;
    if (path.length > folder.length && _startsWith(path, folder)) {
      (inside[path[folder.length]] ??= []).add(f);
    }
  }
  return [for (final e in inside.entries) (e.key, e.value)];
}

bool _startsWith(List<String> path, List<String> folder) =>
    path.length >= folder.length && _sameList(path.take(folder.length).toList(), folder);

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class _SaveToFolderIcon extends StatelessWidget {
  const _SaveToFolderIcon();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 24,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.folder_outlined, size: 24, color: AppColors.navy),
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Icon(Icons.arrow_downward_rounded, size: 12, color: AppColors.orange),
          ),
        ],
      ),
    );
  }
}
