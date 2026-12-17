
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../models.dart';
import '../platform/runtime.dart';
import '../quiz.dart';
import '../search.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import 'quiz_admin_screen.dart' show QuizKindTile, QuizSegments;
import 'quiz_screen.dart';
import 'shell.dart';

/// "Buat draf kuis": Nyel AI makes drafts from a whole manual, or from the
/// chapters or pages the admin chose. The phone sends the table of contents,
/// Nyel AI picks pages, the phone sends those pages' text from its search
/// index, and the server does the rest (writing, the curator, checking
/// numbers) while the app may be closed.
class QuizJobScreen extends StatefulWidget {
  const QuizJobScreen({super.key, this.client});

  final http.Client? client;

  @override
  State<QuizJobScreen> createState() => _QuizJobScreenState();
}

/// Where the questions come from.
enum _Source { semua, bab, halaman }

class _QuizJobScreenState extends State<QuizJobScreen> {
  late final http.Client _client = widget.client ?? http.Client();
  String? _unit;
  String? _fileKey;
  int _count = 30;
  String _type = 'campuran';
  List<String> _topics = const [];
  _Source _source = _Source.semua;
  bool _busy = false;
  String? _status;

  /// Pilih bab: the table of contents of [_tocFile] and the chosen entries.
  List<TocEntry> _toc = const [];
  String? _tocFile;
  Set<int> _chapters = {};

  final _from = TextEditingController();
  final _to = TextEditingController();

  static const _counts = [10, 20, 30, 50];

  QuizMix get _mix => quizJobTypes.firstWhere((t) => t.key == _type).mix;

  @override
  void dispose() {
    if (widget.client == null) _client.close();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  /// Manuals Nyel AI can read: text (not scanned), and not partsbooks.
  List<ManualFile> _files(Unit unit) => [
    for (final f in StoreScope.read(context).filesOf(unit))
      if (f.searchable && f.type != DocType.partsbook) f,
  ];

  Future<String> _indexPath(ManualFile file) async {
    final indexes = await StoreScope.read(context).aiIndexes(where: (f) => f.key == file.key);
    final path = indexes[file.key];
    if (path == null) throw Exception('Indeks manual ini belum ada di HP. Coba lagi saat ada koneksi internet');
    return path;
  }

  /// The page ranges of the chosen chapters: from a bookmark to the page
  /// before the next one of the same or a higher level.
  List<(int, int)> _chapterRanges(int pages) => [
    for (final i in _chapters.toList()..sort()) (_toc[i].page, _chapterEnd(_toc, i, pages)),
  ];

  /// The pages the admin chose, or an error to show.
  (List<(int, int)>, String?) _ranges(ManualFile file) {
    switch (_source) {
      case _Source.semua:
        return (const [], null);
      case _Source.bab:
        if (_chapters.isEmpty) return (const [], 'Pilih minimal satu bab');
        return (_chapterRanges(file.pages), null);
      case _Source.halaman:
        final a = int.tryParse(_from.text.trim());
        final b = int.tryParse(_to.text.trim());
        if (a == null || b == null || a < 1 || b < a || b > file.pages) {
          return (const [], 'Isi halaman 1 sampai ${file.pages}');
        }
        return ([(a, b)], null);
    }
  }

  Future<void> _start() async {
    final store = StoreScope.read(context);
    final file = _fileKey == null ? null : store.fileByKey(_fileKey!);
    if (file == null) return;
    final (ranges, problem) = _ranges(file);
    if (problem != null) {
      showError(context, Exception(problem));
      return;
    }
    bool inside(int page) => ranges.isEmpty || ranges.any((r) => page >= r.$1 && page <= r.$2);
    final api = QuizApi(store, _client);
    setState(() {
      _busy = true;
      _status = 'Membaca daftar isi…';
    });
    try {
      final path = await _indexPath(file);
      final toc = [
        for (final t in await loadTocInBackground(path))
          if (inside(t.page)) t,
      ];
      // Few or no bookmarks (training slides, a short range): the title line
      // of each page stands in for the table of contents.
      final lines = toc.length >= 3
          ? [for (final t in toc) '${t.page}\t${'  ' * (t.level.clamp(0, 6))}${t.title}'].join('\n')
          : [
              for (final h in await _headings(path))
                if (inside(h.page)) '${h.page}\t${h.title}',
            ].join('\n');
      if (lines.trim().isEmpty) throw Exception('Teks file ini tidak terbaca (mungkin hasil scan)');

      if (!mounted) return;
      setState(() => _status = 'Nyel AI memilih halaman…');
      final pages = await api.plan(
        unit: file.unitId,
        topics: _topics,
        toc: lines,
        pages: file.pages,
        count: _count,
        mix: _mix,
        ranges: ranges,
      );

      if (!mounted) return;
      setState(() => _status = 'Mengambil teks ${pages.length} halaman…');
      final texts = await _pageTexts(path, {for (final p in pages) ...[p.page, if (p.page > 1) p.page - 1]}.toList());
      final withText = [
        for (final p in pages)
          if ((texts[p.page]?.text ?? '').trim().length >= 80)
            {
              'page': p.page,
              'kind': p.kind,
              'topic': p.topic,
              'text': texts[p.page]!.text,
              // Where the page sits: its bookmark and the end of the page before.
              'chapter': ?texts[p.page]!.section,
              if ((texts[p.page - 1]?.text ?? '').isNotEmpty) 'before': quizContextBefore(texts[p.page - 1]!.text),
            },
      ];
      if (withText.isEmpty) throw Exception('Halaman yang dipilih tidak punya teks (mungkin hasil scan)');

      if (!mounted) return;
      setState(() => _status = 'Mengirim ke server…');
      await api.startJob(
        section: store.unitById(file.unitId)?.section ?? 'TRACK',
        unit: file.unitId,
        manualId: file.key,
        title: file.title,
        topics: _topics,
        count: _count,
        mix: _mix,
        pages: withText,
      );
      QuizApi.changed.value++;
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(const AppSnackBar(content: Text('Sedang membuat draf…')));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = null;
      });
      showError(context, e);
    }
  }

  /// Pilih bab: the bookmarks of the chosen file, with checkboxes.
  Future<void> _chooseChapters(ManualFile file) async {
    if (_tocFile != file.key) {
      try {
        final toc = await loadTocInBackground(await _indexPath(file));
        if (!mounted) return;
        if (toc.isEmpty) throw Exception('File ini tidak punya daftar isi. Pakai pilihan Halaman');
        setState(() {
          _toc = toc;
          _tocFile = file.key;
          _chapters = {};
        });
      } catch (e) {
        if (mounted) showError(context, e);
        return;
      }
    }
    if (!mounted) return;
    final picked = await showModalBottomSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ChapterSheet(toc: _toc, selected: _chapters, title: file.title),
    );
    if (picked != null) setState(() => _chapters = picked);
  }

  Future<void> _chooseTopics() async {
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _TopicSheet(selected: _topics),
    );
    if (picked != null) setState(() => _topics = picked);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final units = [
      for (final u in store.units)
        if (_files(u).isNotEmpty) u,
    ];
    final unit = units.where((u) => u.id == _unit).firstOrNull;
    final files = unit == null ? const <ManualFile>[] : _files(unit);
    final file = files.where((f) => f.key == _fileKey).firstOrNull;
    final split = _mix.split(_count);
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const QuizBar(title: 'Buat draf kuis'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<String>(
            initialValue: unit?.id,
            decoration: const InputDecoration(labelText: 'Unit'),
            items: [for (final u in units) DropdownMenuItem(value: u.id, child: Text(u.name))],
            onChanged: _busy
                ? null
                : (v) => setState(() {
                    _unit = v;
                    final list = v == null ? const <ManualFile>[] : _files(units.firstWhere((u) => u.id == v));
                    _fileKey =
                        list.where((f) => f.type == DocType.shopManual).firstOrNull?.key ?? list.firstOrNull?.key;
                    _chapters = {};
                  }),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey(_unit),
            initialValue: file?.key,
            isExpanded: true,
            decoration: InputDecoration(labelText: 'File', helperText: file == null ? null : '${file.pages} halaman'),
            items: [
              for (final f in files)
                DropdownMenuItem(
                  value: f.key,
                  child: Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _busy
                ? null
                : (v) => setState(() {
                    _fileKey = v;
                    _chapters = {};
                  }),
          ),
          const SizedBox(height: 20),
          const SectionLabel('Sumber soal'),
          QuizSegments(
            labels: const ['Semua isi', 'Pilih bab', 'Halaman'],
            selected: _source.index,
            onChanged: _busy ? null : (i) => setState(() => _source = _Source.values[i]),
          ),
          if (_source == _Source.bab) ...[
            const SizedBox(height: 10),
            _FieldBox(
              onTap: _busy || file == null ? null : () => _chooseChapters(file),
              trailing: Text(
                _chapters.isEmpty ? 'Pilih' : 'Ubah',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.navy),
              ),
              child: _chapters.isEmpty || _tocFile != file?.key
                  ? Text(
                      file == null ? 'Pilih file dulu' : 'Belum ada bab dipilih',
                      style: TextStyle(fontSize: 13, color: AppColors.muted),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_chapters.length} bab dipilih',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 6),
                        _Chips([for (final i in _chapters.toList()..sort()) _toc[i].title.trim()]),
                      ],
                    ),
            ),
          ],
          if (_source == _Source.halaman) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _pageField(_from, 'Dari')),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text('–', style: TextStyle(color: AppColors.muted)),
                ),
                Expanded(child: _pageField(_to, 'Sampai')),
              ],
            ),
          ],
          const SizedBox(height: 20),
          const SectionLabel('Jumlah soal'),
          QuizSegments(
            labels: [for (final n in _counts) '$n'],
            selected: _counts.indexOf(_count),
            onChanged: _busy ? null : (i) => setState(() => _count = _counts[i]),
          ),
          const SizedBox(height: 20),
          const SectionLabel('Tipe soal'),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.45,
            children: [
              for (final t in quizJobTypes)
                QuizKindTile(
                  label: t.label,
                  glyph: _typeGlyph(t.key),
                  selected: _type == t.key,
                  onTap: _busy ? null : () => setState(() => _type = t.key),
                ),
            ],
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 8,
                    child: Row(
                      children: [
                        for (final (n, color) in [
                          (split.pg, AppColors.navy),
                          (split.bs, AppColors.orange),
                          (split.gambar, AppColors.green),
                          (split.kartu, AppColors.inkSoft),
                        ])
                          if (n > 0)
                            Expanded(
                              flex: n,
                              child: ColoredBox(color: color),
                            ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  [
                    if (split.pg > 0) 'Pilihan ganda ${split.pg}',
                    if (split.bs > 0) 'Benar/Salah ${split.bs}',
                    if (split.gambar > 0) 'Gambar ${split.gambar}',
                    if (split.kartu > 0) 'Kartu ${split.kartu}',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const SectionLabel('Topik'),
          _FieldBox(
            onTap: _busy ? null : _chooseTopics,
            trailing: Icon(Icons.expand_more, color: AppColors.muted),
            child: _topics.isEmpty
                ? const Text('Semua topik', style: TextStyle(fontSize: 13))
                : _Chips([for (final t in _topics) quizTopics[t] ?? t]),
          ),
          const SizedBox(height: 20),
          Text(
            '5–10 menit di server, aplikasi boleh ditutup. Hasil masuk ke tab Draf',
            style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.muted),
          ),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + bottom),
        child: SizedBox(
          height: 48,
          child: FilledButton(
            onPressed: _busy || file == null ? null : _start,
            child: _busy
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                      Flexible(child: Text(_status ?? '', overflow: TextOverflow.ellipsis)),
                    ],
                  )
                : Text(file == null ? 'Pilih unit dan file' : 'Mulai buat draf'),
          ),
        ),
      ),
    );
  }

  Widget _pageField(TextEditingController c, String label) => TextField(
    controller: c,
    enabled: !_busy,
    keyboardType: TextInputType.number,
    decoration: InputDecoration(labelText: label),
  );
}

AppGlyph _typeGlyph(String key) => switch (key) {
  'gambar' => AppGlyph.typeGambar,
  'tanpa' => AppGlyph.typePg,
  'bs' => AppGlyph.typeBs,
  'kartu' => AppGlyph.typeKartu,
  _ => AppGlyph.typeCampur,
};

/// The last page of bookmark [i]: the page before the next bookmark of the
/// same or a higher level, or the end of the manual.
int _chapterEnd(List<TocEntry> toc, int i, int pages) {
  for (var j = i + 1; j < toc.length; j++) {
    if (toc[j].level <= toc[i].level) return (toc[j].page - 1).clamp(toc[i].page, pages);
  }
  return pages;
}

/// A white box like a text field, opening a sheet when tapped.
class _FieldBox extends StatelessWidget {
  const _FieldBox({required this.child, required this.trailing, required this.onTap});

  final Widget child;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: AppColors.border),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(child: child),
              const SizedBox(width: 8),
              trailing,
            ],
          ),
        ),
      ),
    ),
  );
}

class _Chips extends StatelessWidget {
  const _Chips(this.labels);

  final List<String> labels;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final l in labels)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: AppColors.navySoft, borderRadius: BorderRadius.circular(8)),
          child: Text(
            l,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.navy),
          ),
        ),
    ],
  );
}

/// Pilih bab: the top bookmarks with checkboxes; the arrow shows the
/// sub-chapters. A half box = some sub-chapters chosen.
class _ChapterSheet extends StatefulWidget {
  const _ChapterSheet({required this.toc, required this.selected, required this.title});

  final List<TocEntry> toc;
  final Set<int> selected;
  final String title;

  @override
  State<_ChapterSheet> createState() => _ChapterSheetState();
}

class _ChapterSheetState extends State<_ChapterSheet> {
  late final Set<int> _picked = {...widget.selected};
  final _open = <int>{};

  late final int _top = widget.toc.map((t) => t.level).reduce((a, b) => a < b ? a : b);

  /// Top bookmarks, each with its sub-chapters (one level down).
  late final List<(int, List<int>)> _tree = () {
    final out = <(int, List<int>)>[];
    for (final (i, t) in widget.toc.indexed) {
      if (t.level == _top) {
        out.add((i, []));
      } else if (t.level == _top + 1 && out.isNotEmpty) {
        out.last.$2.add(i);
      }
    }
    return out;
  }();

  bool? _state(int parent, List<int> kids) {
    if (_picked.contains(parent)) return true;
    final n = kids.where(_picked.contains).length;
    return n == 0 ? false : null;
  }

  void _toggleParent(int parent, List<int> kids) => setState(() {
    final on = _state(parent, kids) == true;
    _picked.removeAll(kids);
    if (on) {
      _picked.remove(parent);
    } else {
      _picked.add(parent);
    }
  });

  void _toggleChild(int parent, List<int> kids, int kid) => setState(() {
    if (_picked.remove(parent)) {
      _picked.addAll(kids.where((k) => k != kid));
    } else if (!_picked.remove(kid)) {
      _picked.add(kid);
    }
    if (kids.every(_picked.contains)) {
      _picked.removeAll(kids);
      _picked.add(parent);
    }
  });

  @override
  Widget build(BuildContext context) {
    Widget row(int i, bool? value, VoidCallback onTap, {bool sub = false, Widget? trailing}) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.only(left: sub ? 32 : 0),
        child: Row(
          children: [
            Checkbox(value: value, tristate: true, onChanged: (_) => onTap()),
            Expanded(
              child: Text(
                widget.toc[i].title.trim(),
                style: TextStyle(fontSize: 13, fontWeight: !sub && value != false ? FontWeight.w500 : FontWeight.w400),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
    final chosen = _picked.length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Pilih bab', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            Text(
              'Dari daftar isi ${widget.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  for (final (parent, kids) in _tree) ...[
                    row(
                      parent,
                      _state(parent, kids),
                      () => _toggleParent(parent, kids),
                      trailing: kids.isEmpty
                          ? null
                          : IconButton(
                              tooltip: _open.contains(parent) ? 'Tutup sub-bab' : 'Lihat sub-bab',
                              onPressed: () =>
                                  setState(() => _open.contains(parent) ? _open.remove(parent) : _open.add(parent)),
                              icon: Icon(
                                _open.contains(parent) ? Icons.expand_less : Icons.expand_more,
                                color: AppColors.muted,
                              ),
                            ),
                    ),
                    if (_open.contains(parent))
                      for (final kid in kids)
                        row(
                          kid,
                          _picked.contains(parent) || _picked.contains(kid),
                          () => _toggleChild(parent, kids, kid),
                          sub: true,
                        ),
                    Divider(height: 1, color: AppColors.line),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: chosen == 0 ? null : () => Navigator.pop(context, _picked),
                child: Text(chosen == 0 ? 'Pilih bab' : 'Pakai $chosen bab'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Topik: several topics; none = all.
class _TopicSheet extends StatefulWidget {
  const _TopicSheet({required this.selected});

  final List<String> selected;

  @override
  State<_TopicSheet> createState() => _TopicSheetState();
}

class _TopicSheetState extends State<_TopicSheet> {
  late final Set<String> _picked = {...widget.selected};

  @override
  Widget build(BuildContext context) {
    final all = _picked.length == quizTopics.length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Topik', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                ),
                TextButton(
                  onPressed: () => setState(() => all ? _picked.clear() : _picked.addAll(quizTopics.keys)),
                  child: Text(all ? 'Hapus semua' : 'Pilih semua'),
                ),
              ],
            ),
            Text('Boleh lebih dari satu', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 4),
            for (final e in quizTopics.entries)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                value: _picked.contains(e.key),
                title: Text(e.value, style: const TextStyle(fontSize: 13)),
                onChanged: (v) => setState(() => v == true ? _picked.add(e.key) : _picked.remove(e.key)),
              ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton(
                // Keep the order of quizTopics.
                onPressed: () => Navigator.pop(
                  context,
                  all
                      ? const <String>[]
                      : [
                          for (final k in quizTopics.keys)
                            if (_picked.contains(k)) k,
                        ],
                ),
                child: Text(_picked.isEmpty || all ? 'Pakai semua topik' : 'Pakai ${_picked.length} topik'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Title lines of every page, read on another isolate (top-level, see below).
Future<List<({int page, String title})>> _headings(String path) => runInBackground(() => pageHeadingsSync(path), files: [path]);

/// Text of several pages, read on another isolate. Top-level on purpose: a
/// closure made inside a State carries the widget tree, which an isolate
/// refuses.
Future<Map<int, ({String text, String? section})>> _pageTexts(String path, List<int> pages) => runInBackground(
      () => {for (final p in pages) p: pageTextSync(path, p) ?? (text: '', section: null)},
      files: [path],
    );
