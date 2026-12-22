import 'package:flutter/material.dart';

import '../../theme.dart';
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
        TextField(
          key: const Key('manage-new-name'),
          controller: _name,
          autofocus: true,
          decoration: InputDecoration(labelText: 'Nama unit', hintText: 'Contoh: PC300-8', errorText: _error),
          onSubmitted: (_) => _create(),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<(String, String)>(
          key: const Key('manage-new-folder'),
          initialValue: _folder,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Folder'),
          items: [
            for (final f in _folders) DropdownMenuItem(value: f, child: Text('SECTION ${f.$1} / ${f.$2}')),
            const DropdownMenuItem(value: _newFolder, child: Text('Folder baru…')),
          ],
          onChanged: (f) => setState(() => _folder = f ?? _newFolder),
        ),
        if (_folder == _newFolder) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('manage-new-section'),
                  controller: _section,
                  decoration: const InputDecoration(labelText: 'Section', hintText: 'Contoh: SUPPORT'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const Key('manage-new-kelompok'),
                  controller: _kelompok,
                  decoration: const InputDecoration(labelText: 'Kelompok', hintText: 'Contoh: GENSET'),
                  onSubmitted: (_) => _create(),
                ),
              ),
            ],
          ),
        ],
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
    return _FolderDialog(
      title: 'APL baru',
      note: 'Cari dari APL ini hanya mencari manual model ini',
      onCreate: _create,
      fields: [
        TextField(
          key: const Key('manage-new-model'),
          controller: _model,
          autofocus: true,
          decoration: InputDecoration(labelText: 'Model', hintText: 'Contoh: PC210', errorText: _error),
          onSubmitted: (_) => _create(),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _picked,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Section'),
          items: [
            for (final s in _sections) DropdownMenuItem(value: s, child: Text('SECTION $s')),
            const DropdownMenuItem(value: '', child: Text('Section baru…')),
          ],
          onChanged: (s) => setState(() => _picked = s ?? ''),
        ),
        if (_picked.isEmpty) ...[
          const SizedBox(height: 14),
          TextField(
            controller: _section,
            decoration: const InputDecoration(labelText: 'Section', hintText: 'Contoh: SUPPORT'),
            onSubmitted: (_) => _create(),
          ),
        ],
      ],
    );
  }
}

class _FolderDialog extends StatelessWidget {
  const _FolderDialog({required this.title, required this.note, required this.fields, required this.onCreate});

  final String title;
  final String note;
  final List<Widget> fields;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...fields,
            const SizedBox(height: 10),
            Text(note, style: TextStyle(fontSize: 12, color: AppColors.muted)),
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
