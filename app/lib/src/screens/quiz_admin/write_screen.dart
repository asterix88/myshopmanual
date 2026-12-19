part of '../quiz_admin_screen.dart';

// "Buat manual": an admin writes a question about the page open in the viewer.

class QuizWriteScreen extends StatefulWidget {
  const QuizWriteScreen({super.key, required this.file, required this.page, this.client});

  final ManualFile file;
  final int page;
  final http.Client? client;

  @override
  State<QuizWriteScreen> createState() => _QuizWriteScreenState();
}

class _QuizWriteScreenState extends State<QuizWriteScreen> {
  late final http.Client _client = widget.client ?? http.Client();
  final _prompt = TextEditingController();
  final _explain = TextEditingController();
  final _choices = [for (var i = 0; i < 4; i++) TextEditingController()];
  String _type = 'pg';
  String _topic = 'struktur';
  int _answer = 0;
  /// The picture made with Tambah gambar, sent after the question is saved.
  QuizPictureDraft? _picture;
  bool _busy = false;

  static const _types = [('pg', 'Pilihan ganda'), ('bs', 'Benar/Salah'), ('kartu', 'Kartu')];

  @override
  void dispose() {
    if (widget.client == null) _client.close();
    _prompt.dispose();
    _explain.dispose();
    for (final c in _choices) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _filled => [
    for (final c in _choices)
      if (c.text.trim().isNotEmpty) c.text.trim(),
  ];

  /// What is still missing, or null when the question can be saved.
  String? get _problem {
    if (_prompt.text.trim().isEmpty) return 'Pertanyaan belum diisi';
    if (_type == 'pg') {
      if (_filled.length < 2) return 'Isi minimal 2 pilihan';
      if (_choices[_answer].text.trim().isEmpty) return 'Pilihan kunci jawaban masih kosong';
    }
    if (_explain.text.trim().isEmpty) return _type == 'kartu' ? 'Poin kunci belum diisi' : 'Penjelasan belum diisi';
    return null;
  }

  Map<String, dynamic> _question(AppStore store) {
    final file = widget.file;
    // Empty choices are left out; the key follows its choice.
    final key = _choices[_answer].text.trim();
    final choices = switch (_type) {
      'bs' => const ['Benar', 'Salah'],
      'kartu' => const <String>[],
      _ => _filled,
    };
    return {
      'section': store.unitById(file.unitId)?.section ?? 'TRACK',
      'unit': file.unitId,
      'topic': _topic,
      'type': _type,
      'prompt': _prompt.text.trim(),
      'choices': choices,
      'answer': switch (_type) {
        'bs' => _answer.clamp(0, 1),
        'kartu' => -1,
        _ => choices.indexOf(key),
      },
      'explain': _explain.text.trim(),
      'manual_id': file.key,
      'page': widget.page,
    };
  }

  /// Opens Atur gambar on the source page; the picture is kept on the phone
  /// until the question is saved.
  Future<void> _editPicture() async {
    final store = StoreScope.read(context);
    final picture = await Navigator.of(context).push<QuizPictureDraft>(MaterialPageRoute(
      builder: (_) => QuizCropScreen(
        api: QuizApi(store, _client),
        file: widget.file,
        keep: true,
        question: QuizQuestion({..._question(store), 'id': '', 'image_edit': _picture?.edit}),
      ),
    ));
    if (picture != null && mounted) setState(() => _picture = picture);
  }

  Future<void> _save({required bool publish}) async {
    final problem = _problem;
    if (problem != null) {
      showError(context, Exception(problem));
      return;
    }
    final store = StoreScope.read(context);
    final api = QuizApi(store, _client);
    final question = _question(store);
    setState(() => _busy = true);
    try {
      final id = await api.addQuestion(question, publish: publish);
      // A kartu shows its whole page on the back.
      if (_type == 'kartu') {
        try {
          await sendQuizPicture(store, api, widget.file, widget.page, {id: QuizEdit.reference});
        } on Object {
          // Made again when the question is approved.
        }
      }
      // The question is saved; a failed picture must not make a second one.
      var pictureFailed = false;
      if (_picture case final picture? when _type != 'kartu') {
        try {
          await api.saveImageEdit(id, picture.edit);
          await api.uploadImage(id, picture.png, letter: picture.letter);
        } on Object {
          pictureFailed = true;
        }
      }
      QuizApi.changed.value++;
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context);
      navigator.pop();
      messenger.showSnackBar(AppSnackBar(
        content: Text([
          publish ? 'Soal diterbitkan' : 'Soal disimpan ke Draf',
          if (pictureFailed) 'gambar gagal terkirim, tambahkan dari Kelola soal quiz',
        ].join(', ')),
        // Kelola soal opens over the viewer, so back returns to this page.
        action: quizAdminAction(navigator, publish ? 'terbit' : 'draf', client: widget.client),
        duration: const Duration(seconds: 6),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const QuizBar(title: 'Buat soal manual'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                AppIcon(docGlyph(widget.file), size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.file.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      Text('Sumber: hal. ${widget.page}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const SectionLabel('Jenis soal'),
          QuizSegments(
            labels: [for (final t in _types) t.$2],
            selected: _types.indexWhere((t) => t.$1 == _type),
            onChanged: _busy
                ? null
                : (i) => setState(() {
                    _type = _types[i].$1;
                    if (_type == 'bs') _answer = _answer.clamp(0, 1);
                  }),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _topic,
            decoration: const InputDecoration(labelText: 'Topik'),
            items: [for (final t in quizTopics.entries) DropdownMenuItem(value: t.key, child: Text(t.value))],
            onChanged: _busy ? null : (v) => setState(() => _topic = v ?? _topic),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _prompt,
            maxLines: null,
            minLines: 2,
            decoration: InputDecoration(labelText: _type == 'bs' ? 'Pernyataan' : 'Pertanyaan'),
          ),
          if (_type != 'kartu') ...[
            const SizedBox(height: 16),
            const SectionLabel('Pilihan jawaban (ketuk lingkaran untuk kunci)'),
            for (final (i, c) in (_type == 'bs' ? _choices.take(2) : _choices).indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Jadikan kunci jawaban',
                      onPressed: () => setState(() => _answer = i),
                      icon: Icon(
                        i == _answer ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: i == _answer ? AppColors.green : AppColors.muted,
                      ),
                    ),
                    Expanded(
                      child: _type == 'bs'
                          ? Text(i == 0 ? 'Benar' : 'Salah', style: const TextStyle(fontSize: 15))
                          : TextField(
                              controller: c,
                              decoration: InputDecoration(labelText: 'Pilihan ${'ABCD'[i]}'),
                            ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 8),
          TextField(
            controller: _explain,
            maxLines: null,
            minLines: 2,
            decoration: InputDecoration(labelText: _type == 'kartu' ? 'Poin kunci (satu per baris)' : 'Penjelasan'),
          ),
          if (_type != 'kartu') ...[
            const SizedBox(height: 8),
            if (_picture case final picture?)
              AppCard(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(picture.png, fit: BoxFit.contain),
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _editPicture,
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Atur gambar'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _busy ? null : () => setState(() => _picture = null),
                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                        child: const Text('Hapus gambar'),
                      ),
                    ]),
                  ],
                ),
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _editPicture,
                  icon: Icon(Icons.add_photo_alternate_outlined, size: 18, color: AppColors.navy),
                  label: const Text('Tambah gambar'),
                ),
              ),
          ],
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + bottom),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : () => _save(publish: false),
                child: const Text('Simpan ke Draf'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(onPressed: _busy ? null : () => _save(publish: true), child: const Text('Terbitkan')),
            ),
          ],
        ),
      ),
    );
  }
}

/// A row of equal segments on a grey track, the selected one white (the
/// approved Buat draf kuis design). [onChanged] null = disabled.
class QuizSegments extends StatelessWidget {
  const QuizSegments({super.key, required this.labels, required this.selected, required this.onChanged});

  final List<String> labels;
  final int selected;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          for (final (i, label) in labels.indexed) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selected,
                child: Material(
                  color: i == selected ? AppColors.surface : Colors.transparent,
                  elevation: 0,
                  shadowColor: Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: onChanged == null ? null : () => onChanged!(i),
                    child: SizedBox(
                      height: 40,
                      child: Center(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: i == selected ? FontWeight.w600 : FontWeight.w500,
                            color: i == selected ? AppColors.navy : AppColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
