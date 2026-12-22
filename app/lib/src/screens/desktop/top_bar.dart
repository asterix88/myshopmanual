import 'package:flutter/material.dart';

import '../../store.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../home_menu.dart';
import '../shell.dart';
import '../updates_screen.dart';
import 'layout.dart';

/// White bar over every web page: back (on a pushed page), title (or
/// [leading]), the search box that opens Cari, the page's own [actions],
/// the update bell and the ⋮ menu. [bottom] (tabs) sits under it.
class DesktopTopBar extends StatelessWidget implements PreferredSizeWidget {
  const DesktopTopBar({super.key, this.title, this.leading, this.actions = const [], this.bottom, this.onBack});

  final String? title;
  final Widget? leading;
  final List<Widget> actions;
  final PreferredSizeWidget? bottom;

  /// Replaces going back a page, e.g. to ask before leaving a quiz.
  final VoidCallback? onBack;

  static const double height = 64;

  @override
  Size get preferredSize => Size.fromHeight(height + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final bar = Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: bottom == null ? Border(bottom: BorderSide(color: AppColors.line)) : null,
      ),
      child: Row(
        children: [
          if (onBack != null || Navigator.canPop(context))
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: IconButton(
                tooltip: 'Kembali',
                onPressed: onBack ?? () => Navigator.maybePop(context),
                color: AppColors.ink,
                icon: const BackButtonIcon(),
              ),
            ),
          if (leading != null)
            leading!
          else if (title != null)
            Text(title!, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink)),
          const SizedBox(width: 24),
          const Expanded(child: _SearchBox()),
          const SizedBox(width: 16),
          ...actions,
          const _UpdatesBell(),
          HomeMenu(iconColor: AppColors.ink),
        ],
      ),
    );
    final tabs = bottom;
    if (tabs == null) return bar;
    return Material(
      color: AppColors.surface,
      shape: Border(bottom: BorderSide(color: AppColors.line)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          bar,
          Align(alignment: Alignment.centerLeft, child: tabs),
        ],
      ),
    );
  }
}

/// Looks like a search field; opens the Cari tab.
class _SearchBox extends StatelessWidget {
  const _SearchBox();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Material(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: const Key('top-search'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => DesktopNav.maybeOf(context)?.select(DesktopTab.search),
            child: SizedBox(
              height: 42,
              child: Row(
                children: [
                  const SizedBox(width: 14),
                  AppIcon(AppGlyph.search, size: 18, color: AppColors.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Cari part number, kode error, komponen',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens Update manual; the badge counts the updates not seen yet.
class _UpdatesBell extends StatelessWidget {
  const _UpdatesBell();

  @override
  Widget build(BuildContext context) {
    final updates = StoreScope.of(context).unseenUpdates.length;
    return IconButton(
      tooltip: updates == 0 ? 'Update manual' : 'Update manual, $updates baru',
      onPressed: () => Navigator.of(context).push(updatesRoute()),
      icon: Badge(
        isLabelVisible: updates > 0,
        label: Text('$updates'),
        backgroundColor: const Color(0xFFE8541E),
        child: AppIcon(AppGlyph.bell, size: 24, color: AppColors.ink),
      ),
    );
  }
}

/// A page's bar: the app's [AppBar] on a phone, [DesktopTopBar] on the web
/// on a PC. [title] names the page on both.
class PageBar extends StatelessWidget implements PreferredSizeWidget {
  const PageBar({super.key, required this.title, this.actions = const [], this.bottom});

  final String title;
  final List<Widget> actions;
  final PreferredSizeWidget? bottom;

  /// The phone keeps the app's usual bar height; the web uses the top bar's
  /// in both layouts, as the height can't depend on the window width here.
  static double get _barHeight => onWeb ? DesktopTopBar.height : kToolbarHeight;

  @override
  Size get preferredSize => Size.fromHeight(_barHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    if (isDesktop(context)) return DesktopTopBar(title: title, actions: actions, bottom: bottom);
    return AppBar(
      toolbarHeight: _barHeight,
      title: Text(title),
      actions: actions,
      bottom: bottom,
    );
  }
}

/// A page's content on the web on a PC: from the left edge, at most
/// [maxWidth] wide, so every page lines up the same. Unchanged on a phone.
class PageWidth extends StatelessWidget {
  const PageWidth({super.key, required this.child, this.maxWidth = 1088});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (!isDesktop(context)) return child;
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
    );
  }
}
