import 'dart:async';

import 'package:flutter/material.dart';

import '../auth.dart';
import '../store.dart';
import '../theme.dart';
import 'employees_screen.dart';
import 'error_reports_screen.dart';
import 'home_screen.dart' show titleCase;
import 'profile_screen.dart';
import 'quiz_admin_screen.dart';
import 'report_screen.dart';
import 'shell.dart';
import 'stats/quiz_stats_screen.dart';
import 'stats_screen.dart';

/// The admin pages, in the order the ⋮ menu and the web side menu list them.
/// [shownTo] decides who sees each one.
enum AdminPage {
  employees('Kelola karyawan'),
  stats('Statistik pemakaian'),
  errors('Laporan error'),
  quiz('Kelola soal quiz'),
  // Admins find the quiz numbers in Statistik pemakaian, tab Quiz.
  quizStats('Statistik quiz'),
  cetok('Data Cetok Online');

  const AdminPage(this.label);

  final String label;

  bool shownTo(Session session) => switch (this) {
    AdminPage.quiz => session.managesQuiz,
    AdminPage.quizStats => session.quizAdmin && !session.admin,
    _ => session.admin,
  };

  Future<void> open(BuildContext context) => switch (this) {
    AdminPage.employees => _push(context, const EmployeesScreen()),
    AdminPage.stats => _push(context, const StatsScreen()),
    AdminPage.errors => _push(context, const ErrorReportsScreen()),
    AdminPage.quiz => _push(context, const QuizAdminScreen()),
    AdminPage.quizStats => _push(context, const QuizStatsScreen()),
    AdminPage.cetok => showDialog<void>(context: context, builder: (_) => const _CetokDataDialog()),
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

/// Opens the profile page, which has Keluar.
Future<void> openProfile(BuildContext context) {
  final store = StoreScope.read(context);
  final session = store.session;
  if (session == null) return Future.value();
  return _push(context, ProfileScreen(session: session, onLogout: () => confirmLogout(context, leave: true)));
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
  final mode = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Tampilan'),
      children: [
        for (final (value, label) in const [('system', 'Ikuti pengaturan HP'), ('light', 'Terang'), ('dark', 'Gelap')])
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
