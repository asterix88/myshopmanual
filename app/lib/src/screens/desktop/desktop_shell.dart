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
/// so a unit opened from Home keeps the menu in view. A Fitur lainnya or
/// admin page opens in a slot of its own, in place of the tab.
class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  DesktopTab _tab = DesktopTab.home;
  int _aiAsks = 0;

  /// The Fitur lainnya, admin or profile page in view, over [_tab].
  ToolPage? _toolPage;
  /// A new key per page, so the next page starts a fresh page stack.
  var _toolNavigator = GlobalKey<NavigatorState>();

  /// The side menu starts hidden; the ☰ button shows and hides it.
  bool _menuOpen = false;

  /// Open groups of Fitur lainnya.
  final Set<MenuGroup> _openGroups = {MenuGroup.monitoring};
  final _navigators = {for (final t in DesktopTab.values) t: GlobalKey<NavigatorState>()};

  void _select(DesktopTab tab) {
    if (tab == _tab && _toolPage == null) {
      // The tab's first page again, like a website's menu link.
      _navigators[tab]!.currentState?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() {
      _tab = tab;
      _toolPage = null;
    });
  }

  void _openPage(ToolPage page) {
    if (page.id == _toolPage?.id) {
      _toolNavigator.currentState?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() {
      _toolPage = page;
      _toolNavigator = GlobalKey<NavigatorState>();
    });
  }

  /// Daily Check and the Cetok data dialog run on the page in view.
  void _runAction(Future<void> Function(BuildContext) open) {
    final context = (_toolPage == null ? _navigators[_tab]! : _toolNavigator).currentContext;
    if (context != null) open(context);
  }

  Widget _page(DesktopTab tab) => switch (tab) {
    DesktopTab.home => const DesktopHome(),
    DesktopTab.search => const _Column(width: 1280, child: SearchScreen()),
    DesktopTab.chat => const _Column(width: 860, child: ChatScreen()),
    DesktopTab.specs => const _Column(width: 1040, child: SpecsScreen()),
    DesktopTab.service => const _Column(width: 1040, child: ServiceScreen()),
  };

  /// The open [ToolPage] with its own page stack; a new page starts a new stack.
  Widget _toolSlot() {
    final page = _toolPage;
    if (page == null) return const SizedBox.shrink();
    return _Column(
      width: page.width,
      child: Navigator(
        key: _toolNavigator,
        onGenerateRoute: (_) => PageRouteBuilder<void>(pageBuilder: (context, _, _) => page.build(context)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    if (store.aiAsks != _aiAsks) {
      // "Tanya Nyel AI" on a page: show the chat with the question in it.
      _aiAsks = store.aiAsks;
      _tab = DesktopTab.chat;
      _toolPage = null;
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
                page: _toolPage?.id,
                onSelect: _select,
                onPage: _openPage,
                onAction: _runAction,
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
                index: _toolPage == null ? _tab.index : DesktopTab.values.length,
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
                  _toolSlot(),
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
