import 'package:flutter/material.dart';

import '../../store.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/tool_icons.dart';
import '../apl_screen.dart';
import '../cetok_screen.dart';
import '../convert_screen.dart';
import '../daily_check_screen.dart';
import '../home_menu.dart';
import '../inspection_screen.dart';
import '../quiz_hub/leaderboard_screen.dart';
import '../quiz_hub_screen.dart';
import '../shell.dart';
import 'layout.dart';

/// The web page's navy side menu: the five tabs, Fitur lainnya in groups,
/// the admin pages, and who is logged in.
class DesktopSideMenu extends StatelessWidget {
  const DesktopSideMenu({
    super.key,
    required this.current,
    required this.page,
    required this.onSelect,
    required this.onPage,
    required this.onAction,
    required this.openGroups,
    required this.onGroup,
    required this.onClose,
  });

  /// The tab in view, unless [page] is open.
  final DesktopTab current;

  /// The id of the open [ToolPage], if any.
  final String? page;
  final ValueChanged<DesktopTab> onSelect;
  final ValueChanged<ToolPage> onPage;

  /// Runs what is not a page (Daily Check's site, a dialog) on the page in view.
  final void Function(Future<void> Function(BuildContext)) onAction;
  final Set<MenuGroup> openGroups;
  final ValueChanged<MenuGroup> onGroup;
  final VoidCallback onClose;

  _MenuItem _pageItem(ToolPage tool, {AppGlyph? glyph, Widget? icon, required String label}) => _MenuItem(
    key: Key('side-${tool.id}'),
    glyph: glyph,
    tool: icon,
    label: label,
    sub: true,
    selected: page == tool.id,
    onTap: () => onPage(tool),
  );

  /// The pages of each Fitur lainnya group.
  List<_MenuItem> _items(MenuGroup group, AppStore store) => switch (group) {
    MenuGroup.admin => [
      for (final admin in AdminPage.forSession(store.session))
        if (admin.screen case final screen?)
          _pageItem(
            ToolPage('admin/${admin.name}', (_) => screen, width: 1280),
            glyph: _adminGlyph(admin),
            label: admin.label,
          )
        else
          _MenuItem(
            key: Key('side-admin/${admin.name}'),
            glyph: _adminGlyph(admin),
            label: admin.label,
            sub: true,
            onTap: () => onAction(admin.open),
          ),
    ],
    MenuGroup.quiz => [
      _pageItem(const ToolPage('quiz', _quiz, width: 960), glyph: AppGlyph.flame, label: 'Quiz harian'),
      _pageItem(
        const ToolPage('quiz/leaderboard', _leaderboard, width: 960),
        glyph: AppGlyph.trophy,
        label: 'Leaderboard',
      ),
    ],
    MenuGroup.tools => [
      _pageItem(
        const ToolPage('konversi', _convert, width: 720),
        icon: const ToolIcon.gauge(size: 26),
        label: 'Konversi satuan',
      ),
    ],
    MenuGroup.monitoring => [
      _pageItem(
        const ToolPage('cetok', _cetok, width: 1280),
        icon: const ToolIcon.box(size: 26),
        label: 'Cetok Online',
      ),
      if (store.seesInspection)
        _pageItem(
          const ToolPage('dim', _inspection, width: 1280),
          icon: const ToolIcon.clipboard(size: 26),
          label: 'DIM',
        ),
      _MenuItem(
        key: const Key('side-daily-check'),
        tool: const ToolIcon.checklist(size: 26),
        label: 'Daily Check',
        sub: true,
        onTap: () => onAction(openDailyCheck),
      ),
      _pageItem(const ToolPage('apl', _apl), icon: const ToolIcon.sheet(size: 26), label: 'APL'),
    ],
  };

  static Widget _quiz(BuildContext _) => const QuizHubScreen();
  static Widget _leaderboard(BuildContext _) => const LeaderboardScreen();
  static Widget _convert(BuildContext _) => const ConvertScreen();
  static Widget _cetok(BuildContext context) => cetokPage(StoreScope.read(context));
  static Widget _inspection(BuildContext _) => const InspectionScreen();
  static Widget _apl(BuildContext _) => const AplListScreen();

  /// A group's header, and its pages below it while it is open.
  List<Widget> _group(MenuGroup group, AppStore store) => [
    _GroupHeader(
      key: Key('side-group-${group.name}'),
      group: group,
      open: openGroups.contains(group),
      onTap: () => onGroup(group),
    ),
    if (openGroups.contains(group))
      Padding(
        padding: const EdgeInsets.only(left: 22),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(left: BorderSide(color: Color(0x24FFFFFF))),
          ),
          child: Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Column(children: _items(group, store)),
          ),
        ),
      ),
  ];

  static AppGlyph _adminGlyph(AdminPage page) => switch (page) {
    AdminPage.employees => AppGlyph.person,
    AdminPage.stats || AdminPage.quizStats => AppGlyph.stats,
    AdminPage.errors => AppGlyph.flag,
    AdminPage.quiz => AppGlyph.quiz,
    AdminPage.cetok => AppGlyph.stack,
  };

  static const _tabs = [
    (DesktopTab.home, AppGlyph.home, 'Home'),
    (DesktopTab.search, AppGlyph.search, 'Cari'),
    (DesktopTab.chat, AppGlyph.nyel, 'Nyel AI'),
    (DesktopTab.specs, AppGlyph.standar, 'Standar'),
    (DesktopTab.service, AppGlyph.servis, 'Servis'),
  ];

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final session = store.session;
    return Container(
      width: 240,
      color: AppColors.header,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 0, 8, 16),
            child: Row(
              children: [
                _MenuButton(key: const Key('side-close'), color: Colors.white, onTap: onClose),
                const SizedBox(width: 6),
                Container(
                  width: 34,
                  height: 34,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                  child: Image.asset('assets/images/logo.png'),
                ),
                const SizedBox(width: 10),
                const Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: 'My'),
                      TextSpan(
                        text: 'Manual',
                        style: TextStyle(color: Color(0xFFF08A1C)),
                      ),
                    ],
                  ),
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final (tab, glyph, label) in _tabs)
                  _MenuItem(
                    key: Key('side-${tab.name}'),
                    glyph: glyph,
                    label: label,
                    selected: page == null && tab == current,
                    onTap: () => onSelect(tab),
                  ),
                const _SectionLabel('FITUR LAINNYA'),
                for (final group in MenuGroup.features) ..._group(group, store),
                if (AdminPage.forSession(session).isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ..._group(MenuGroup.admin, store),
                ],
              ],
            ),
          ),
          if (session != null)
            Container(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0x24FFFFFF))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onPage(const ToolPage('profil', profileScreen, width: 960)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                        Text(
                          [
                            'NRP ${session.nrp}',
                            if (session.sections.isNotEmpty) session.sections.join(', '),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: AppColors.headerMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    key: const Key('side-logout'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0x4DFFFFFF)),
                      minimumSize: const Size.fromHeight(40),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => confirmLogout(context),
                    child: const Text('Keluar'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({
    super.key,
    this.glyph,
    this.tool,
    required this.label,
    this.selected = false,
    this.sub = false,
    required this.onTap,
  });

  /// An item inside a Fitur lainnya group: smaller icon and text.
  final bool sub;
  final AppGlyph? glyph;
  final Widget? tool;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? const Color(0x1FFFFFFF) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          hoverColor: const Color(0x14FFFFFF),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: sub ? 26 : 30,
                  child: glyph != null
                      ? Center(
                          child: AppIcon(
                            glyph!,
                            size: sub ? 20 : 22,
                            color: selected ? Colors.white : AppColors.headerMuted,
                            accent: AppColors.orange,
                          ),
                        )
                      : tool,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: sub ? 12.5 : 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? Colors.white : AppColors.headerMuted,
                    ),
                  ),
                ),
                if (selected)
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: AppColors.orange, shape: BoxShape.circle),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The groups of Fitur lainnya in the side menu.
enum MenuGroup {
  quiz('Quiz', AppGlyph.flame),
  tools('Tools', AppGlyph.gauge),
  monitoring('Monitoring', AppGlyph.monitoring),

  /// Admins only, below Fitur lainnya.
  admin('Admin', AppGlyph.person);

  /// The groups under FITUR LAINNYA.
  static const features = [quiz, tools, monitoring];

  const MenuGroup(this.label, this.glyph);

  final String label;
  final AppGlyph glyph;
}

/// A Fitur lainnya group: tap to show or hide its pages.
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({super.key, required this.group, required this.open, required this.onTap});

  final MenuGroup group;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = open ? Colors.white : AppColors.headerMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        hoverColor: const Color(0x14FFFFFF),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 30,
                child: Center(
                  child: AppIcon(group.glyph, size: 22, color: color, accent: AppColors.orange),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  group.label,
                  style: TextStyle(fontSize: 13, fontWeight: open ? FontWeight.w600 : FontWeight.w400, color: color),
                ),
              ),
              AppIcon(open ? AppGlyph.chevronDown : AppGlyph.chevronRight, size: 18, color: const Color(0xFF8FA2BF)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The ☰ button that shows or hides the side menu.
class _MenuButton extends StatelessWidget {
  const _MenuButton({super.key, required this.color, required this.onTap});

  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Menu',
      onPressed: onTap,
      icon: AppIcon(AppGlyph.menu, size: 24, color: color),
    );
  }
}

/// The hidden side menu: a narrow white strip with the ☰ button and the logo.
class DesktopMenuRail extends StatelessWidget {
  const DesktopMenuRail({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.line)),
      ),
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        children: [
          _MenuButton(key: const Key('side-open'), color: AppColors.header, onTap: onOpen),
          const SizedBox(height: 10),
          SizedBox.square(dimension: 30, child: Image.asset('assets/images/logo.png')),
        ],
      ),
    );
  }
}

/// A caps heading in the side menu, such as FITUR LAINNYA.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 18, 12, 6),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: Color(0xFF8FA2BF)),
      ),
    );
  }
}
