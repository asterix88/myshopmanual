/// Kuis: the quiz hub (streak header, today's quiz, links to Quiz per unit,
/// Leaderboard and reminders). The other quiz pages live under `quiz_hub/`:
///
/// - `home_card.dart`            the quiz card on Home
/// - `units_screen.dart`         Quiz per unit
/// - `leaderboard_screen.dart`   Leaderboard page (period tabs, list)
/// - `leaderboard_widgets.dart`  podium, "kejar" card, rows, streak badge
/// - `avatar_picker_screen.dart` choosing an avatar
/// - `reminder_settings.dart`    quiz reminder time and switches
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../quiz.dart';
import '../quiz_reminders.dart' show quizDayOf, quizMotivation;
import '../theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import '../widgets/quiz_widgets.dart';
import 'desktop/layout.dart';
import 'desktop/top_bar.dart';
import 'quiz_admin_screen.dart';
import 'quiz_hub/leaderboard_screen.dart';
import 'quiz_hub/reminder_settings.dart';
import 'quiz_hub/units_screen.dart';
import 'quiz_screen.dart';
import 'shell.dart';

export 'quiz_hub/home_card.dart' show QuizHomeCard;
export 'quiz_hub/units_screen.dart' show QuizUnitsScreen, quizUnitsRoute;

/// The Quiz page: streak this week, rank, XP, leaderboard and Quiz per unit.
class QuizHubScreen extends StatefulWidget {
  const QuizHubScreen({super.key, this.client});

  final http.Client? client;

  @override
  State<QuizHubScreen> createState() => _QuizHubScreenState();
}

class _QuizHubScreenState extends State<QuizHubScreen> {
  late final http.Client _client = widget.client ?? http.Client();
  late final QuizApi _api = QuizApi(StoreScope.read(context), _client);
  QuizHome? _home = QuizApi.lastHome;
  Board? _board;
  Object? _error;

  @override
  void initState() {
    super.initState();
    QuizApi.changed.addListener(_load);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    QuizApi.changed.removeListener(_load);
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final home = await _api.home();
      final board = await _api.leaderboard();
      if (mounted) {
        setState(() {
          _home = home;
          _board = board;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = _home;
    final store = StoreScope.of(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: QuizBar(
        title: 'Quiz',
        trailing: (store.session?.managesQuiz ?? false)
            ? IconButton(
                tooltip: 'Kelola soal',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QuizAdminScreen())),
                icon: AppIcon(AppGlyph.pencil, color: QuizBar.foreground(context), size: 20),
              )
            : null,
      ),
      body: home == null
          ? (_error == null
              ? const Center(child: CircularProgressIndicator())
              : EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: 'Gagal memuat quiz',
                  message: 'Periksa koneksi internet',
                  action: FilledButton(onPressed: _load, child: const Text('Coba lagi')),
                ))
          : RefreshIndicator(onRefresh: _load, child: isDesktop(context) ? _wide(home) : _narrow(home)),
    );
  }

  /// Phone: the navy streak header, then the cards below it.
  Widget _narrow(QuizHome home) {
    return ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 8),
      children: [
        _StreakHeader(home: home, onDark: true),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(child: _Stats(home: home)),
              const SizedBox(height: 12),
              _rows(home),
              // Reminders are phone notifications; a browser can't show them.
              if (!kIsWeb) ...[
                const SizedBox(height: 20),
                QuizReminderSettings(home: home),
              ],
              const SizedBox(height: 12),
              _Record(home: home),
            ],
          ),
        ),
      ],
    );
  }

  /// The web on a PC: streak and numbers on the left, where to go next on
  /// the right.
  Widget _wide(QuizHome home) {
    return PageWidth(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _StreakHeader(home: home, onDark: false),
                          Divider(height: 1, color: AppColors.divider),
                          _Stats(home: home),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _Record(home: home),
                  ],
                ),
              ),
              const SizedBox(width: 24),
              Expanded(child: _rows(home)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rows(QuizHome home) {
    return AppCard(
      child: Column(
        children: [
          if (!home.done && home.questions > 0)
            _HubRow(
              glyph: AppGlyph.quiz,
              title: home.daily == 'lanjutkan' ? 'Lanjutkan quiz harian' : 'Mulai quiz harian',
              subtitle: '10 soal · ${quizMotivation(home.day.isEmpty ? quizDayOf(DateTime.now()) : home.day)}',
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QuizPlayScreen())),
            ),
          _HubRow(
            glyph: AppGlyph.trophy,
            title: 'Leaderboard',
            subtitle: _boardLine(),
            onTap: () => Navigator.of(context).push(leaderboardRoute()),
          ),
          _HubRow(
            glyph: AppGlyph.unit,
            title: 'Quiz per unit',
            subtitle: '10 soal per model',
            onTap: () => Navigator.of(context).push(quizUnitsRoute()),
            last: true,
          ),
        ],
      ),
    );
  }

  String _boardLine() {
    final board = _board;
    final dept = StoreScope.read(context).session?.department ?? '';
    final name = dept.isEmpty ? 'Departemen' : titleCaseWords(dept);
    final me = board?.me;
    if (board == null || me == null) return name;
    if (me.rank <= 1) return '$name · posisi 1';
    final above = board.rows.where((r) => r.rank == me.rank - 1).firstOrNull;
    if (above == null) return name;
    return '$name · ${above.xp - me.xp + 1} XP lagi ke posisi ${above.rank}';
  }
}

String titleCaseWords(String s) =>
    s.toLowerCase().split(' ').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

class _StreakHeader extends StatelessWidget {
  const _StreakHeader({required this.home, required this.onDark});

  final QuizHome home;

  /// On the phone's navy band; otherwise at the top of a white card.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: onDark ? AppColors.navyFill : null,
      padding: EdgeInsets.fromLTRB(16, onDark ? 4 : 16, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flame(size: 48, look: home.streak > 0 ? FlameLook.done : FlameLook.off, onDark: onDark, live: true),
              const SizedBox(width: 12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Streak ${home.streak} hari',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: onDark ? Colors.white : AppColors.ink),
                    ),
                    Text(
                      home.done ? 'Quiz hari ini selesai' : 'Belum quiz hari ini',
                      style: TextStyle(fontSize: 12, color: onDark ? const Color(0xBFFFFFFF) : AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          StreakWeek(day: home.day, lastDaily: home.lastDaily, streak: home.streak, onDark: onDark, size: 30),
        ],
      ),
    );
  }
}

/// Peringkat, XP minggu and Dikuasai side by side.
class _Stats extends StatelessWidget {
  const _Stats({required this.home});

  final QuizHome home;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        children: [
          _HubStat(home.rankWeek > 0 ? '${home.rankWeek}' : '-', 'Peringkat'),
          VerticalDivider(width: 1, indent: 12, endIndent: 12, color: AppColors.line),
          _HubStat('${home.xpWeek}', 'XP minggu'),
          VerticalDivider(width: 1, indent: 12, endIndent: 12, color: AppColors.line),
          _HubStat('${home.mastered}', 'Dikuasai'),
        ],
      ),
    );
  }
}

class _Record extends StatelessWidget {
  const _Record({required this.home});

  final QuizHome home;

  @override
  Widget build(BuildContext context) {
    return Text(
      'Rekor streak ${home.bestStreak} hari · Total ${home.xpTotal} XP',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12, color: AppColors.muted),
    );
  }
}

class _HubStat extends StatelessWidget {
  const _HubStat(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Column(
            children: [
              Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.navy)),
              Text(label, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ],
          ),
        ),
      );
}

class _HubRow extends StatelessWidget {
  const _HubRow({required this.glyph, required this.title, required this.subtitle, required this.onTap, this.last = false});

  final AppGlyph glyph;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: AppColors.divider))),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: AppColors.navySoft, borderRadius: BorderRadius.circular(12)),
              child: Center(child: AppIcon(glyph, size: 22)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(subtitle, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}
