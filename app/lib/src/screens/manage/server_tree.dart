import 'package:flutter/material.dart';

import '../../models.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/common.dart';
import 'manage_controller.dart';

/// SUSUNAN SERVER: sections, their folders (kelompok) and units, as the
/// app groups them on Home. A closed folder still shows a dot when a unit
/// in it is being built (orange) or failed (red).
class ServerTree extends StatefulWidget {
  const ServerTree({super.key, required this.controller});

  final ManageController controller;

  @override
  State<ServerTree> createState() => _ServerTreeState();
}

class _ServerTreeState extends State<ServerTree> {
  ManageController get _c => widget.controller;

  /// Closed folders, by "SECTION" or "SECTION/KELOMPOK".
  final Set<String> _closed = {};

  void _toggle(String key) => setState(() => _closed.contains(key) ? _closed.remove(key) : _closed.add(key));

  /// Units by section, then by Home folder, A-Z.
  Map<String, Map<String, List<Unit>>> _grouped() {
    final tree = <String, Map<String, List<Unit>>>{};
    for (final u in _c.units) {
      tree.putIfAbsent(u.section, () => {}).putIfAbsent(u.machine.label, () => []).add(u);
    }
    return Map.fromEntries(tree.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  }

  Color? _dotOf(Iterable<Unit> units) {
    final states = [for (final u in units) _c.latestOf(u.id)];
    if (states.any((b) => b?.failed ?? false)) return AppColors.danger;
    if (states.any((b) => b?.running ?? false)) return AppColors.orange;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[const _Caption('SUSUNAN SERVER')];
    for (final section in _grouped().entries) {
      final sectionUnits = section.value.values.expand((u) => u);
      rows.add(
        _FolderRow(
          label: 'SECTION ${section.key}',
          depth: 0,
          open: !_closed.contains(section.key),
          count: sectionUnits.length,
          dot: _dotOf(sectionUnits),
          onTap: () => _toggle(section.key),
        ),
      );
      if (_closed.contains(section.key)) continue;
      for (final folder in section.value.entries) {
        final key = '${section.key}/${folder.key}';
        rows.add(
          _FolderRow(
            label: folder.key,
            depth: 1,
            open: !_closed.contains(key),
            count: folder.value.length,
            dot: _dotOf(folder.value),
            onTap: () => _toggle(key),
          ),
        );
        if (_closed.contains(key)) continue;
        for (final unit in folder.value) {
          rows.add(
            _UnitRow(
              unit: unit,
              selected: !_c.showTrash && _c.unit?.id == unit.id,
              dot: _dotOf([unit]),
              onTap: () => _c.select(unit),
            ),
          );
        }
      }
    }
    return AppCard(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...rows,
          const SizedBox(height: 10),
          _NavRow(
            key: const Key('manage-new-unit'),
            glyph: AppGlyph.plus,
            label: 'Unit baru',
            strong: true,
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => _NewUnitDialog(controller: _c),
            ),
          ),
          _NavRow(
            key: const Key('manage-trash'),
            glyph: AppGlyph.trash,
            label: _c.trash.isEmpty ? 'Tempat sampah' : 'Tempat sampah (${_c.trash.length})',
            selected: _c.showTrash,
            onTap: _c.openTrash,
          ),
        ],
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: .6, color: AppColors.muted),
    ),
  );
}

/// A tree row: [child] after an indent of [depth] steps.
class _Row extends StatelessWidget {
  const _Row({super.key, required this.depth, required this.onTap, required this.child, this.selected = false});

  final int depth;
  final VoidCallback onTap;
  final Widget child;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.navySoft : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(padding: EdgeInsets.fromLTRB(10.0 + depth * 14, 8, 10, 8), child: child),
      ),
    );
  }
}

class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.label,
    required this.depth,
    required this.open,
    required this.count,
    required this.dot,
    required this.onTap,
  });

  final String label;
  final int depth;
  final bool open;
  final int count;
  final Color? dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Row(
      depth: depth,
      onTap: onTap,
      child: Row(
        children: [
          AppIcon(open ? AppGlyph.chevronDown : AppGlyph.chevronRight, size: 14, color: AppColors.muted),
          const SizedBox(width: 6),
          AppIcon(AppGlyph.folder, size: 16, color: AppColors.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
            ),
          ),
          if (!open) ...[
            Text('$count', style: TextStyle(fontSize: 11, color: AppColors.muted)),
            if (dot != null) ...[const SizedBox(width: 6), _Dot(dot!)],
          ],
        ],
      ),
    );
  }
}

class _UnitRow extends StatelessWidget {
  const _UnitRow({required this.unit, required this.selected, required this.dot, required this.onTap});

  final Unit unit;
  final bool selected;
  final Color? dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Row(
      key: Key('manage-unit-${unit.id}'),
      depth: 2,
      selected: selected,
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Text(
              unit.id,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? AppColors.navy : AppColors.ink,
              ),
            ),
          ),
          if (dot != null) _Dot(dot!),
        ],
      ),
    );
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    super.key,
    required this.glyph,
    required this.label,
    required this.onTap,
    this.strong = false,
    this.selected = false,
  });

  final AppGlyph glyph;
  final String label;
  final VoidCallback onTap;
  final bool strong;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = strong || selected ? AppColors.navy : AppColors.inkSoft;
    return _Row(
      depth: 0,
      selected: selected,
      onTap: onTap,
      child: Row(
        children: [
          AppIcon(glyph, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: strong || selected ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Unit baru: a name and the Home folder it goes in (an existing one).
class _NewUnitDialog extends StatefulWidget {
  const _NewUnitDialog({required this.controller});

  final ManageController controller;

  @override
  State<_NewUnitDialog> createState() => _NewUnitDialogState();
}

class _NewUnitDialogState extends State<_NewUnitDialog> {
  final _name = TextEditingController();
  late final List<(String, String)> _folders = {
    for (final u in widget.controller.units) (u.section, u.machine.label),
  }.toList()..sort((a, b) => '${a.$1}/${a.$2}'.compareTo('${b.$1}/${b.$2}'));
  late (String, String)? _folder = _folders.firstOrNull;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    final folder = _folder;
    if (folder == null) return;
    final error = widget.controller.addUnit(_name.text, folder.$1, folder.$2);
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Unit baru'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('manage-new-name'),
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(labelText: 'Nama unit', hintText: 'Contoh: PC300-8', errorText: _error),
              onSubmitted: (_) => _create(),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<(String, String)>(
              initialValue: _folder,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Folder'),
              items: [for (final f in _folders) DropdownMenuItem(value: f, child: Text('SECTION ${f.$1} / ${f.$2}'))],
              onChanged: (f) => setState(() => _folder = f),
            ),
            const SizedBox(height: 10),
            Text(
              'Unit tersimpan dan muncul di aplikasi setelah PDF pertama selesai diproses',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(key: const Key('manage-new-create'), onPressed: _create, child: const Text('Buat')),
      ],
    );
  }
}
