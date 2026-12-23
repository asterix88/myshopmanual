import 'package:flutter/material.dart';

import '../../cetok.dart' show unitModelCode;
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import 'manage_controller.dart';

/// Unit baru: a name and the folder it goes in, an existing one or a new
/// section and kelompok ("Folder baru…").
class NewUnitDialog extends StatefulWidget {
  const NewUnitDialog({super.key, required this.controller});

  final ManageController controller;

  @override
  State<NewUnitDialog> createState() => _NewUnitDialogState();
}

/// The "Folder baru…" item of a folder list.
const _newFolder = ('', '');

class _NewUnitDialogState extends State<NewUnitDialog> {
  final _name = TextEditingController();
  final _section = TextEditingController();
  final _kelompok = TextEditingController();
  late final List<(String, String)> _folders = {
    for (final u in widget.controller.units) (u.section, u.machine.label),
  }.toList()..sort((a, b) => '${a.$1}/${a.$2}'.compareTo('${b.$1}/${b.$2}'));
  late (String, String) _folder = _folders.firstOrNull ?? _newFolder;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _section.dispose();
    _kelompok.dispose();
    super.dispose();
  }

  void _create() {
    final (section, kelompok) = _folder == _newFolder ? (_section.text, _kelompok.text) : _folder;
    final error = widget.controller.addUnit(_name.text, section, kelompok);
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FolderDialog(
      title: 'Unit baru',
      note: 'Unit muncul setelah PDF pertama diproses',
      onCreate: _create,
      fields: [
        _Field(
          label: 'Nama unit',
          child: TextField(
            key: const Key('manage-new-name'),
            controller: _name,
            autofocus: true,
            decoration: _input(hint: 'Contoh: PC300-8', error: _error),
            onSubmitted: (_) => _create(),
          ),
        ),
        _Field(
          label: 'Folder',
          child: DropdownButtonFormField<(String, String)>(
            key: const Key('manage-new-folder'),
            initialValue: _folder,
            isExpanded: true,
            decoration: _input(),
            items: [
              for (final f in _folders) DropdownMenuItem(value: f, child: Text('${f.$1} / ${f.$2}')),
              const DropdownMenuItem(value: _newFolder, child: Text('Folder baru…')),
            ],
            onChanged: (f) => setState(() => _folder = f ?? _newFolder),
          ),
        ),
        if (_folder == _newFolder)
          Row(
            children: [
              Expanded(
                child: _Field(
                  label: 'Section',
                  child: TextField(
                    key: const Key('manage-new-section'),
                    controller: _section,
                    decoration: _input(hint: 'Contoh: SUPPORT'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Field(
                  label: 'Kelompok',
                  child: TextField(
                    key: const Key('manage-new-kelompok'),
                    controller: _kelompok,
                    decoration: _input(hint: 'Contoh: GENSET'),
                    onSubmitted: (_) => _create(),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// APL baru: a model folder (PC210) in a section, an existing one or new.
class NewAplDialog extends StatefulWidget {
  const NewAplDialog({super.key, required this.controller});

  final ManageController controller;

  @override
  State<NewAplDialog> createState() => _NewAplDialogState();
}

class _NewAplDialogState extends State<NewAplDialog> {
  final _model = TextEditingController();
  final _section = TextEditingController();
  late final List<String> _sections = widget.controller.sections;
  late String _picked = _sections.firstOrNull ?? '';
  String? _error;

  @override
  void dispose() {
    _model.dispose();
    _section.dispose();
    super.dispose();
  }

  void _create() {
    final error = widget.controller.addAplModel(_model.text, _picked.isEmpty ? _section.text : _picked);
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Cari from the APL limits itself to this model's manuals (D85E-SS-2A -> D85).
    final model = _model.text.trim().isEmpty ? null : unitModelCode(_model.text.trim());
    return _FolderDialog(
      title: 'APL baru',
      note: 'Cari PN dari APL ini hanya di manual ${model ?? 'model ini'}',
      noteIcon: AppGlyph.search,
      onCreate: _create,
      fields: [
        _Field(
          label: 'Model',
          child: TextField(
            key: const Key('manage-new-model'),
            controller: _model,
            autofocus: true,
            decoration: _input(hint: 'Contoh: PC210', error: _error),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _create(),
          ),
        ),
        _Field(
          label: 'Section',
          child: DropdownButtonFormField<String>(
            initialValue: _picked,
            isExpanded: true,
            decoration: _input(),
            items: [
              for (final s in _sections) DropdownMenuItem(value: s, child: Text(s)),
              const DropdownMenuItem(value: '', child: Text('Section baru…')),
            ],
            onChanged: (s) => setState(() => _picked = s ?? ''),
          ),
        ),
        if (_picked.isEmpty)
          _Field(
            label: 'Section baru',
            child: TextField(
              controller: _section,
              decoration: _input(hint: 'Contoh: SUPPORT'),
              onSubmitted: (_) => _create(),
            ),
          ),
      ],
    );
  }
}

/// The app's input look: grey well, radius 12, navy edge while typing.
InputDecoration _input({String? hint, String? error}) {
  OutlineInputBorder edge(Color color, double width) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    hintText: hint,
    errorText: error,
    filled: true,
    fillColor: AppColors.field,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    enabledBorder: edge(Colors.transparent, 1.5),
    focusedBorder: edge(AppColors.navy, 1.5),
    errorBorder: edge(AppColors.danger, 1.5),
    focusedErrorBorder: edge(AppColors.danger, 1.5),
  );
}

/// A field with its label above it.
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

class _FolderDialog extends StatelessWidget {
  const _FolderDialog({
    required this.title,
    required this.note,
    required this.fields,
    required this.onCreate,
    this.noteIcon,
  });

  final String title;
  final String note;
  final AppGlyph? noteIcon;
  final List<Widget> fields;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(title),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...fields,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: AppColors.navySoft, borderRadius: BorderRadius.circular(12)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (noteIcon != null) ...[
                    AppIcon(noteIcon!, size: 16, color: AppColors.navy),
                    const SizedBox(width: 8),
                  ],
                  Expanded(child: Text(note, style: TextStyle(fontSize: 12, color: AppColors.navy))),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(key: const Key('manage-new-create'), onPressed: onCreate, child: const Text('Buat')),
      ],
    );
  }
}
