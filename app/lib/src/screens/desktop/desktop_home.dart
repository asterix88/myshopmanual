import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models.dart';
import '../../store.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/common.dart';
import '../../widgets/excavator_loader.dart';
import '../../widgets/unit_icon.dart';
import '../home_menu.dart';
import '../home_screen.dart';
import '../quiz_hub_screen.dart';
import '../shell.dart';
import '../updates_screen.dart';
import '../viewer_screen.dart';
import 'desktop_unit.dart';
import 'layout.dart';

/// Home on a wide screen: every unit with its picture at once (no Excavator
/// / Bulldozer folder to open first), with Quiz and the latest manual
/// updates in a column on the right.
class DesktopHome extends StatelessWidget {
  const DesktopHome({super.key});

  /// The page width from which Quiz and updates get their own column.
  static const _sideColumnFrom = 1320.0;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final main = <Widget>[
      if (store.lastRead != null) _ContinueCard(lastRead: store.lastRead!),
      ..._unitGroups(context, store),
    ];
    const side = [QuizHomeCard(), _UpdatesCard()];
    return Scaffold(
      body: Column(
        children: [
          DesktopTopBar(
            title: store.sections.length > 1 ? null : 'Home',
            leading: store.sections.length > 1 ? _SectionButton(store: store) : null,
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: store.refresh,
              // Quiz and updates sit beside the units only on a big screen, so
              // opening the side menu never squeezes the unit cards.
              child: LayoutBuilder(
                builder: (context, box) => ListView(
                  padding: const EdgeInsets.all(24),
                  children: box.maxWidth >= _sideColumnFrom
                      ? [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: main)),
                              const SizedBox(width: 24),
                              const SizedBox(
                                width: 320,
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: side),
                              ),
                            ],
                          ),
                        ]
                      : [
                          ...main,
                          const IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: QuizHomeCard()),
                                SizedBox(width: 16),
                                Expanded(child: _UpdatesCard()),
                              ],
                            ),
                          ),
                        ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _unitGroups(BuildContext context, AppStore store) {
    final units = store.homeUnits;
    if (units.isEmpty) {
      return [
        if (store.online == null)
          const Padding(padding: EdgeInsets.only(top: 48), child: ExcavatorLoader(label: 'Memuat daftar unit…'))
        else
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Text(
              store.online == false ? 'Perlu koneksi internet' : 'Belum ada manual di server',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ),
      ];
    }
    return [
      for (final machine in Machine.ordered(units)) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(titleCase(machine.label), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink)),
        ),
        // Cards keep one size whatever the page width; more of them fit a
        // row on a wider page.
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            for (final unit in units)
              if (unit.machine == machine)
                SizedBox.fromSize(size: _UnitCard.size, child: _UnitCard(unit: unit, store: store)),
          ],
        ),
        const SizedBox(height: 28),
      ],
    ];
  }
}

/// White bar over a page: title (or [leading]), search box that opens Cari,
/// the update bell and the ⋮ menu.
class DesktopTopBar extends StatelessWidget {
  const DesktopTopBar({super.key, this.title, this.leading});

  final String? title;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final updates = store.unseenUpdates.length;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          if (leading != null)
            leading!
          else if (title != null)
            Text(title!, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink)),
          const SizedBox(width: 24),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Material(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    key: const Key('top-search'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => DesktopNav.maybeOf(context)?.select(DesktopTab.search),
                    child: SizedBox(
                      height: 42,
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          AppIcon(AppGlyph.search, size: 18, color: AppColors.muted),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Cari part number, kode error, komponen',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: AppColors.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          IconButton(
            tooltip: updates == 0 ? 'Update manual' : 'Update manual, $updates baru',
            onPressed: () => Navigator.of(context).push(updatesRoute()),
            icon: Badge(
              isLabelVisible: updates > 0,
              label: Text('$updates'),
              backgroundColor: const Color(0xFFE8541E),
              child: AppIcon(AppGlyph.bell, size: 24, color: AppColors.ink),
            ),
          ),
          HomeMenu(iconColor: AppColors.ink),
        ],
      ),
    );
  }
}

class _SectionButton extends StatelessWidget {
  const _SectionButton({required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => pickSection(context, store),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            Text(
              'Section ${titleCase(store.homeSection)}',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink),
            ),
            Icon(Icons.expand_more, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.lastRead});

  final LastRead lastRead;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final file = store.fileByKey(lastRead.fileKey);
    if (file == null) return const SizedBox.shrink();
    final progress = file.pages == 0 ? 0.0 : (lastRead.page / file.pages).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: AppCard(
        key: const Key('desktop-continue'),
        onTap: () => openViewer(context, file, page: lastRead.page),
        padding: const EdgeInsets.fromLTRB(16, 14, 18, 14),
        child: Row(
          children: [
            Container(
              width: 72,
              height: 52,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: AppColors.field, borderRadius: BorderRadius.circular(10)),
              child: UnitIcon(unitId: file.unitId, width: 64, height: 44),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Lanjutkan membaca', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  Text(
                    file.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      SizedBox(
                        width: 220,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 4,
                            color: AppColors.orange,
                            backgroundColor: AppColors.greySoft,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        file.pages == 0 ? 'Hlm ${lastRead.page}' : 'Hlm ${lastRead.page} dari ${file.pages}',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(96, 40),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => openViewer(context, file, page: lastRead.page),
              child: const Text('Buka'),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnitCard extends StatelessWidget {
  const _UnitCard({required this.unit, required this.store});

  /// Five fit a row beside the open side menu on a 1280 px screen.
  static const size = Size(176, 196);

  final Unit unit;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final files = store.filesOf(unit);
    final keys = {for (final f in files) f.key};
    final updates = store.unseenUpdates.where((u) => keys.contains(u.file.key)).length;
    return AppCard(
      key: Key('desktop-unit-${unit.id}'),
      onTap: () => Navigator.of(context).push(desktopUnitRoute(unit.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Container(
                    color: AppColors.field,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    // Every machine the same width, standing on the same line.
                    child: LayoutBuilder(
                      builder: (context, box) => Center(
                        child: UnitIcon(
                          unitId: unit.id,
                          width: math.min(box.maxWidth, box.maxHeight * UnitIcon.tallestAspect),
                          height: box.maxHeight,
                          fit: BoxFit.fitWidth,
                          alignment: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ),
                ),
                if (updates > 0)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: AppColors.update, borderRadius: BorderRadius.circular(6)),
                      child: Text(
                        '$updates baru',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  unit.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
                Text('${files.length} dokumen', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UpdatesCard extends StatelessWidget {
  const _UpdatesCard();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final updates = store.unseenUpdates.take(5).toList();
    return Padding(
      padding: EdgeInsets.zero,
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Update manual', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink)),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).push(updatesRoute()),
                  child: const Text('Semua'),
                ),
              ],
            ),
            if (updates.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text('Tidak ada update', style: TextStyle(fontSize: 13, color: AppColors.muted)),
              ),
            for (final u in updates)
              InkWell(
                onTap: u.kind == UpdateKind.withdrawn ? null : () => openViewer(context, u.file),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.divider))),
                  child: Row(
                    children: [
                      DocTile(docGlyph(u.file), size: 32),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              u.file.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
                            ),
                            Text(
                              [
                                switch (u.kind) {
                                  UpdateKind.added => 'Baru',
                                  UpdateKind.newVersion => 'Versi baru',
                                  UpdateKind.withdrawn => 'Ditarik',
                                },
                                u.unitName,
                              ].join(' · '),
                              style: TextStyle(fontSize: 12, color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
