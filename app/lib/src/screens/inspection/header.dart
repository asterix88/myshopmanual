part of '../inspection_screen.dart';

// The navy header: title, last update, section tabs and the model filter button.

class _Header extends StatelessWidget {
  const _Header({
    required this.subtitle,
    required this.sheetUrl,
    required this.sections,
    required this.section,
    required this.openCounts,
    required this.onSection,
    required this.search,
    required this.onSearch,
    required this.view,
    required this.onView,
    required this.loading,
    required this.onRefresh,
  });

  final String subtitle;
  final String sheetUrl;
  final List<String> sections;
  final String section;
  final Map<String, int> openCounts;
  final ValueChanged<String> onSection;
  final TextEditingController search;
  final VoidCallback onSearch;

  /// Waktu, Jadwal or Model: the three icons next to the search box.
  final _View view;
  final ValueChanged<_View> onView;

  /// Reads the sheet again. A button on the web version, where a mouse
  /// can't pull the list down; the app pulls.
  final bool loading;
  final VoidCallback onRefresh;

  Future<void> _openSheet(BuildContext context) async {
    if (sheetUrl.isEmpty) return;
    final ok = await launchUrl(Uri.parse(sheetUrl), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok && context.mounted) showError(context, 'Spreadsheet tidak bisa dibuka di HP ini');
  }

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.dark;
    final muted = dark ? AppColors.headerMuted : const Color(0xFF6B7178);
    return Container(
      color: _headerNavy,
      padding: EdgeInsets.fromLTRB(8, MediaQuery.paddingOf(context).top + 8, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // A first page (the web side menu opens it) has nothing to go back to.
              if (Navigator.canPop(context))
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                  color: Colors.white,
                  tooltip: 'Kembali',
                )
              else
                const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Daily Inspection',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600, height: 1.2),
                    ),
                    Text(subtitle, style: const TextStyle(color: _headerSoft, fontSize: 12)),
                  ],
                ),
              ),
              if (kIsWeb)
                IconButton(
                  key: const Key('inspection-refresh'),
                  tooltip: 'Muat ulang',
                  onPressed: loading ? null : onRefresh,
                  icon: loading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.refresh_rounded, size: 22),
                  color: Colors.white,
                ),
              if (sheetUrl.isNotEmpty)
                Material(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    key: const Key('inspection-sheet-link'),
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _openSheet(context),
                    child: const SizedBox(
                      height: 32,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(8, 0, 10, 0),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.language_rounded, size: 15, color: Colors.white),
                            SizedBox(width: 6),
                            Text('Sheet', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                            SizedBox(width: 4),
                            Icon(Icons.north_east_rounded, size: 14, color: Color(0xFFF08A1C)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (sections.length > 1) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    for (final s in sections)
                      Expanded(
                        child: GestureDetector(
                          key: Key('inspection-tab-$s'),
                          onTap: () => onSection(s),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: s == section ? Colors.white : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text.rich(
                              TextSpan(children: [
                                TextSpan(text: sectionLabel(s)),
                                TextSpan(
                                  text: '  ${openCounts[s] ?? 0}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: s == section ? const Color(0xFFB42318) : _headerSoft,
                                  ),
                                ),
                              ]),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: s == section ? _headerNavy : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Row(
              children: [
                Expanded(
                  child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              // Like Home's search: white in light mode, see-through on the
              // navy header in dark mode.
              decoration: BoxDecoration(color: dark ? const Color(0x1AFFFFFF) : Colors.white, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, size: 20, color: muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('inspection-search'),
                      controller: search,
                      onChanged: (_) => onSearch(),
                      textInputAction: TextInputAction.search,
                      style: TextStyle(fontSize: 13, color: dark ? Colors.white : const Color(0xFF1F2328)),
                      cursorColor: dark ? Colors.white : null,
                      decoration: InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        filled: false,
                        hintText: 'Cari unit / temuan',
                        hintStyle: TextStyle(fontSize: 13, color: dark ? AppColors.headerMuted : const Color(0xFFA3A8AF)),
                      ),
                    ),
                  ),
                  if (search.text.isNotEmpty)
                    GestureDetector(
                      onTap: () {
                        search.clear();
                        onSearch();
                      },
                      child: Icon(Icons.close_rounded, size: 18, color: muted),
                    ),
                ],
              ),
                  ),
                ),
                const SizedBox(width: 8),
                _ViewToggle(view: view, onView: onView),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Waktu (newest first), Jadwal (today's units) and Model: three icons in
/// one pill on the navy header, the chosen one on white (mockup v31, K5).
class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.view, required this.onView});

  final _View view;
  final ValueChanged<_View> onView;

  @override
  Widget build(BuildContext context) => Container(
        height: 44,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final v in _View.values)
              Semantics(
                button: true,
                selected: v == view,
                label: v.label,
                child: GestureDetector(
                  key: Key('inspection-view-${v.name}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onView(v),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: v == view ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Tooltip(
                      message: v.label,
                      child: AppIcon(v.glyph, size: 20, color: v == view ? _headerNavy : Colors.white),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.text, this.icon, this.danger = false, this.onClose});

  final String text;
  final IconData? icon;
  final bool danger;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final fg = danger ? AppColors.danger : AppColors.amber;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: danger ? AppColors.danger.withValues(alpha: 0.1) : AppColors.amberSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon ?? Icons.error_outline_rounded, size: 16, color: fg),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 12, color: fg))),
          if (onClose != null)
            GestureDetector(onTap: onClose, child: Icon(Icons.close_rounded, size: 16, color: fg)),
        ],
      ),
    );
  }
}

class _ModelButton extends StatelessWidget {
  const _ModelButton({required this.label, required this.active, required this.onTap});

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? Colors.white : AppColors.ink;
    return Material(
      color: active ? AppColors.navy : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: active ? AppColors.navy : AppColors.border),
      ),
      child: InkWell(
        key: const Key('inspection-model-filter'),
        customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        onTap: onTap,
        child: SizedBox(
          height: 36,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.filter_list_rounded, size: 18, color: fg),
                const SizedBox(width: 6),
                Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: 'Model: '),
                    TextSpan(text: label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ]),
                  style: TextStyle(fontSize: 13, color: fg),
                ),
                const SizedBox(width: 4),
                Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
