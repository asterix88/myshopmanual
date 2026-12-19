part of '../quiz_admin_screen.dart';

// 'Buat draf kuis': the sheet that asks Nyel AI to write questions from a manual.

/// From the viewer (admins): Nyel AI drafts questions from this page. The
/// page text comes from the manual's search index on the phone.
class QuizGenerateSheet extends StatefulWidget {
  const QuizGenerateSheet({super.key, required this.file, required this.page, this.client});

  final ManualFile file;
  final int page;
  final http.Client? client;

  @override
  State<QuizGenerateSheet> createState() => _QuizGenerateSheetState();
}

class _QuizGenerateSheetState extends State<QuizGenerateSheet> {
  late final http.Client _client = widget.client ?? http.Client();
  String _topic = 'struktur';
  String _kind = 'pg';
  int _count = 3;

  /// false until the admin picks "Otomatis oleh AI"; first the sheet asks
  /// Buat manual or Otomatis oleh AI.
  bool _ai = false;
  bool _busy = false;
  String? _status;

  /// Why the last try failed, shown at the top of the sheet (a snackbar
  /// would sit behind it); [_noText] adds the Buat manual shortcut.
  String? _error;
  bool _noText = false;

  @override
  void dispose() {
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<void> _go() async {
    final store = StoreScope.read(context);
    final file = widget.file;
    setState(() {
      _busy = true;
      _error = null;
      _noText = false;
      _status = 'Membaca halaman ${widget.page}…';
    });
    try {
      if (!file.searchable) throw Exception('Dokumen hasil scan, tidak bisa melakukan pencarian pada dokumen ini');
      final indexes = await store.aiIndexes(where: (f) => f.key == file.key);
      final path = indexes[file.key];
      if (path == null) throw Exception('Indeks manual belum ada di HP. Coba lagi saat ada koneksi internet');
      final page = widget.page;
      final found = await _pageText(path, page);
      final previous = page > 1 ? await _pageText(path, page - 1) : null;
      final text = found?.text.trim() ?? '';
      if (text.length < 80) {
        _noText = true;
        throw Exception('Halaman ini hampir tanpa teks. Pilih halaman lain.');
      }
      if (!mounted) return;
      setState(() => _status = 'Nyel AI menyusun soal…');
      final result = await QuizApi(store, _client).generate(
        section: store.unitById(file.unitId)?.section ?? 'TRACK',
        unit: file.unitId,
        topic: _topic,
        manualId: file.key,
        page: page,
        text: text,
        count: _count,
        kind: _kind,
        chapter: found?.section,
        before: previous == null ? null : quizContextBefore(previous.text),
      );
      if ((result.pictures.isNotEmpty || result.references.isNotEmpty) && mounted) {
        setState(() => _status = 'Membuat gambar soal…');
        try {
          await sendQuizPicture(store, QuizApi(store, _client), file, page, {
            for (final id in result.pictures) id: (drawn) => QuizEdit.auto(drawn, result.callouts[id]),
            for (final id in result.references) id: QuizEdit.reference,
          });
        } on Object {
          // Made again when the question is approved.
        }
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context);
      navigator.pop();
      messenger.showSnackBar(AppSnackBar(
        content: Text(result.saved == 0
            ? 'Tidak ada soal yang layak dari halaman ini'
            : '${result.saved} draf soal dibuat${result.dropped > 0 ? ', ${result.dropped} dibuang kurator' : ''}'),
        // Draf opens over the viewer, so back returns to this page.
        action: result.saved == 0 ? null : quizAdminAction(navigator, 'draf', client: widget.client),
        duration: result.saved == 0 ? const Duration(milliseconds: 1500) : const Duration(seconds: 6),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = null;
        _error = errorText(e);
      });
    }
  }

  void _write() {
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => QuizWriteScreen(file: widget.file, page: widget.page, client: widget.client),
    ));
  }

  /// The question types on the sheet, in the order of the approved design
  /// (mockup Kuis Kartu v4): one row of icon tiles.
  static const _kinds = [
    (kind: 'pg', label: 'Pilihan ganda', glyph: AppGlyph.typePg),
    (kind: 'bs', label: 'Benar/Salah', glyph: AppGlyph.typeBs),
    (kind: 'gambar', label: 'Gambar', glyph: AppGlyph.typeGambar),
    (kind: 'kartu', label: 'Kartu', glyph: AppGlyph.typeKartu),
    (kind: 'campur', label: 'Campur', glyph: AppGlyph.typeCampur),
  ];

  /// The first step: Buat manual (the admin writes it) or Otomatis oleh AI.
  Widget _chooser(BuildContext context) {
    Widget option(AppGlyph glyph, String title, String subtitle, VoidCallback onTap) => Material(
          color: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: AppColors.border),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: AppColors.navySoft, borderRadius: BorderRadius.circular(12)),
                    child: AppIcon(glyph, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        Text(subtitle, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: AppColors.muted),
                ],
              ),
            ),
          ),
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(title: 'Buat soal quiz', subtitle: '${widget.file.title} · hal. ${widget.page}'),
            const SizedBox(height: 16),
            option(AppGlyph.pencil, 'Buat manual', 'Tulis soal dan kunci jawaban sendiri', _write),
            const SizedBox(height: 10),
            option(AppGlyph.nyel, 'Otomatis oleh AI', 'Nyel AI membuat 1–5 soal dari halaman ini', () {
              setState(() => _ai = true);
            }),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ai) return _chooser(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(title: 'Buat soal quiz', subtitle: '${widget.file.title} · hal. ${widget.page}'),
            if (_error case final error?) ...[
              const SizedBox(height: 10),
              _SheetError(message: error, onWrite: _noText ? _write : null),
            ],
            const SizedBox(height: 16),
            const _SheetLabel('Jenis soal'),
            Row(children: [
              for (final (i, k) in _kinds.indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: QuizKindTile(
                    label: k.label,
                    glyph: k.glyph,
                    isNew: k.kind == 'kartu',
                    selected: _kind == k.kind,
                    onTap: _busy ? null : () => setState(() => _kind = k.kind),
                  ),
                ),
              ],
            ]),
            if (_kindHint case final hint?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(hint, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ),
            const SizedBox(height: 16),
            const _SheetLabel('Topik'),
            DropdownButtonFormField<String>(
              initialValue: _topic,
              isDense: true,
              icon: Icon(Icons.expand_more, color: AppColors.muted),
              style: TextStyle(fontSize: 13, color: AppColors.ink, fontFamily: 'Poppins'),
              decoration: InputDecoration(
                filled: true,
                fillColor: AppColors.surface,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppColors.border)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppColors.navy)),
              ),
              items: [for (final t in quizTopics.entries) DropdownMenuItem(value: t.key, child: Text(t.value))],
              onChanged: _busy ? null : (v) => setState(() => _topic = v ?? _topic),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text('Jumlah', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.inkSoft)),
                const Spacer(),
                _CountPicker(
                  counts: const [1, 3, 5],
                  value: _count,
                  onChanged: _busy ? null : (n) => setState(() => _count = n),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: _busy ? null : _go,
                child: _busy
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                          const SizedBox(width: 10),
                          Text(_status ?? ''),
                        ],
                      )
                    : Text('Buat $_count ${_kind == 'kartu' ? 'kartu' : 'soal'}'),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Dicek kurator, terbit setelah admin setuju',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  /// One line under the types, for the ones that work differently.
  String? get _kindHint => switch (_kind) {
        'gambar' => 'Mekanik melihat gambar bernomor, tanpa keterangan',
        'kartu' => 'Mekanik menjawab sendiri, lalu melihat halaman ini',
        _ => null,
      };
}

/// Title and the page the questions come from, with a small page icon.
class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppColors.border),
          ),
          child: const Center(child: AppIcon(AppGlyph.shopManual, size: 20)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              Text(subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ],
          ),
        ),
      ],
    );
  }
}

class _SheetLabel extends StatelessWidget {
  const _SheetLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.inkSoft)),
      );
}

/// One question type: its icon over its name; [isNew] adds a "BARU" badge.
class QuizKindTile extends StatelessWidget {
  const QuizKindTile({super.key, required this.label, required this.glyph, required this.selected, required this.onTap, this.isNew = false});

  final String label;
  final AppGlyph glyph;
  final bool selected;
  final bool isNew;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tile = Material(
      color: selected ? AppColors.navySoft : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? AppColors.navy : AppColors.border, width: selected ? 1.5 : 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 68,
          // Full width also inside the Stack that holds the BARU badge.
          width: double.infinity,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(glyph, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.2,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? AppColors.navy : AppColors.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      child: !isNew
          ? tile
          : Stack(
              clipBehavior: Clip.none,
              children: [
                tile,
                Positioned(
                  top: -7,
                  right: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(color: AppColors.orange, borderRadius: BorderRadius.circular(999)),
                    child: const Text('BARU',
                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                ),
              ],
            ),
    );
  }
}

/// A small segmented row of numbers (1 / 3 / 5).
class _CountPicker extends StatelessWidget {
  const _CountPicker({required this.counts, required this.value, required this.onChanged});

  final List<int> counts;
  final int value;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, n) in counts.indexed)
            Semantics(
              selected: n == value,
              button: true,
              child: InkWell(
                onTap: onChanged == null ? null : () => onChanged!(n),
                child: Container(
                  width: 48,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: n == value ? AppColors.navy : null,
                    border: i == 0 ? null : Border(left: BorderSide(color: AppColors.border)),
                  ),
                  child: Text(
                    '$n',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: n == value ? FontWeight.w600 : FontWeight.w400,
                      color: n == value ? Colors.white : AppColors.ink,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Reads one page's text in the background. A top-level function, so the
/// isolate gets only the path and page number and never the screen's state
/// (a closure inside the State drags the widget tree along, which an isolate
/// refuses).
Future<({String text, String? section})?> _pageText(String path, int page) =>
    runInBackground(() => pageTextSync(path, page), files: [path]);

/// A failed try, at the top of the Buat soal sheet.
class _SheetError extends StatelessWidget {
  const _SheetError({required this.message, this.onWrite});

  final String message;
  final VoidCallback? onWrite;

  @override
  Widget build(BuildContext context) {
    final danger = AppColors.danger;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: danger.withValues(alpha: 0.08),
        border: Border.all(color: danger.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: danger),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message, style: TextStyle(fontSize: 13, color: danger)),
                if (onWrite != null)
                  TextButton(
                    onPressed: onWrite,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.padded,
                      foregroundColor: AppColors.navy,
                      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    child: const Text('Buat manual'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
