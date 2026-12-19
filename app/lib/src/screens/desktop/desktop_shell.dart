import 'package:flutter/material.dart';

import '../../theme.dart';
import '../chat_screen.dart';
import '../search_screen.dart';
import '../service_screen.dart';
import '../shell.dart';
import '../specs_screen.dart';
import 'desktop_home.dart';
import 'layout.dart';
import 'side_menu.dart';

/// The web page: the website layout from [desktopMinWidth] up, the phone
/// app's below (a narrow window, a phone's browser).
class ResponsiveHome extends StatelessWidget {
  const ResponsiveHome({super.key, this.entrance = false});

  final bool entrance;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= desktopMinWidth ? const DesktopShell() : HomeShell(entrance: entrance);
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
  final Set<MenuGroup> _openGroups = {MenuGroup.monitoring};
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
              DesktopSideMenu(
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
              DesktopMenuRail(onOpen: () => setState(() => _menuOpen = true)),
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
                          onGenerateRoute: (_) => PageRouteBuilder<void>(pageBuilder: (_, _, _) => _page(tab)),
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
