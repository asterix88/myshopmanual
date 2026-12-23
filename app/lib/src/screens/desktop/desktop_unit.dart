import 'package:flutter/material.dart';

import '../../models.dart';
import '../../platform/browser_download.dart';
import '../../public_downloads.dart';
import '../../store.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/common.dart';
import '../../widgets/doc_preview.dart';
import '../../widgets/unit_icon.dart';
import '../home_menu.dart';
import '../home_screen.dart';
import '../shell.dart';
import '../unit_screen.dart' show isCat;
import '../viewer_screen.dart';
import 'layout.dart';
import 'web_address.dart';

/// A unit's page, at `/unit/<unit>` on the web version.
Route<void> desktopUnitRoute(String unitId) => MaterialPageRoute(
  settings: RouteSettings(name: webPath(['unit', unitId])),
  builder: (_) => DesktopUnitScreen(unitId: unitId),
);

/// A unit on a wide screen: its documents as one table (type, pages, size,
/// date), filtered by type or by a word of the title.
class DesktopUnitScreen extends StatefulWidget {
  const DesktopUnitScreen({super.key, required this.unitId});

  final String unitId;

  @override
  State<DesktopUnitScreen> createState() => _DesktopUnitScreenState();
}

class _DesktopUnitScreenState extends State<DesktopUnitScreen> {
  DocType? _type;
  String _filter = '';
  int? _hover;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final unit = store.unitById(widget.unitId);
    if (unit == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.folder_off_outlined, title: 'Unit ini tidak ada di server'),
      );
    }
    final files = store.filesOf(unit);
    final counts = <DocType, int>{};
    for (final f in files) {
      counts[f.type] = (counts[f.type] ?? 0) + 1;
    }
    final words = _filter.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final shown = [
      for (final f in files)
        if ((_type == null || f.type == _type) &&
            words.every((w) => '${f.title} ${f.group}'.toLowerCase().contains(w)))
          f,
    ];
    return Scaffold(
      body: Column(
        children: [
          _Bar(unit: unit),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                _Header(unit: unit, count: files.length),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _Chip(
                            label: 'Semua ${files.length}',
                            selected: _type == null,
                            onTap: () => setState(() => _type = null),
                          ),
                          for (final type in DocType.values)
                            if (counts[type] case final n?)
                              _Chip(
                                label: '${type.label} $n',
                                selected: _type == type,
                                onTap: () => setState(() => _type = type),
                              ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 260,
                      height: 40,
                      child: TextField(
                        key: const Key('unit-filter'),
                        onChanged: (text) => setState(() => _filter = text),
                        style: TextStyle(fontSize: 13, color: AppColors.ink),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: AppColors.surface,
                          hintText: 'Saring nama dokumen',
                          hintStyle: TextStyle(fontSize: 13, color: AppColors.faint),
                          prefixIcon: Padding(
                            padding: const EdgeInsets.all(10),
                            child: AppIcon(AppGlyph.search, size: 18, color: AppColors.muted),
                          ),
                          contentPadding: EdgeInsets.zero,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: AppColors.line),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: AppColors.line),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    children: [
                      const _HeadRow(),
                      if (shown.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text('Tidak ada dokumen', style: TextStyle(fontSize: 13, color: AppColors.muted)),
                        ),
                      for (final (i, f) in shown.indexed)
                        MouseRegion(
                          onEnter: (_) => setState(() => _hover = i),
                          onExit: (_) => setState(() => _hover = null),
                          child: _DocRow(
                            file: f,
                            store: store,
                            hover: _hover == i,
                            last: i == shown.length - 1,
                            canSave: !isCat(unit),
                          ),
                        ),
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

class _Bar extends StatelessWidget {
  const _Bar({required this.unit});

  final Unit unit;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Kembali',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back),
          ),
          const SizedBox(width: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: 'Home / ${titleCase(unit.machine.label)} / '),
                TextSpan(
                  text: unit.name,
                  style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
              ],
            ),
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          const Spacer(),
          HomeMenu(iconColor: AppColors.ink),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.unit, required this.count});

  final Unit unit;
  final int count;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.read(context);
    void open(DesktopTab tab) {
      store.pickUnit(unit.id);
      DesktopNav.maybeOf(context)?.select(tab);
    }

    return AppCard(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Row(
        children: [
          Container(
            width: 168,
            height: 104,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppColors.field, borderRadius: BorderRadius.circular(12)),
            child: UnitIcon(unitId: unit.id, width: 152, height: 88),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  unit.machine.label.toUpperCase(),
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.muted),
                ),
                Text(unit.name, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.ink)),
                Text('$count dokumen', style: TextStyle(fontSize: 13, color: AppColors.muted)),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => open(DesktopTab.specs),
            style: _outlined,
            icon: const AppIcon(AppGlyph.standar, size: 18),
            label: const Text('Standar'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () => open(DesktopTab.service),
            style: _outlined,
            icon: const AppIcon(AppGlyph.servis, size: 18),
            label: const Text('Servis'),
          ),
        ],
      ),
    );
  }

  static final _outlined = OutlinedButton.styleFrom(
    minimumSize: const Size(0, 40),
    side: BorderSide(color: AppColors.border),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.navyFill : AppColors.surface,
      shape: StadiumBorder(side: BorderSide(color: selected ? AppColors.navyFill : AppColors.line)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? Colors.white : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }
}

/// Column widths of the table, shared by the head row and the rows.
const _flex = [6, 2, 1, 1, 2];
const _actionWidth = 132.0;

class _HeadRow extends StatelessWidget {
  const _HeadRow();

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.muted);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
      child: Row(
        children: [
          for (final (i, label) in const ['DOKUMEN', 'JENIS', 'HALAMAN', 'UKURAN', 'DIPERBARUI'].indexed)
            Expanded(flex: _flex[i], child: Text(label, style: style)),
          const SizedBox(width: _actionWidth),
        ],
      ),
    );
  }
}

class _DocRow extends StatelessWidget {
  const _DocRow({
    required this.file,
    required this.store,
    required this.hover,
    required this.last,
    required this.canSave,
  });

  final ManualFile file;
  final AppStore store;
  final bool hover;
  final bool last;

  /// Whether the PDF may be saved; CAT's SIS books stay inside the app.
  final bool canSave;

  @override
  Widget build(BuildContext context) {
    final note = [if (file.locked) 'Password', if (file.folder.isNotEmpty) file.folder.join(' / ')].join(' · ');
    final cell = TextStyle(fontSize: 13, color: AppColors.inkSoft);
    return Material(
      color: hover ? AppColors.background : Colors.transparent,
      borderRadius: last ? const BorderRadius.vertical(bottom: Radius.circular(16)) : null,
      child: InkWell(
        key: Key('doc-${file.key}'),
        onTap: () => openViewer(context, file),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            border: last ? null : Border(bottom: BorderSide(color: AppColors.divider)),
          ),
          child: Row(
            children: [
              Expanded(
                flex: _flex[0],
                child: Row(
                  children: [
                    DocPreview(
                      path: store.readyThumbPath(store.catalog.file(file.key) ?? file),
                      glyph: docGlyph(file),
                      size: 44,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            file.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
                          ),
                          if (note.isNotEmpty)
                            Text(
                              note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: AppColors.muted),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
              Expanded(
                flex: _flex[1],
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    decoration: BoxDecoration(color: AppColors.navySoft, borderRadius: BorderRadius.circular(999)),
                    child: Text(
                      file.type.label,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.navy),
                    ),
                  ),
                ),
              ),
              Expanded(flex: _flex[2], child: Text(file.pages == 0 ? '-' : '${file.pages}', style: cell)),
              Expanded(flex: _flex[3], child: Text(formatSize(file.pdf.size), style: cell)),
              Expanded(
                flex: _flex[4],
                child: Text(file.updatedAt == null ? '-' : shortDate(file.updatedAt!.toLocal()), style: cell),
              ),
              SizedBox(
                width: _actionWidth,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (canSave) _SaveButton(file: file, store: store),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 72,
                      child: hover
                          ? FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(72, 36),
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              onPressed: () => openViewer(context, file),
                              child: const Text('Buka'),
                            )
                          : Align(
                              alignment: Alignment.centerRight,
                              child: Icon(Icons.chevron_right, color: AppColors.faint),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaveButton extends StatefulWidget {
  const _SaveButton({required this.file, required this.store});

  final ManualFile file;
  final AppStore store;

  @override
  State<_SaveButton> createState() => _SaveButtonState();
}

class _SaveButtonState extends State<_SaveButton> {
  /// Share received, while saving.
  double? _progress;

  Future<void> _save() async {
    final file = widget.file;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _progress = 0);
    try {
      await saveToBrowser(
        widget.store.pdfUri(file),
        headers: widget.store.sessionHeaders,
        fileName: PublicDownloads.fileName(file.title),
        onProgress: (got) {
          if (mounted) setState(() => _progress = got / file.pdf.size);
        },
      );
    } on Object catch (e) {
      debugPrint('save ${file.key} failed: $e');
      messenger.showSnackBar(const AppSnackBar(content: Text('Gagal mengunduh. Coba lagi')));
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    if (progress != null) {
      return Tooltip(
        message: 'Mengunduh ${(progress * 100).round()}%',
        child: SizedBox.square(
          dimension: 36,
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: CircularProgressIndicator(value: progress, strokeWidth: 2.5, color: AppColors.navy),
          ),
        ),
      );
    }
    return IconButton(
      key: Key('save-${widget.file.key}'),
      tooltip: 'Unduh PDF',
      onPressed: _save,
      icon: Icon(Icons.download_rounded, size: 22, color: AppColors.navy),
    );
  }
}
