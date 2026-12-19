import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';

/// The filters under the Cari box: a Unit pill that opens a pop-up list of
/// unit models, then the document type chips. Both pick several at once;
/// nothing picked means everything.
class SearchFilters extends StatelessWidget {
  const SearchFilters({
    super.key,
    required this.models,
    required this.pickedModels,
    required this.onModels,
    required this.pickedTypes,
    required this.onTypes,
    this.showTypes = true,
  });

  /// The unit models offered in the pop-up, in Home's order.
  final List<String> models;
  final Set<String> pickedModels;
  final ValueChanged<Set<String>> onModels;
  final Set<DocType> pickedTypes;
  final ValueChanged<Set<DocType>> onTypes;

  /// False when Cari is opened from an APL: part numbers need no type.
  final bool showTypes;

  static const types = [DocType.shopManual, DocType.omm, DocType.partsbook];

  @override
  Widget build(BuildContext context) {
    // One row; a long unit label scrolls it sideways instead of wrapping.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          _UnitMenu(models: models, picked: pickedModels, onChanged: onModels),
          if (showTypes) ...[
            Container(
              width: 1,
              height: 20,
              margin: const EdgeInsets.symmetric(horizontal: 10),
              color: AppColors.border,
            ),
            for (final type in types) ...[
              _FilterChip(
                label: type.label,
                selected: pickedTypes.contains(type),
                onTap: () => onTypes(_toggle(pickedTypes, type)),
              ),
              if (type != types.last) const SizedBox(width: 8),
            ],
          ],
        ],
      ),
    );
  }
}

/// The Unit pill's text: "Unit" with nothing picked, else the picked models
/// in list order, at most two named ("D375, D155 +1").
String unitFilterLabel(List<String> models, Set<String> picked) {
  if (picked.isEmpty) return 'Unit';
  final ordered = _withPicked(models, picked).where(picked.contains).toList();
  final named = ordered.take(2).join(', ');
  return ordered.length > 2 ? '$named +${ordered.length - 2}' : named;
}

/// [models] plus any picked one it lacks (Cari opened from an APL of a
/// unit outside Home's section), so every tick can be undone.
List<String> _withPicked(List<String> models, Set<String> picked) =>
    [...models, ...picked.where((m) => !models.contains(m))];

Set<T> _toggle<T>(Set<T> set, T value) =>
    set.contains(value) ? (Set.of(set)..remove(value)) : {...set, value};

class _UnitMenu extends StatelessWidget {
  const _UnitMenu({required this.models, required this.picked, required this.onChanged});

  final List<String> models;
  final Set<String> picked;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      alignmentOffset: const Offset(0, 6),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(AppColors.surface),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        side: const WidgetStatePropertyAll(BorderSide.none),
        elevation: const WidgetStatePropertyAll(4),
        shadowColor: const WidgetStatePropertyAll(Color(0x29101828)),
        minimumSize: const WidgetStatePropertyAll(Size(200, 0)),
        maximumSize: const WidgetStatePropertyAll(Size(260, 420)),
      ),
      menuChildren: [
        for (final model in _withPicked(models, picked))
          CheckboxMenuButton(
            key: Key('search-unit-$model'),
            value: picked.contains(model),
            // Stays open so several units can be ticked in one go.
            closeOnActivate: false,
            onChanged: (_) => onChanged(_toggle(picked, model)),
            child: Text(model, style: TextStyle(fontSize: 13, color: AppColors.ink)),
          ),
      ],
      builder: (context, menu, _) => _FilterChip(
        key: const Key('search-unit'),
        label: unitFilterLabel(models, picked),
        selected: picked.isNotEmpty,
        trailing: Icons.keyboard_arrow_down,
        onTap: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// A pill: outlined when off, navy when on.
class _FilterChip extends StatelessWidget {
  const _FilterChip({super.key, required this.label, required this.selected, required this.onTap, this.trailing});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : AppColors.inkSoft;
    return Material(
      color: selected ? AppColors.navyFill : AppColors.surface,
      shape: StadiumBorder(side: BorderSide(color: selected ? AppColors.navyFill : AppColors.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 32,
          padding: EdgeInsets.only(left: 12, right: trailing == null ? 12 : 8),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: color,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              if (trailing case final icon?) ...[
                const SizedBox(width: 2),
                Icon(icon, size: 18, color: color),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
