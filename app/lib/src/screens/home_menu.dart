import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../auth.dart';
import '../store.dart';
import '../theme.dart';
import 'employees_screen.dart';
import 'error_reports_screen.dart';
import 'home_screen.dart' show titleCase;
import 'manage/manage_screen.dart';
import 'profile_screen.dart';
import 'quiz_admin_screen.dart';
import 'report_screen.dart';
import 'shell.dart';
import 'stats/quiz_stats_screen.dart';
import 'stats_screen.dart';

/// The admin pages, in the order the ⋮ menu and the web side menu list them.
/// [shownTo] decides who sees each one.
enum AdminPage {
  // Uploading PDFs needs a computer: only on the web page.
  manuals('Kelola manual', 'kelola-manual'),
  employees('Kelola karyawan', 'karyawan'),
  stats('Statistik pemakaian', 'statistik'),
  errors('Laporan error', 'error'),
  quiz('Kelola soal quiz', 'soal-quiz'),
  // Admins find the quiz numbers in Statistik pemakaian, tab Quiz.
  quizStats('Statistik quiz', 'statistik-quiz'),
  cetok('Data Cetok Online', 'data-cetok');

  const AdminPage(this.label, this.slug);

  final String label;

  /// The page's name in the web version's address: /admin/karyawan.
  final String slug;

  bool shownTo(Session session) => switch (this) {
    AdminPage.quiz => session.managesQuiz,
    AdminPage.quizStats => session.quizAdmin && !session.admin,
    AdminPage.manuals => session.admin && kIsWeb,
    _ => session.admin,
  };

  /// The admin page itself; Data Cetok Online is a dialog, not a page.
  Widget? get screen => switch (this) {
    AdminPage.manuals => const ManageScreen(),
    AdminPage.employees => const EmployeesScreen(),
    AdminPage.stats => const StatsScreen(),
    AdminPage.errors => const ErrorReportsScreen(),
    AdminPage.quiz => const QuizAdminScreen(),
    AdminPage.quizStats => const QuizStatsScreen(),
    AdminPage.cetok => null,
  };

  Future<void> open(BuildContext context) => switch (screen) {
    final page? => _push(context, page),
    null => showDialog<void>(context: context, builder: (_) => const _CetokDataDialog()),
  };

  /// The pages this session may open.
  static List<AdminPage> forSession(Session? session) => session == null
      ? const []
      : [
          for (final page in values)
            if (page.shownTo(session)) page,
        ];
}

Future<void> _push(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

/// Home's ⋮ menu: profile, admin pages, Tampilan, Laporan masalah.
class HomeMenu extends StatelessWidget {
  const HomeMenu({super.key, this.iconColor = Colors.white});

  /// White on the phone's navy header, dark on the web page's white bar.
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final session = store.session;
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Lainnya',
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      icon: Icon(Icons.more_vert, color: iconColor),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        if (session != null)
          PopupMenuItem(
            value: () => openProfile(context),
            child: _ProfileItem(session: session),
          ),
        for (final page in AdminPage.forSession(session))
          PopupMenuItem(value: () => page.open(context), child: Text(page.label)),
        PopupMenuItem(value: () => _chooseTheme(context, store), child: const Text('Tampilan (terang / gelap)')),
        PopupMenuItem(value: () => _push(context, const ReportScreen()), child: const Text('Laporan masalah')),
        if (session?.admin ?? false)
          PopupMenuItem(value: () => _editServer(context, store), child: const Text('Alamat server')),
      ],
    );
  }
}

/// The first ⋮ item: who is logged in.
class _ProfileItem extends StatelessWidget {
  const _ProfileItem({required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          session.name,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        Text(
          ['NRP ${session.nrp}', if (session.admin) 'Admin' else if (session.quizAdmin) 'Admin kuis'].join(' · '),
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
    );
  }
}

/// The profile page, which has Keluar.
Widget profileScreen(BuildContext context) {
  final session = StoreScope.read(context).session!;
  return ProfileScreen(session: session, onLogout: () => confirmLogout(context, leave: true));
}

/// Opens the profile page.
Future<void> openProfile(BuildContext context) {
  if (StoreScope.read(context).session == null) return Future.value();
  return _push(context, profileScreen(context));
}

/// Asks, then logs out. [leave] closes the pages opened over Home first.
Future<void> confirmLogout(BuildContext context, {bool leave = false}) async {
  final store = StoreScope.read(context);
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

Future<void> _chooseTheme(BuildContext context, AppStore store) async {
  final mode = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (context) => _ThemeSheet(current: store.themeMode),
  );
  if (mode != null) store.setThemeMode(mode);
}

/// Tampilan: three cards side by side, each with a small picture of the
/// app in that mode. A tap picks it and closes the sheet.
class _ThemeSheet extends StatelessWidget {
  const _ThemeSheet({required this.current});

  final String current;

  static const _choices = [
    ('light', 'Terang'),
    ('dark', 'Gelap'),
    ('system', 'Ikuti HP'),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tampilan', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink)),
            const SizedBox(height: 16),
            Row(
              children: [
                for (final (i, (value, label)) in _choices.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(
                    child: _ThemeChoice(
                      key: Key('theme-$value'),
                      mode: value,
                      label: label,
                      selected: current == value,
                      onTap: () => Navigator.pop(context, value),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({super.key, required this.mode, required this.label, required this.selected, required this.onTap});

  final String mode;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = switch (mode) {
      'light' => const _MiniHome(dark: false),
      'dark' => const _MiniHome(dark: true),
      // Light on the left, the same drawing dark on the right.
      _ => const Stack(
          fit: StackFit.expand,
          children: [
            _MiniHome(dark: false),
            ClipRect(clipper: _RightHalf(), child: _MiniHome(dark: true)),
          ],
        ),
    };
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            Container(
              height: 112,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: selected ? AppColors.navy : AppColors.border, width: selected ? 2 : 1),
              ),
              child: ClipRRect(borderRadius: BorderRadius.circular(9), child: preview),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (selected) ...[
                  Icon(Icons.check_circle, size: 16, color: AppColors.orange),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? AppColors.ink : AppColors.muted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RightHalf extends CustomClipper<Rect> {
  const _RightHalf();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(size.width / 2, 0, size.width, size.height);

  @override
  bool shouldReclip(_RightHalf oldClipper) => false;
}

/// A small drawing of Home: navy header, search bar, two cards. Its colours
/// are fixed, so each card shows its own mode whatever the app uses now.
class _MiniHome extends StatelessWidget {
  const _MiniHome({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    final background = dark ? const Color(0xFF111316) : const Color(0xFFF1F2F4);
    final card = dark ? const Color(0xFF1C1F24) : Colors.white;
    final line = dark ? const Color(0xFF3A3F47) : const Color(0xFFDADDE1);
    Widget bar(double width, Color color) =>
        Container(width: width, height: 5, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)));
    Widget tile() => Expanded(
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(6)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [bar(28, line), const SizedBox(height: 4), bar(18, line)],
            ),
          ),
        );
    return ColoredBox(
      color: background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            decoration: const BoxDecoration(
              color: AppColors.header,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(8)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(30, Colors.white),
                const SizedBox(height: 6),
                Container(
                  height: 10,
                  decoration: BoxDecoration(
                    color: dark ? const Color(0x1FFFFFFF) : Colors.white,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Row(children: [tile(), const SizedBox(width: 5), tile()]),
            ),
          ),
        ],
      ),
    );
  }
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
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Simpan')),
      ],
    ),
  );
  if (url != null) await store.setServerUrl(url);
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
