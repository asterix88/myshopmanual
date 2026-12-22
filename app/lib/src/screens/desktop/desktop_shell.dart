import 'dart:async';

import 'package:flutter/material.dart';

import '../../store.dart';
import '../../theme.dart';
import '../apl_screen.dart';
import '../chat_screen.dart';
import '../home_menu.dart' show AdminPage;
import '../quiz_hub_screen.dart' show quizUnitsRoute;
import '../search_screen.dart';
import '../service_screen.dart';
import '../shell.dart';
import '../specs_screen.dart';
import '../updates_screen.dart';
import '../viewer_screen.dart';
import 'desktop_home.dart';
import 'desktop_unit.dart';
import 'layout.dart';
import 'side_menu.dart';
import 'tool_pages.dart';
import 'web_address.dart';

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

class _DesktopShellState extends State<DesktopShell> with WidgetsBindingObserver {
  DesktopTab _tab = DesktopTab.home;
  int _aiAsks = 0;

  /// The Fitur lainnya, admin or profile page in view, over [_tab].
  ToolPage? _toolPage;

  /// A new key and observer per page, so the next page starts a fresh stack.
  var _toolNavigator = GlobalKey<NavigatorState>();
  late var _toolObserver = AddressObserver(_addressChanged);

  /// The side menu starts hidden; the ☰ button shows and hides it.
  bool _menuOpen = false;

  /// The Fitur lainnya group showing its pages: one at a time, so the menu
  /// fits a laptop screen. It starts with the group of the page in view.
  MenuGroup? _openGroup;
  final _navigators = {for (final t in DesktopTab.values) t: GlobalKey<NavigatorState>()};
  late final _observers = {for (final t in DesktopTab.values) t: AddressObserver(_addressChanged)};

  /// The address the browser opened with, until its page is open; a unit or
  /// manual in it may wait for the catalog.
  Uri? _start;
  String? _startQuery;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WebAddress.cover.addListener(_addressChanged);
    WebAddress.searchQuery.addListener(_addressChanged);
    WebAddress.pagePlace.addListener(_addressChanged);
    _start = WebAddress.takeStart();
    if (_start case final start? when start.path == '/cari') _startQuery = start.queryParameters['q'];
    WidgetsBinding.instance.addPostFrameCallback((_) => _openStart());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WebAddress.cover.removeListener(_addressChanged);
    WebAddress.searchQuery.removeListener(_addressChanged);
    WebAddress.pagePlace.removeListener(_addressChanged);
    super.dispose();
  }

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
    WebAddress.pagePlace.value = null;
    setState(() {
      _toolPage = page;
      // Opened from an address: the menu shows where the page is.
      if (MenuGroup.of(page.id) case final group?) _openGroup = group;
      _toolNavigator = GlobalKey<NavigatorState>();
      _toolObserver = AddressObserver(_addressChanged);
    });
  }

  /// The navigator of the page in view.
  GlobalKey<NavigatorState> get _current => _toolPage == null ? _navigators[_tab]! : _toolNavigator;

  /// The Cetok data dialog and Daily Check run on the page in view.
  void _runAction(Future<void> Function(BuildContext) open) {
    final context = _current.currentContext;
    if (context != null) open(context);
  }

  /// The browser's Back button: the page below inside the layout, then from
  /// a Fitur lainnya page or another tab to Home. The manual viewer and
  /// dialogs above the layout close first, by the app's own navigator.
  @override
  Future<bool> didPopRoute() async {
    if (!mounted || Navigator.of(context).canPop()) return false;
    if (await _current.currentState?.maybePop() ?? false) return true;
    if (_toolPage == null && _tab == DesktopTab.home) return false;
    setState(() {
      _toolPage = null;
      _tab = DesktopTab.home;
    });
    return true;
  }

  // ---- The address bar -------------------------------------------------

  bool _addressQueued = false;

  /// Shows the page's address after the frame, once per frame.
  void _addressChanged() {
    if (_addressQueued) return;
    _addressQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _addressQueued = false;
      if (mounted) WebAddress.show(_address());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  String _address() {
    if (WebAddress.cover.value case final cover?) return cover;
    if (_toolPage case final page?) return _toolObserver.address ?? WebAddress.pagePlace.value ?? page.address;
    return _observers[_tab]!.address ?? _tabAddress(_tab);
  }

  String _tabAddress(DesktopTab tab) {
    final unit = StoreScope.read(context).pickedUnitId;
    final query = WebAddress.searchQuery.value;
    return switch (tab) {
      DesktopTab.home => '/',
      DesktopTab.search => query.isEmpty ? '/cari' : '/cari?q=${Uri.encodeQueryComponent(query)}',
      DesktopTab.chat => '/nyel-ai',
      DesktopTab.specs => unit == null ? '/standar' : webPath(['standar', unit]),
      DesktopTab.service => unit == null ? '/servis' : webPath(['servis', unit]),
    };
  }

  /// Opens the page of the address the browser opened with. One that names a
  /// unit, manual or APL waits until the catalog's units are loaded.
  void _openStart() {
    final start = _start;
    if (start == null || !mounted) return;
    final store = StoreScope.read(context);
    if (_open(start, store) || store.catalog.units.isNotEmpty) _start = null;
  }

  /// Opens the page at [uri]; false when its unit, manual or APL is unknown.
  /// An address that names no page (or one this login may not see) is Home.
  bool _open(Uri uri, AppStore store) {
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return true;
    final rest = parts.skip(1).join('/');
    void pushOn(GlobalKey<NavigatorState> navigator, Route<void> route) =>
        WidgetsBinding.instance.addPostFrameCallback((_) => navigator.currentState?.push(route));
    switch (parts.first) {
      case 'cari':
        _select(DesktopTab.search);
      case 'nyel-ai':
        _select(DesktopTab.chat);
      case 'standar' || 'servis':
        if (rest.isNotEmpty) {
          if (store.unitById(rest) == null) return false;
          store.pickUnit(rest);
        }
        _select(parts.first == 'standar' ? DesktopTab.specs : DesktopTab.service);
      case 'unit':
        if (store.unitById(rest) == null) return false;
        pushOn(_navigators[DesktopTab.home]!, desktopUnitRoute(rest));
      case 'update':
        pushOn(_navigators[DesktopTab.home]!, updatesRoute());
      case 'baca':
        final file = store.fileByKey(rest);
        if (file == null) return false;
        unawaited(openViewer(context, file, page: int.tryParse(uri.queryParameters['hlm'] ?? '')));
      case 'apl' when rest.isNotEmpty:
        final entry = store.catalog.apl.where((e) => e.id == rest).firstOrNull;
        if (entry == null) return false;
        _openPage(ToolPages.apl);
        pushOn(_toolNavigator, aplDocRoute(entry, store));
      case 'admin' when parts.length > 1 && parts[1] == AdminPage.manuals.slug:
        if (store.session case final session? when !AdminPage.manuals.shownTo(session)) return true;
        // Kelola manual picks its unit once, from the catalog.
        if (store.units.isEmpty) return false;
        final place = parts.skip(2).join('/');
        _openPage(switch (place) {
          '' => ToolPages.manuals(),
          'sampah' => ToolPages.manuals(trash: true),
          _ => ToolPages.manuals(unitId: place),
        });
        if (place.isNotEmpty) WebAddress.pagePlace.value = webPath(parts);
      case 'quiz' when rest == 'unit':
        _openPage(ToolPages.quiz);
        pushOn(_toolNavigator, quizUnitsRoute());
      default:
        if (ToolPages.byId(parts.join('/'), store) case final page?) _openPage(page);
    }
    return true;
  }

  // ---- Layout ----------------------------------------------------------

  Widget _page(DesktopTab tab) => switch (tab) {
    DesktopTab.home => const DesktopHome(),
    DesktopTab.search => _Column(width: 1280, child: SearchScreen(initialQuery: _startQuery)),
    DesktopTab.chat => const _Column(width: 860, child: ChatScreen()),
    DesktopTab.specs => const _Column(width: 1040, child: SpecsScreen()),
    DesktopTab.service => const _Column(width: 1040, child: ServiceScreen()),
  };

  /// The open [ToolPage] with its own page stack.
  Widget _toolSlot() {
    final page = _toolPage;
    if (page == null) return const SizedBox.shrink();
    return _Column(
      width: page.width,
      child: Navigator(
        key: _toolNavigator,
        observers: [_toolObserver],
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
    // A unit or manual in the opening address may come with the catalog.
    if (_start != null) WidgetsBinding.instance.addPostFrameCallback((_) => _openStart());
    _addressChanged();
    return DesktopNav(
      select: _select,
      current: _tab,
      child: Scaffold(
        body: Row(
          children: [
            DesktopSideMenu(
              current: _tab,
              page: _toolPage?.id,
              onSelect: _select,
              onPage: _openPage,
              onAction: _runAction,
              openGroup: _openGroup,
              onGroup: (group) => setState(() => _openGroup = group == _openGroup ? null : group),
              open: _menuOpen,
              onToggle: () => setState(() => _menuOpen = !_menuOpen),
              onRailGroup: (group) => setState(() {
                _openGroup = group;
                _menuOpen = true;
              }),
            ),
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
                          observers: [_observers[tab]!],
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
