import 'package:flutter/material.dart';

import '../../manage_api.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/common.dart';
import 'manage_controller.dart';
import 'new_folder_dialogs.dart';

/// SUSUNAN SERVER: sections, their folders (kelompok) with units, and
/// their APL folder with models, as the app groups them. A closed folder
/// still shows a dot when one inside is being built (orange) or failed
/// (red).
class ServerTree extends StatefulWidget {
  const ServerTree({super.key, required this.controller});

  final ManageController controller;

  @override
  State<ServerTree> createState() => _ServerTreeState();
}

class _ServerTreeState extends State<ServerTree> {
  ManageController get _c => widget.controller;

  /// Open folders, by "SECTION" or "SECTION/KELOMPOK". All start closed,
  /// except the way to the folder shown on the page.
  final Set<String> _open = {};

  /// The page's folder whose way was last opened.
  ServerFolder? _shown;

  void _toggle(String key) => setState(() => _open.contains(key) ? _open.remove(key) : _open.add(key));

  /// Opens the folders down to the page's folder when it changes (first
  /// shown, picked from a web address, a new unit).
  void _openWayTo(Map<String, Map<String, List<ServerFolder>>> grouped) {
    final folder = _c.folder;
    if (folder == null || folder == _shown) return;
    for (final section in grouped.entries) {
      for (final group in section.value.entries) {
        if (group.value.contains(folder)) {
          _shown = folder;
          _open.addAll([section.key, '${section.key}/${group.key}']);
          return;
        }
      }
    }
  }

  /// Each section's folders, A-Z, then APL: units by Home folder, models.
  Map<String, Map<String, List<ServerFolder>>> _grouped() {
    final units = <String, Map<String, List<ServerFolder>>>{};
    for (final u in _c.units) {
      units.putIfAbsent(u.section, () => {}).putIfAbsent(u.machine.label, () => []).add(ServerFolder.unit(u));
    }
    return {
      for (final section in _c.sections)
        section: {
          for (final kelompok in [...?units[section]?.keys]..sort()) kelompok: units[section]![kelompok]!,
          if (_c.aplModels.where((m) => m.section == section).toList() case final models when models.isNotEmpty)
            _apl: models,
        },
    };
  }

  static const _apl = 'APL';

  Color? _dotOf(Iterable<ServerFolder> folders) {
    final states = [for (final f in folders) _c.latestOf(f)];
    if (states.any((b) => b?.failed ?? false)) return AppColors.danger;
    if (states.any((b) => b?.running ?? false)) return AppColors.orange;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[const _Caption('SUSUNAN SERVER')];
    final grouped = _grouped();
    _openWayTo(grouped);
    for (final section in grouped.entries) {
      final inSection = section.value.values.expand((f) => f);
      rows.add(
        _FolderRow(
          label: 'SECTION ${section.key}',
          depth: 0,
          open: _open.contains(section.key),
          count: inSection.length,
          dot: _dotOf(inSection),
          onTap: () => _toggle(section.key),
        ),
      );
      if (!_open.contains(section.key)) continue;
      for (final group in section.value.entries) {
        final key = '${section.key}/${group.key}';
        rows.add(
          _FolderRow(
            label: group.key,
            depth: 1,
            open: _open.contains(key),
            count: group.value.length,
            dot: _dotOf(group.value),
            onTap: () => _toggle(key),
          ),
        );
        if (!_open.contains(key)) continue;
        for (final folder in group.value) {
          rows.add(
            _LeafRow(
              folder: folder,
              selected: !_c.showTrash && _c.folder == folder,
              dot: _dotOf([folder]),
              onTap: () => _c.select(folder),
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
              builder: (_) => NewUnitDialog(controller: _c),
            ),
          ),
          _NavRow(
            key: const Key('manage-new-apl'),
            glyph: AppGlyph.plus,
            label: 'APL baru',
            strong: true,
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => NewAplDialog(controller: _c),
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

/// A unit or an APL model.
class _LeafRow extends StatelessWidget {
  const _LeafRow({required this.folder, required this.selected, required this.dot, required this.onTap});

  final ServerFolder folder;
  final bool selected;
  final Color? dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Row(
      key: Key(folder.apl ? 'manage-apl-${folder.id}' : 'manage-unit-${folder.id}'),
      depth: 2,
      selected: selected,
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Text(
              folder.id,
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
