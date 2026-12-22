import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth.dart';
import '../diagnostics.dart';
import '../theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import 'desktop/top_bar.dart';
import 'home_screen.dart' show titleCase;

/// Saweria page for supporting the app (from Anas, 28 Nov 2026).
const saweriaUrl = 'https://saweria.co/mymanual';

/// Up to two initials of [name] for the round profile badge.
String initials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  if (words.length == 1) return words.first.substring(0, 1).toUpperCase();
  return (words[0][0] + words[1][0]).toUpperCase();
}

/// Round navy badge with the employee's initials (Profil page).
class ProfileBadge extends StatelessWidget {
  const ProfileBadge({super.key, required this.name, this.size = 56});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.navyFill),
      child: Text(
        initials(name),
        style: TextStyle(fontSize: size * .4, fontWeight: FontWeight.w600, color: Colors.white, height: 1),
      ),
    );
  }
}

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.session, required this.onLogout});

  final Session session;
  final VoidCallback onLogout;

  Future<void> _openSaweria(BuildContext context) async {
    final ok = await launchUrl(Uri.parse(saweriaUrl), mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const AppSnackBar(content: Text('Saweria tidak bisa dibuka')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = session.admin
        ? 'Admin'
        : session.quizAdmin
            ? 'Admin kuis'
            : 'Mekanik';
    final meta = <(String, String)>[
      ('NRP', session.nrp),
      if (session.sections.isNotEmpty) ('Section', session.sections.map(titleCase).join(', ')),
      if (session.department.isNotEmpty) ('Departemen', titleCase(session.department)),
      ('Peran', role),
    ];
    return Scaffold(
      appBar: const PageBar(title: 'Profil'),
      body: PageWidth(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ProfileBadge(name: session.name),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          session.name,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: AppColors.divider),
                  for (final (label, value) in meta)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 96,
                            child: Text(label, style: TextStyle(fontSize: 13, color: AppColors.muted)),
                          ),
                          Expanded(
                            child: Text(value, style: TextStyle(fontSize: 13, color: AppColors.ink)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const SectionLabel('Dukung MyManual'),
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: AppColors.orangeSoft, borderRadius: BorderRadius.circular(12)),
                        child: const AppIcon(AppGlyph.heart),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Dukungan dipakai untuk biaya server dan Nyel AI',
                          style: TextStyle(fontSize: 13, color: AppColors.inkSoft, height: 1.45),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    key: const Key('saweria'),
                    onPressed: () => _openSaweria(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.orange,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('Dukung lewat Saweria', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        SizedBox(width: 8),
                        AppIcon(AppGlyph.external, size: 18, color: Colors.white),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            AppCard(
              onTap: onLogout,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  AppIcon(AppGlyph.logout, size: 22, color: AppColors.danger, accent: AppColors.danger),
                  const SizedBox(width: 12),
                  Text('Keluar', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.danger)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Center(child: Text(versionLabel, style: TextStyle(fontSize: 12, color: AppColors.faint))),
          ],
        ),
      ),
    );
  }
}
