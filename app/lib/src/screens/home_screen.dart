import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../auth.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import '../widgets/entrance.dart';
import '../widgets/excavator_loader.dart';
import '../widgets/machine_icon.dart';
import '../widgets/tool_icons.dart';
import '../widgets/unit_icon.dart';
import 'apl_screen.dart';
import 'cetok_screen.dart';
import 'convert_screen.dart';
import 'daily_check_screen.dart';
import 'employees_screen.dart';
import 'error_reports_screen.dart';
import 'inspection_screen.dart';
import 'machine_screen.dart';
import 'profile_screen.dart';
import 'quiz_admin_screen.dart';
import 'quiz_hub_screen.dart';
import 'report_screen.dart';
import 'shell.dart';
import 'stats/quiz_stats_screen.dart';
import 'stats_screen.dart';
import 'updates_screen.dart';
import 'viewer_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onOpenSearch, this.entrance = false});

  final VoidCallback onOpenSearch;

  /// The header drops in and the page rises after it (once, on arrival).
  final bool entrance;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final updateCount = store.unseenUpdates.length;
    // The navy header runs up under the status bar, so its icons turn white.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        body: Column(
          children: [
            Entrance(
              play: entrance,
              from: -1,
              fade: false,
              duration: const Duration(milliseconds: 500),
              child: _Header(
                name: store.session?.name,
                section: store.sections.length > 1 ? store.homeSection : null,
                onPickSection: () => pickSection(context, store),
                onSearch: onOpenSearch,
                actions: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: updateCount == 0 ? 'Update manual' : 'Update manual, $updateCount baru',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const UpdatesScreen()),
                    ),
                    icon: Badge(
                      isLabelVisible: updateCount > 0,
                      label: Text('$updateCount'),
                      backgroundColor: const Color(0xFFE8541E),
                      child: const AppIcon(AppGlyph.bell, color: Colors.white, size: 26),
                    ),
                  ),
                  if (store.session case final session?)
                    Tooltip(
                      message: 'Profil',
                      child: InkResponse(
                        key: const Key('home-profile'),
                        radius: 22,
                        onTap: () => _openProfile(context, store, session),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4),
                          child: AppIcon(AppGlyph.person, color: Colors.white, size: 26),
                        ),
                      ),
                    ),
                  _menu(context, store),
                ],
              ),
            ),
            Expanded(
              child: Entrance(
                play: entrance,
                from: 0.04,
                delay: const Duration(milliseconds: 250),
                child: RefreshIndicator(
                  onRefresh: store.refresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    // The bottom bar is drawn over the page (see HomeShell).
                    padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
                    children: [
                      if (store.online == false) _OfflineBanner(store: store),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (store.lastRead != null) _ContinueReading(lastRead: store.lastRead!),
                            const QuizHomeCard(),
                            _MachineFolders(store: store),
                            const SizedBox(height: 20),
                            ..._toolSections(),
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
      ),
    );
  }

  Widget _menu(BuildContext context, AppStore store, {Color iconColor = Colors.white}) {
    return PopupMenuButton<String>(
      tooltip: 'Lainnya',
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      icon: Icon(Icons.more_vert, color: iconColor),
      onSelected: (value) => switch (value) {
        'report' => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReportScreen())),
        'employees' => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EmployeesScreen())),
        'stats' => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StatsScreen())),
        'errors' => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ErrorReportsScreen())),
        'theme' => _chooseTheme(context, store),
        'quiz' => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QuizAdminScreen())),
        'quiz_stats' => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QuizStatsScreen())),
        'cetok' => showDialog<void>(context: context, builder: (_) => const _CetokDataDialog()),
        'profile' => _openProfile(context, store, store.session!),
        _ => _editServer(context, store),
      },
      itemBuilder: (_) => [
        if (store.session case final session?)
          PopupMenuItem(
            value: 'profile',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session.name,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                Text(
                  [
                    'NRP ${session.nrp}',
                    if (session.admin) 'Admin' else if (session.quizAdmin) 'Admin kuis',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                if (session.sections.isNotEmpty)
                  Text(
                    [
                      'Section ${session.sections.map(titleCase).join(', ')}',
                      if (session.department.isNotEmpty) titleCase(session.department),
                    ].join(' · '),
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
              ],
            ),
          ),
        if (store.session?.admin ?? false)
          const PopupMenuItem(value: 'employees', child: Text('Kelola karyawan')),
        if (store.session?.admin ?? false)
          const PopupMenuItem(value: 'stats', child: Text('Statistik pemakaian')),
        if (store.session?.admin ?? false)
          const PopupMenuItem(value: 'errors', child: Text('Laporan error')),
        if (store.session?.managesQuiz ?? false)
          const PopupMenuItem(value: 'quiz', child: Text('Kelola soal quiz')),
        // Admins find the quiz numbers in Statistik pemakaian, tab Quiz.
        if (store.session case Session(quizAdmin: true, admin: false))
          const PopupMenuItem(value: 'quiz_stats', child: Text('Statistik quiz')),
        // Penilaian Nyel AI is in Statistik pemakaian, tab Nyel AI (Anas, 3 Nov 2026).
        if (store.session?.admin ?? false)
          const PopupMenuItem(value: 'cetok', child: Text('Data Cetok Online')),
        const PopupMenuItem(value: 'theme', child: Text('Tampilan (terang / gelap)')),
        const PopupMenuItem(value: 'report', child: Text('Laporan masalah')),
        if (store.session?.admin ?? false)
          const PopupMenuItem(value: 'server', child: Text('Alamat server')),
      ],
    );
  }

  Future<void> _chooseTheme(BuildContext context, AppStore store) async {
    final mode = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Tampilan'),
        children: [
          for (final (value, label) in const [
            ('system', 'Ikuti pengaturan HP'),
            ('light', 'Terang'),
            ('dark', 'Gelap'),
          ])
            ListTile(
              leading: Icon(
                store.themeMode == value ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: AppColors.navy,
              ),
              title: Text(label, style: _optionStyle),
              onTap: () => Navigator.pop(context, value),
            ),
        ],
      ),
    );
    if (mode != null) store.setThemeMode(mode);
  }

  Future<void> _openProfile(BuildContext context, AppStore store, Session session) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (profile) => ProfileScreen(
          session: session,
          onLogout: () => _logout(profile, store, leave: true),
        ),
      ),
    );
  }

  Future<void> _logout(BuildContext context, AppStore store, {bool leave = false}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keluar dari akun?'),
        content: const Text('Manual yang sudah diunduh tetap tersimpan'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    if (leave && context.mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    await store.signOut();
  }

  Future<void> _editServer(BuildContext context, AppStore store) async {
    final controller = TextEditingController(text: store.serverUrl);
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Alamat server'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://pub-xxxx.r2.dev'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (url != null) await store.setServerUrl(url);
  }
}

/// Home's ⋮ menu (profile, admin pages, Tampilan, Laporan masalah), for the
/// web page on a wide screen, whose top bar is white.
class HomeMenuButton extends StatelessWidget {
  const HomeMenuButton({super.key});

  @override
  Widget build(BuildContext context) =>
      const HomeScreen(onOpenSearch: _none)._menu(context, StoreScope.of(context), iconColor: AppColors.ink);
}

/// Opens the profile page (with Keluar), as Home's person icon does.
Future<void> openProfile(BuildContext context) {
  final store = StoreScope.read(context);
  return const HomeScreen(onOpenSearch: _none)._openProfile(context, store, store.session!);
}

/// Asks, then logs out.
Future<void> confirmLogout(BuildContext context) =>
    const HomeScreen(onOpenSearch: _none)._logout(context, StoreScope.read(context));

void _none() {}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.greySoft,
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Icon(Icons.cloud_off, size: 18, color: AppColors.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  store.lastError ?? 'Tidak ada koneksi internet',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
                Text(
                  'Manual yang sudah diunduh tetap bisa dibuka',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
          TextButton(onPressed: store.refresh, child: const Text('Coba lagi')),
        ],
      ),
    );
  }
}

/// The navy top of Home: logo, "Selamat siang, Anas", the bell and menu,
/// and the search box that opens the Cari tab. For an NRP with several
/// sections the line under the name is the section shown ("Wheel ▾"), and
/// tapping the logo or name opens [pickSection].
class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.section,
    required this.onPickSection,
    required this.onSearch,
    required this.actions,
  });

  final String? name;
  final String? section;
  final VoidCallback onPickSection;
  final VoidCallback onSearch;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 10, 16, 18),
      decoration: const BoxDecoration(
        color: AppColors.header,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      key: const Key('home-brand'),
                      onTap: section == null ? null : onPickSection,
                      borderRadius: BorderRadius.circular(16),
                      highlightColor: Colors.white.withValues(alpha: .10),
                      splashColor: Colors.white.withValues(alpha: .14),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(2, 2, 10, 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                              child: ClipOval(child: Image.asset('assets/images/logo.png')),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // "My" white, "Manual" in the app's orange.
                                  Text.rich(
                                    TextSpan(
                                      text: 'My',
                                      children: [
                                        TextSpan(
                                          text: 'Manual',
                                          style: TextStyle(color: AppColors.orange),
                                        ),
                                      ],
                                    ),
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                      height: 1.2,
                                    ),
                                  ),
                                  if (section case final s?)
                                    Row(
                                      key: const Key('home-section'),
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            titleCase(s),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 12, color: AppColors.headerMuted),
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        const AppIcon(AppGlyph.chevronDown, size: 16, color: AppColors.headerMuted),
                                      ],
                                    )
                                  else
                                    Text(
                                      greeting(name),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12, color: AppColors.headerMuted),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ...actions,
            ],
          ),
          const SizedBox(height: 14),
          Material(
            color: AppColors.dark ? const Color(0x1AFFFFFF) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const Key('home-search'),
              borderRadius: BorderRadius.circular(12),
              onTap: onSearch,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: [
                    AppIcon(AppGlyph.search, size: 20, color: AppColors.dark ? AppColors.headerMuted : const Color(0xFF6B7178)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Cari manual, part number, kode error',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: AppColors.dark ? AppColors.headerMuted : const Color(0xFF6B7178)),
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
}

/// The "Pilih section" sheet: each of the NRP's sections with its Home
/// folders, the shown one ticked. Picking another switches Home and says so.
Future<void> pickSection(BuildContext context, AppStore store) async {
  final current = store.homeSection;
  final picked = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Pilih section',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink),
              ),
            ),
            for (final section in store.sections)
              _SectionRow(
                section: section,
                folders: [
                  for (final m in Machine.ordered([
                    for (final u in store.units)
                      if (u.section == section) u,
                  ]))
                    titleCase(m.label),
                ].join(', '),
                selected: section == current,
                onTap: () => Navigator.pop(context, section),
              ),
          ],
        ),
      ),
    ),
  );
  if (picked == null || picked == current || !context.mounted) return;
  store.setHomeSection(picked);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(AppSnackBar(content: Text('Section ${titleCase(picked)}')));
}

class _SectionRow extends StatelessWidget {
  const _SectionRow({required this.section, required this.folders, required this.selected, required this.onTap});

  final String section;
  final String folders;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? AppColors.navySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: Key('section-$section'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                AppIcon(AppGlyph.section, size: 22, color: AppColors.navy),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titleCase(section),
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink),
                      ),
                      if (folders.isNotEmpty)
                        Text(
                          folders,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                    ],
                  ),
                ),
                if (selected) AppIcon(AppGlyph.check, size: 20, color: AppColors.navy),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Selamat siang, Anas" from the time of day and the login name (its
/// first word, AHMAD -> Ahmad).
String greeting(String? name, [DateTime? now]) {
  final hour = (now ?? DateTime.now()).hour;
  final part = switch (hour) {
    < 4 => 'malam',
    < 11 => 'pagi',
    < 15 => 'siang',
    < 18 => 'sore',
    _ => 'malam',
  };
  final first = (name ?? '').trim().split(RegExp(r'\s+')).first;
  if (first.isEmpty) return 'Selamat $part';
  return 'Selamat $part, ${first[0].toUpperCase()}${first.substring(1).toLowerCase()}';
}

class _ContinueReading extends StatelessWidget {
  const _ContinueReading({required this.lastRead});

  final LastRead lastRead;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final file = store.fileByKey(lastRead.fileKey);
    // A manual read online can only be continued while online.
    if (file == null || (store.localManual(file.key) == null && store.online != true)) {
      return const SizedBox.shrink();
    }
    final progress = file.pages == 0 ? 0.0 : lastRead.page / file.pages;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Material(
        color: AppColors.header,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openViewer(context, file, page: lastRead.page),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                // The unit's machine picture, like in its folder.
                Container(
                  width: 52,
                  height: 40,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                  child: UnitIcon(unitId: file.unitId, width: 46, height: 34),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Lanjutkan membaca',
                        style: TextStyle(color: Color(0xFFF5B26B), fontSize: 11, fontWeight: FontWeight.w500),
                      ),
                      Text(
                        [file.title, 'hlm ${lastRead.page}'].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3,
                          color: AppColors.orange,
                          backgroundColor: const Color(0xFF3A5582),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right, color: AppColors.headerMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The home screen's folders, two to a row: the kelompok folders of the
/// NRP's section (EXCAVATOR and BULLDOZER for Track; HD, DT, GRADER for
/// Wheel), plus LAINNYA when a unit fits none. An NRP with several sections
/// picks one from the header ([pickSection]).
class _MachineFolders extends StatelessWidget {
  const _MachineFolders({required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final units = store.homeUnits;
    final machines = Machine.ordered(units);
    Widget card(Machine machine) => _FolderCard(
      machine: machine,
      units: [
        for (final u in units)
          if (u.machine == machine) u,
      ],
      store: store,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _HomeLabel('Dokumen teknis'),
        for (var i = 0; i < machines.length; i += 2)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: card(machines[i])),
                  const SizedBox(width: 12),
                  Expanded(child: i + 1 < machines.length ? card(machines[i + 1]) : const SizedBox.shrink()),
                ],
              ),
            ),
          ),
        if (units.isEmpty && store.online == null)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: ExcavatorLoader(label: 'Memuat daftar unit…'),
          )
        else if (units.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              store.online == false
                  ? 'Perlu koneksi internet untuk mengambil daftar manual'
                  : 'Belum ada manual di server',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ),
      ],
    );
  }
}

/// A Home section title: Dokumen teknis, Monitoring, Fitur lainnya.
class _HomeLabel extends StatelessWidget {
  const _HomeLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
      child: Text(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink)),
    );
  }
}

/// The type of the Home folder names (Excavator, Bulldozer).
TextStyle get homeTitleStyle => TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink);

/// EXCAVATOR -> Excavator; short codes stay capitals (HD, DT).
String titleCase(String label) => label.length <= 3
    ? label.toUpperCase() // a code such as HD or DT
    : '${label[0].toUpperCase()}${label.substring(1).toLowerCase()}';

class _FolderCard extends StatelessWidget {
  const _FolderCard({required this.machine, required this.units, required this.store});

  final Machine machine;
  final List<Unit> units;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final keys = {for (final u in units) for (final f in store.filesOf(u)) f.key};
    final updates = store.unseenUpdates.where((u) => keys.contains(u.file.key)).length;
    return AppCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => MachineScreen(machine: machine)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The machine picture fills the top of the card.
          Stack(
            children: [
              // The picture stands on a plain grey tile, as in the unit lists.
              Container(
                height: 104,
                width: double.infinity,
                color: AppColors.field,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    Positioned(
                      left: 30,
                      right: 30,
                      bottom: 12,
                      child: Container(
                        height: 9,
                        decoration: const BoxDecoration(
                          borderRadius: BorderRadius.all(Radius.elliptical(60, 5)),
                          boxShadow: [BoxShadow(color: Color(0x29101828), blurRadius: 5)],
                        ),
                      ),
                    ),
                    Padding(padding: const EdgeInsets.only(bottom: 8), child: MachineIcon(machine, width: 124)),
                  ],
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
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titleCase(machine.label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: homeTitleStyle,
                      ),
                      Text(
                        units.isEmpty ? 'belum ada model' : '${units.length} model',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Monitoring (Cetok Online, DIM, Daily Check), then Fitur lainnya
/// (Konversi satuan, APL), each a row of small cards.
List<Widget> _toolSections() => const [
      _HomeLabel('Monitoring'),
      _TileRow(convert: false),
      SizedBox(height: 20),
      _HomeLabel('Fitur lainnya'),
      _TileRow(convert: true),
    ];

/// Small tool cards in one row of three, icon on top, name below.
class _TileRow extends StatelessWidget {
  const _TileRow({required this.convert});

  final bool convert;

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      if (convert)
        _ToolTile(
          key: const Key('tool-convert'),
          icon: const ToolIcon.gauge(),
          title: 'Konversi satuan',
          onTap: () => openConvert(context),
        ),
      if (convert)
        _ToolTile(
          key: const Key('tool-apl'),
          icon: const ToolIcon.sheet(),
          title: 'APL',
          onTap: () => openApl(context),
        )
      else ...[
        _ToolTile(
          key: const Key('tool-cetok'),
          icon: const ToolIcon.box(),
          title: 'Cetok Online',
          onTap: () => openCetok(context),
        ),
        if (StoreScope.of(context).seesInspection)
          _ToolTile(
            key: const Key('tool-inspection'),
            icon: const ToolIcon.clipboard(),
            title: 'DIM',
            onTap: () => openInspection(context),
          ),
        _ToolTile(
          key: const Key('tool-daily-check'),
          icon: const ToolIcon.checklist(),
          title: 'Daily Check',
          onTap: () => openDailyCheck(context),
        ),
      ],
    ];
    const perRow = 3;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < perRow; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: i < tiles.length ? tiles[i] : const SizedBox()),
          ],
        ],
      ),
    );
  }
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({super.key, required this.icon, required this.title, required this.onTap});

  final Widget icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
      child: Column(
        children: [
          SizedBox.square(dimension: 40, child: FittedBox(child: icon)),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.ink, height: 1.3),
          ),
        ],
      ),
    );
  }
}

/// Choices in the dialogs, written like the ⋮ menu's items (Material's
/// default list text is larger and spaced out).
const _optionStyle = TextStyle(fontFamily: 'Poppins', fontSize: 15, letterSpacing: 0.1);
const _optionNote = TextStyle(fontFamily: 'Poppins', fontSize: 13, letterSpacing: 0, height: 1.35);

/// Admins only: whether Cetok Online shows every location or hides some,
/// for every phone at once (kept on the MyManual server, no app update).
class _CetokDataDialog extends StatefulWidget {
  const _CetokDataDialog();

  @override
  State<_CetokDataDialog> createState() => _CetokDataDialogState();
}

class _CetokDataDialogState extends State<_CetokDataDialog> {
  late bool _all = StoreScope.read(context).cetok.showAll;
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    final store = StoreScope.read(context);
    final session = store.session;
    if (session == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await store.auth.setAppConfig(session, cetokAll: _all);
    } on AuthException catch (e) {
      if (e.code == 'refresh' && await store.renewSession() != null) return _save();
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
      return;
    }
    store.cetok.showAll = _all;
    unawaited(store.cetok.refresh());
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Data Cetok Online'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RadioGroup<bool>(
            groupValue: _all,
            onChanged: (v) => setState(() => _all = v ?? _all),
            child: const Column(
              children: [
                RadioListTile(
                  value: false,
                  contentPadding: EdgeInsets.zero,
                  title: Text('Sebagian', style: _optionStyle),
                  subtitle: Text('LOGISTIK, FABRIKASI, LAYDOWN, TRACKINDO (seperti cetok-online)', style: _optionNote),
                ),
                RadioListTile(
                  value: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('Semua lokasi', style: _optionStyle),
                  subtitle: Text('Tanpa filter (seperti stock-spareparts)', style: _optionNote),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text('Berlaku untuk semua device', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(fontSize: 13, color: AppColors.danger)),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Simpan')),
      ],
    );
  }
}

