import 'package:flutter/material.dart';

import '../../store.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/tool_icons.dart';
import '../apl_screen.dart';
import '../cetok_screen.dart';
import '../chat_screen.dart';
import '../convert_screen.dart';
import '../daily_check_screen.dart';
import '../home_screen.dart';
import '../inspection_screen.dart';
import '../quiz_hub/leaderboard_screen.dart';
import '../quiz_hub_screen.dart';
import '../search_screen.dart';
import '../service_screen.dart';
import '../shell.dart';
import '../specs_screen.dart';
import 'desktop_home.dart';
import 'layout.dart';

/// The web page: the website layout from [desktopMinWidth] up, the phone
/// app's below (a narrow window, a phone's browser).
class ResponsiveHome extends StatelessWidget {
  const ResponsiveHome({super.key, this.entrance = false});

  final bool entrance;

  @override
  Widget build(BuildContext context) => MediaQuery.sizeOf(context).width >= desktopMinWidth
      ? const DesktopShell()
      : HomeShell(entrance: entrance);
}

/// The web page on a wide screen: a navy side menu in place of the phone's
/// bottom bar, and the page beside it. Each tab keeps its own page stack,
/// so a unit or Cetok opened from the menu keeps the menu in view.
class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  DesktopTab _tab = DesktopTab.home;
  int _aiAsks = 0;

  /// The side menu starts hidden; the ☰ button shows and hides it.
  bool _menuOpen = false;

  /// Open groups of Fitur lainnya.
  final Set<_Group> _openGroups = {_Group.monitoring};
  final _navigators = {for (final t in DesktopTab.values) t: GlobalKey<NavigatorState>()};

  void _select(DesktopTab tab) {
    if (tab == _tab) {
      // The tab's first page again, like a website's menu link.
      _navigators[tab]!.currentState?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() => _tab = tab);
  }

  /// Cetok, DIM, Daily Check and Konversi open over the current tab.
  void _openTool(Future<void> Function(BuildContext) open) {
    final context = _navigators[_tab]!.currentContext;
    if (context != null) open(context);
  }

  Widget _page(DesktopTab tab) => switch (tab) {
    DesktopTab.home => const DesktopHome(),
    DesktopTab.search => const _Column(width: 1280, child: SearchScreen()),
    DesktopTab.chat => const _Column(width: 860, child: ChatScreen()),
    DesktopTab.specs => const _Column(width: 1040, child: SpecsScreen()),
    DesktopTab.service => const _Column(width: 1040, child: ServiceScreen()),
  };

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    if (store.aiAsks != _aiAsks) {
      // "Tanya nyel AI" on a page: show the chat with the question in it.
      _aiAsks = store.aiAsks;
      _tab = DesktopTab.chat;
    }
    return DesktopNav(
      select: _select,
      current: _tab,
      child: Scaffold(
        body: Row(
          children: [
            if (_menuOpen)
              _SideMenu(
                current: _tab,
                onSelect: _select,
                onTool: _openTool,
                openGroups: _openGroups,
                onGroup: (group) => setState(() {
                  if (!_openGroups.remove(group)) _openGroups.add(group);
                }),
                onClose: () => setState(() => _menuOpen = false),
              )
            else
              _MenuRail(onOpen: () => setState(() => _menuOpen = true)),
            Expanded(
              child: IndexedStack(
                index: _tab.index,
                children: [
                  for (final tab in DesktopTab.values)
                    ExcludeFocus(
                      excluding: tab != _tab,
                      child: TickerMode(
                        enabled: tab == _tab,
                        child: Navigator(
                          key: _navigators[tab],
                          onGenerateRoute: (_) => PageRouteBuilder<void>(
                            pageBuilder: (_, _, _) => _page(tab),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A phone page centred in a column of [width] on a grey page, so text lines
/// and cards keep a readable length on a wide screen.
class _Column extends StatelessWidget {
  const _Column({required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.background,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.symmetric(vertical: BorderSide(color: AppColors.line)),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _SideMenu extends StatelessWidget {
  const _SideMenu({
    required this.current,
    required this.onSelect,
    required this.onTool,
    required this.openGroups,
    required this.onGroup,
    required this.onClose,
  });

  final DesktopTab current;
  final ValueChanged<DesktopTab> onSelect;
  final void Function(Future<void> Function(BuildContext)) onTool;
  final Set<_Group> openGroups;
  final ValueChanged<_Group> onGroup;
  final VoidCallback onClose;

  Future<void> _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  /// The pages of each Fitur lainnya group.
  List<_MenuItem> _items(_Group group, AppStore store) => switch (group) {
    _Group.quiz => [
      _MenuItem(
        key: const Key('side-quiz'),
        glyph: AppGlyph.flame,
        label: 'Quiz harian',
        sub: true,
        onTap: () => onTool((c) => _push(c, const QuizHubScreen())),
      ),
      _MenuItem(
        key: const Key('side-leaderboard'),
        glyph: AppGlyph.trophy,
        label: 'Leaderboard',
        sub: true,
        onTap: () => onTool((c) => _push(c, const LeaderboardScreen())),
      ),
    ],
    _Group.tools => [
      _MenuItem(
        key: const Key('side-convert'),
        tool: const ToolIcon.gauge(size: 26),
        label: 'Konversi satuan',
        sub: true,
        onTap: () => onTool(openConvert),
      ),
    ],
    _Group.monitoring => [
      _MenuItem(
        key: const Key('side-cetok'),
        tool: const ToolIcon.box(size: 26),
        label: 'Cetok Online',
        sub: true,
        onTap: () => onTool(openCetok),
      ),
      if (store.seesInspection)
        _MenuItem(
          key: const Key('side-inspection'),
          tool: const ToolIcon.clipboard(size: 26),
          label: 'DIM',
          sub: true,
          onTap: () => onTool(openInspection),
        ),
      _MenuItem(
        key: const Key('side-daily-check'),
        tool: const ToolIcon.checklist(size: 26),
        label: 'Daily Check',
        sub: true,
        onTap: () => onTool(openDailyCheck),
      ),
      _MenuItem(
        key: const Key('side-apl'),
        tool: const ToolIcon.sheet(size: 26),
        label: 'APL',
        sub: true,
        onTap: () => onTool(openApl),
      ),
    ],
  };

  static const _tabs = [
    (DesktopTab.home, AppGlyph.home, 'Home'),
    (DesktopTab.search, AppGlyph.search, 'Cari'),
    (DesktopTab.chat, AppGlyph.nyel, 'nyel AI'),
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
                      TextSpan(text: 'Manual', style: TextStyle(color: Color(0xFFF08A1C))),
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
                    selected: tab == current,
                    onTap: () => onSelect(tab),
                  ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 18, 12, 6),
                  child: Text(
                    'FITUR LAINNYA',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: Color(0xFF8FA2BF),
                    ),
                  ),
                ),
                for (final group in _Group.values) ...[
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
                ],
              ],
            ),
          ),
          if (session != null)
            Container(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x24FFFFFF)))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onTool(openProfile),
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
                      ? Center(child: AppIcon(glyph!, size: sub ? 20 : 22, color: selected ? Colors.white : AppColors.headerMuted, accent: AppColors.orange))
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
enum _Group {
  quiz('Quiz', AppGlyph.flame),
  tools('Tools', AppGlyph.gauge),
  monitoring('Monitoring', AppGlyph.monitoring);

  const _Group(this.label, this.glyph);

  final String label;
  final AppGlyph glyph;
}

/// A Fitur lainnya group: tap to show or hide its pages.
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({super.key, required this.group, required this.open, required this.onTap});

  final _Group group;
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
                child: Center(child: AppIcon(group.glyph, size: 22, color: color, accent: AppColors.orange)),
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
class _MenuRail extends StatelessWidget {
  const _MenuRail({required this.onOpen});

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
