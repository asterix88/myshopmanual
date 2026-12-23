import 'package:flutter/material.dart';

import '../../auth.dart';
import '../../store.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/tool_icons.dart';
import '../daily_check_screen.dart';
import '../home_menu.dart';
import '../shell.dart';
import 'layout.dart';
import 'tool_pages.dart';

part 'side_menu_items.dart';

/// The web page's navy side menu: the five tabs, Fitur lainnya in groups,
/// the admin pages, and who is logged in. Closed, it shrinks to a rail of
/// icons, with the ☰ button in the same place.
class DesktopSideMenu extends StatelessWidget {
  const DesktopSideMenu({
    super.key,
    required this.current,
    required this.page,
    required this.onSelect,
    required this.onPage,
    required this.onAction,
    required this.openGroup,
    required this.onGroup,
    required this.open,
    required this.onToggle,
    required this.onRailGroup,
  });

  /// The tab in view, unless [page] is open.
  final DesktopTab current;

  /// The id of the open [ToolPage], if any.
  final String? page;
  final ValueChanged<DesktopTab> onSelect;
  final ValueChanged<ToolPage> onPage;

  /// Runs what is not a page (Daily Check's site, a dialog) on the page in view.
  final void Function(Future<void> Function(BuildContext)) onAction;

  /// The one Fitur lainnya group showing its pages, if any.
  final MenuGroup? openGroup;
  final ValueChanged<MenuGroup> onGroup;

  /// Whether the whole menu shows; otherwise a narrow rail of icons.
  final bool open;
  final VoidCallback onToggle;

  /// A group's icon on the rail: opens the menu at that group.
  final ValueChanged<MenuGroup> onRailGroup;

  static const double openWidth = 240;
  static const double railWidth = 74;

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
        if (ToolPages.admin(admin) case final page?)
          _pageItem(page, glyph: _adminGlyph(admin), label: admin.label)
        else
          _MenuItem(
            key: Key('side-admin/${admin.slug}'),
            glyph: _adminGlyph(admin),
            label: admin.label,
            sub: true,
            onTap: () => onAction(admin.open),
          ),
    ],
    MenuGroup.quiz => [
      _pageItem(ToolPages.quiz, glyph: AppGlyph.flame, label: 'Quiz harian'),
      _pageItem(ToolPages.leaderboard, glyph: AppGlyph.trophy, label: 'Leaderboard'),
    ],
    MenuGroup.tools => [_pageItem(ToolPages.convert, icon: const ToolIcon.gauge(size: 26), label: 'Konversi satuan')],
    MenuGroup.monitoring => [
      _pageItem(ToolPages.cetok, icon: const ToolIcon.box(size: 26), label: 'Cetok Online'),
      if (store.seesInspection) _pageItem(ToolPages.inspection, icon: const ToolIcon.clipboard(size: 26), label: 'DIM'),
      _MenuItem(
        key: const Key('side-daily-check'),
        tool: const ToolIcon.checklist(size: 26),
        label: 'Daily Check',
        sub: true,
        onTap: () => onAction(openDailyCheck),
      ),
      _pageItem(ToolPages.apl, icon: const ToolIcon.sheet(size: 26), label: 'APL'),
    ],
  };

  /// A group's header, and its pages below it while it is open.
  List<Widget> _group(MenuGroup group, AppStore store) => [
    _GroupHeader(
      key: Key('side-group-${group.name}'),
      group: group,
      open: group == openGroup,
      onTap: () => onGroup(group),
    ),
    _Expand(
      open: group == openGroup,
      child: Padding(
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
    ),
  ];

  static AppGlyph _adminGlyph(AdminPage page) => switch (page) {
    AdminPage.employees => AppGlyph.person,
    AdminPage.stats || AdminPage.quizStats => AppGlyph.stats,
    AdminPage.errors => AppGlyph.flag,
    AdminPage.quiz => AppGlyph.quiz,
    AdminPage.cetok => AppGlyph.stack,
    AdminPage.manuals => AppGlyph.upload,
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
    return _Slide(open: open, panel: _panel, rail: _rail);
  }

  Widget _panel(BuildContext context) {
    final store = StoreScope.of(context);
    final session = store.session;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                _MenuButton(key: const Key('side-close'), onTap: onToggle),
                const SizedBox(width: 4),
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
          if (session != null) _UserBox(session: session, onProfile: () => onPage(ToolPages.profile)),
        ],
      ),
    );
  }

  /// The closed menu: the same icons in the same rows, names on hover.
  Widget _rail(BuildContext context) {
    final session = StoreScope.of(context).session;
    final pageGroup = page == null ? null : MenuGroup.of(page!);
    _RailItem groupItem(MenuGroup group) => _RailItem(
      key: Key('rail-group-${group.name}'),
      glyph: group.glyph,
      label: group.label,
      selected: group == pageGroup,
      onTap: () => onRailGroup(group),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _MenuButton(key: const Key('side-open'), onTap: onToggle),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final (tab, glyph, label) in _tabs)
                  _RailItem(
                    key: Key('rail-${tab.name}'),
                    glyph: glyph,
                    label: label,
                    selected: page == null && tab == current,
                    onTap: () => onSelect(tab),
                  ),
                const _SectionLabel(''),
                for (final group in MenuGroup.features) groupItem(group),
                if (AdminPage.forSession(session).isNotEmpty) ...[
                  const SizedBox(height: 12),
                  groupItem(MenuGroup.admin),
                ],
              ],
            ),
          ),
        ],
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

  /// The group holding the page with [ToolPage.id]; none for the profile.
  static MenuGroup? of(String pageId) => switch (pageId.split('/').first) {
    'quiz' => quiz,
    'konversi' => tools,
    'cetok' || 'dim' || 'apl' => monitoring,
    'admin' => admin,
    _ => null,
  };

  final String label;
  final AppGlyph glyph;
}
