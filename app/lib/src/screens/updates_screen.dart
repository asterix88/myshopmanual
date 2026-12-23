import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import 'desktop/layout.dart';
import 'desktop/top_bar.dart';
import 'shell.dart';
import 'updates/update_card.dart';
import 'updates/update_table.dart';

/// The update list as a page, at /update on the web version.
Route<void> updatesRoute() =>
    MaterialPageRoute(settings: const RouteSettings(name: '/update'), builder: (_) => const UpdatesScreen());

/// What changed on the server: new manuals, new versions, withdrawn manuals.
class UpdatesScreen extends StatefulWidget {
  const UpdatesScreen({super.key});

  @override
  State<UpdatesScreen> createState() => _UpdatesScreenState();
}

class _UpdatesScreenState extends State<UpdatesScreen> {
  late List<ManualUpdate> _shown;

  /// Not seen before this visit: listed first, with an orange dot.
  Set<String> _fresh = {};
  AppStore? _store;

  void _freeze(AppStore store) {
    _shown = store.listedUpdates;
    _fresh = {for (final u in _shown) if (store.isUnseen(u)) u.seenKey};
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = StoreScope.read(context);
      // Freeze the list for this visit, then mark it seen so the bell clears.
      _freeze(_store!);
      WidgetsBinding.instance.addPostFrameCallback((_) => _store!.markUpdatesSeen());
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final desktop = isDesktop(context);
    final groups = [
      for (final (label, fresh) in const [('BARU', true), ('SEBELUMNYA', false)])
        if (_shown.where((u) => _fresh.contains(u.seenKey) == fresh).toList() case final group when group.isNotEmpty)
          (label, fresh, group),
    ];
    final actions = [
      if (_shown.isNotEmpty)
        IconButton(
          tooltip: 'Hapus notifikasi',
          icon: const AppIcon(AppGlyph.trash),
          onPressed: () => _confirmClear(store),
        ),
    ];
    final status = Text(
      store.online == true && store.lastChecked != null
          ? 'Dicek dari server · ${clockTime(store.lastChecked!)}'
          : store.online == false
              ? 'Tidak ada koneksi internet'
              : 'Belum tersambung ke server',
      style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w400),
    );
    return Scaffold(
      appBar: desktop
          ? DesktopTopBar(title: 'Update manual', actions: actions)
          : AppBar(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [const Text('Update manual'), status],
              ),
              actions: actions,
            ),
      body: RefreshIndicator(
        onRefresh: () async {
          await store.refresh();
          setState(() => _freeze(store));
          store.markUpdatesSeen();
        },
        child: ListView(
          padding: EdgeInsets.all(desktop ? 24 : 16),
          children: [
            if (_shown.isEmpty)
              const EmptyState(icon: Icons.notifications_none, title: 'Tidak ada update')
            else if (desktop)
              PageWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [status, const SizedBox(height: 12), UpdateTable(groups: groups)],
                ),
              )
            else
              for (final (label, fresh, updates) in groups) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8, top: 4),
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1, color: AppColors.muted),
                  ),
                ),
                for (final update in updates)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: UpdateCard(update: update, fresh: fresh),
                  ),
              ],
          ],
        ),
      ),
    );
  }

  Future<void> _confirmClear(AppStore store) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Hapus semua notifikasi?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                'Manual yang sudah diunduh tidak ikut terhapus',
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Batal'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.danger,
                        minimumSize: const Size.fromHeight(44),
                      ),
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('Hapus'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    store.clearUpdates();
    setState(() => _shown = []);
  }
}
