part of 'side_menu.dart';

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
            padding: EdgeInsets.symmetric(horizontal: 10, vertical: sub ? 3 : 4),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: sub ? 24 : 30,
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
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
              AnimatedRotation(
                turns: open ? 0.25 : 0,
                duration: _motion,
                curve: Curves.easeOutCubic,
                child: const AppIcon(AppGlyph.chevronRight, size: 18, color: Color(0xFF8FA2BF)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The ☰ button that shows or hides the side menu.
class _MenuButton extends StatelessWidget {
  const _MenuButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // No tooltip: it would cover the first item below.
    // As wide as a rail icon's box, so ☰ sits on the same line as the icons.
    return SizedBox(
      width: DesktopSideMenu.railWidth - 24,
      height: 44,
      child: Semantics(
        label: 'Menu',
        button: true,
        child: IconButton(
          onPressed: onTap,
          icon: const AppIcon(AppGlyph.menu, size: 24, color: Colors.white),
        ),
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
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: Color(0xFF8FA2BF)),
      ),
    );
  }
}

/// How long the menu and its groups take to open or close.
const _motion = Duration(milliseconds: 220);

/// Grows and shrinks the menu between its two widths. The whole menu stays
/// laid out at full width while it moves, so nothing inside reflows: its
/// names fade in once there is room for them and fade out before the rail
/// of icons takes over.
class _Slide extends StatefulWidget {
  const _Slide({required this.open, required this.panel, required this.rail});

  final bool open;
  final WidgetBuilder panel;
  final WidgetBuilder rail;

  @override
  State<_Slide> createState() => _SlideState();
}

class _SlideState extends State<_Slide> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: _motion, value: widget.open ? 1 : 0);
  late final _width = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  late final _names = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.35, 1, curve: Curves.easeOut),
  );

  @override
  void didUpdateWidget(_Slide old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) widget.open ? _controller.forward() : _controller.reverse();
  }

  @override
  void dispose() {
    _width.dispose();
    _names.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Container(
        width: DesktopSideMenu.railWidth + (DesktopSideMenu.openWidth - DesktopSideMenu.railWidth) * _width.value,
        decoration: const BoxDecoration(color: AppColors.header),
        clipBehavior: Clip.hardEdge,
        child: _controller.isDismissed
            ? widget.rail(context)
            : OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: DesktopSideMenu.openWidth,
                maxWidth: DesktopSideMenu.openWidth,
                child: FadeTransition(opacity: _names, child: widget.panel(context)),
              ),
      ),
    );
  }
}

/// A group's pages: slide open below its header, and close the same way.
class _Expand extends StatelessWidget {
  const _Expand({required this.open, required this.child});

  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedAlign(
        duration: _motion,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        heightFactor: open ? 1 : 0,
        child: AnimatedOpacity(
          duration: _motion,
          opacity: open ? 1 : 0,
          // Closed pages take no keyboard focus.
          child: ExcludeFocus(excluding: !open, child: child),
        ),
      ),
    );
  }
}

/// A tab or group on the closed menu: the icon only, its name on hover.
class _RailItem extends StatelessWidget {
  const _RailItem({super.key, required this.glyph, required this.label, required this.selected, required this.onTap});

  final AppGlyph glyph;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: _HoverLabel(
        label: label,
        child: Material(
          color: selected ? const Color(0x1FFFFFFF) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            hoverColor: const Color(0x14FFFFFF),
            onTap: onTap,
            child: SizedBox(
              width: DesktopSideMenu.railWidth - 24,
              height: 38,
              child: Center(
                child: AppIcon(
                  glyph,
                  size: 22,
                  color: selected ? Colors.white : AppColors.headerMuted,
                  accent: AppColors.orange,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows [label] to the right of [child] while the mouse is over it.
class _HoverLabel extends StatefulWidget {
  const _HoverLabel({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  State<_HoverLabel> createState() => _HoverLabelState();
}

class _HoverLabelState extends State<_HoverLabel> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _portal.show(),
      onExit: (_) => _portal.hide(),
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (_) => Align(
          alignment: Alignment.topLeft,
          child: CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.centerRight,
            followerAnchor: Alignment.centerLeft,
            offset: const Offset(22, 0),
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: const Color(0xFF1F2328), borderRadius: BorderRadius.circular(6)),
                child: Text(widget.label, style: const TextStyle(fontSize: 12, color: Colors.white)),
              ),
            ),
          ),
        ),
        child: CompositedTransformTarget(link: _link, child: widget.child),
      ),
    );
  }
}

/// Who is logged in: tap for the profile; the icon beside it logs out.
class _UserBox extends StatelessWidget {
  const _UserBox({required this.session, required this.onProfile});

  final Session session;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(top: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0x24FFFFFF))),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onProfile,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                      ['NRP ${session.nrp}', if (session.sections.isNotEmpty) session.sections.join(', ')].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: AppColors.headerMuted),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _HoverLabel(
            label: 'Keluar',
            child: IconButton(
              key: const Key('side-logout'),
              onPressed: () => confirmLogout(context),
              hoverColor: const Color(0x14FFFFFF),
              icon: AppIcon(AppGlyph.logout, size: 20, color: AppColors.headerMuted, accent: AppColors.orange),
            ),
          ),
        ],
      ),
    );
  }
}
