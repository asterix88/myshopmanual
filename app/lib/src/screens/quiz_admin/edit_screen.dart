part of '../quiz_admin_screen.dart';

// Editing one quiz question.

/// Edit a question; returns the changed fields (with _publish when
/// "Terbitkan" was chosen).
class QuizEditScreen extends StatefulWidget {
  const QuizEditScreen({super.key, required this.question});

  final AdminQuestion question;

  @override
  State<QuizEditScreen> createState() => _QuizEditScreenState();
}

class _QuizEditScreenState extends State<QuizEditScreen> {
  late final QuizQuestion q = widget.question.question;
  late final _prompt = TextEditingController(text: q.prompt);
  late final _explain = TextEditingController(text: q.explain);
  late final _choices = [for (final c in q.choices) TextEditingController(text: c)];
  late int _answer = q.answer;
  late String _topic = q.topic;

  @override
  void dispose() {
    _prompt.dispose();
    _explain.dispose();
    for (final c in _choices) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _fields() => {
        'section': widget.question.section,
        'unit': q.unit ?? '',
        'topic': _topic,
        'type': q.type,
        'prompt': _prompt.text.trim(),
        'choices': [for (final c in _choices) c.text.trim()],
        'answer': _answer,
        'explain': _explain.text.trim(),
        'manual_id': q.manualId,
        'page': q.page,
      };

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const QuizBar(title: 'Ubah soal'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SourceCard(question: q),
          const SizedBox(height: 16),
          const _FieldLabel('Topik'),
          DropdownButtonFormField<String>(
            initialValue: quizTopics.containsKey(_topic) ? _topic : 'struktur',
            isExpanded: true,
            decoration: _boxDecoration(),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13, color: AppColors.ink),
            items: [for (final t in quizTopics.entries) DropdownMenuItem(value: t.key, child: Text(t.value))],
            onChanged: (v) => setState(() => _topic = v ?? _topic),
          ),
          const SizedBox(height: 16),
          const _FieldLabel('Pertanyaan'),
          _BoxField(controller: _prompt),
          // A kartu has no choices; its key points are the explanation.
          if (!q.isCard) ...[
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                const Expanded(child: Text('Pilihan', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                Text('Ketuk huruf untuk kunci', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
            const SizedBox(height: 8),
            for (final (i, c) in _choices.indexed)
              _ChoiceField(
                letter: 'ABCD'[i.clamp(0, 3)],
                controller: c,
                isKey: i == _answer,
                readOnly: q.type == 'bs',
                onPick: () => setState(() => _answer = i),
              ),
          ],
          const SizedBox(height: 16),
          _FieldLabel(q.isCard ? 'Poin kunci (satu per baris)' : 'Penjelasan'),
          _BoxField(controller: _explain),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.line)),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottom),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => Navigator.pop(context, _fields()),
                  child: const Text('Simpan', maxLines: 1),
                ),
              ),
              if (widget.question.status != 'terbit') ...[
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: () => Navigator.pop(context, {..._fields(), '_publish': true}),
                    child: const Text('Terbitkan', maxLines: 1),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The boxed look of every field on this screen.
InputDecoration _boxDecoration() {
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    filled: true,
    fillColor: AppColors.surface,
    isDense: true,
    contentPadding: const EdgeInsets.all(12),
    enabledBorder: border(AppColors.border),
    focusedBorder: border(AppColors.navy, 1.5),
  );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text, style: TextStyle(fontSize: 12, color: AppColors.muted)),
      );
}

/// A multi-line text box that grows with its text.
class _BoxField extends StatelessWidget {
  const _BoxField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        maxLines: null,
        style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.ink),
        decoration: _boxDecoration(),
      );
}

/// The manual page the question came from, with a shortcut to check it.
class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.question});

  final QuizQuestion question;

  @override
  Widget build(BuildContext context) {
    final file = StoreScope.read(context).fileByKey(question.manualId);
    final type = quizTypes[question.type] ?? question.type;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: Row(
        children: [
          if (file != null) ...[DocTile(docGlyph(file), size: 36), const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file?.title ?? question.manualId,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                Text('Halaman ${question.page} · $type', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
          TextButton(
            onPressed: file == null
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => ViewerScreen(fileKey: file.key, initialPage: question.page),
                    )),
            child: const Text('Buka'),
          ),
        ],
      ),
    );
  }
}

/// One answer choice: tap the letter to make it the key.
class _ChoiceField extends StatelessWidget {
  const _ChoiceField({
    required this.letter,
    required this.controller,
    required this.isKey,
    required this.readOnly,
    required this.onPick,
  });

  final String letter;
  final TextEditingController controller;
  final bool isKey;
  final bool readOnly;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
      decoration: BoxDecoration(
        color: isKey ? AppColors.greenSoft : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isKey ? AppColors.green : AppColors.border, width: isKey ? 1.5 : 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            tooltip: 'Jadikan kunci jawaban',
            onPressed: onPick,
            icon: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isKey ? AppColors.green : AppColors.surface,
                border: isKey ? null : Border.all(color: AppColors.border, width: 1.5),
              ),
              child: Text(
                letter,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: isKey ? Colors.white : AppColors.navy,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: TextField(
              controller: controller,
              readOnly: readOnly,
              maxLines: null,
              style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.ink),
              decoration: InputDecoration(
                hintText: 'Pilihan $letter',
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          if (isKey)
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 16),
              child: Text(
                'KUNCI',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .4, color: AppColors.green),
              ),
            ),
        ],
      ),
    );
  }
}
