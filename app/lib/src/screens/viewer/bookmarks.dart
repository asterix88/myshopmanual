part of '../viewer_screen.dart';

// The bookmarks sheet (the PDF's own bookmarks plus the user's pages).

class _BookmarksSheet extends StatefulWidget {
  const _BookmarksSheet({
    required this.fileKey,
    required this.outline,
    required this.currentPage,
    required this.sectionFor,
    required this.onGo,
    this.panel = false,
  });

  /// Drawn as a fixed panel left of the pages (web, wide screen) instead of
  /// a sheet.
  final bool panel;

  final String fileKey;
  final ValueListenable<List<PdfOutlineNode>?> outline;
  final int currentPage;
  final String? Function(int page) sectionFor;
  final void Function(PdfDest? dest, int? page) onGo;

  @override
  State<_BookmarksSheet> createState() => _BookmarksSheetState();
}

class _BookmarksSheetState extends State<_BookmarksSheet> {
  int _tab = 0;
  final Set<PdfOutlineNode> _expanded = {};
  final _panelScroll = ScrollController();

  /// The bookmark the page being read belongs to (the deepest one), with
  /// its parents first; empty until the outline has loaded.
  List<PdfOutlineNode> _currentPath = const [];
  final _currentRowKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.outline.addListener(_onOutline);
    _showCurrent();
  }

  void _onOutline() => setState(_showCurrent);

  @override
  void didUpdateWidget(_BookmarksSheet old) {
    super.didUpdateWidget(old);
    // The side panel stays open while reading: follow the page.
    if (old.currentPage != widget.currentPage) _showCurrent();
  }

  @override
  void dispose() {
    widget.outline.removeListener(_onOutline);
    _panelScroll.dispose();
    super.dispose();
  }

  /// Opens the bookmarks around the page being read and scrolls its
  /// bookmark into view, so the reader sees at once where they are. Called
  /// before a build (initState, didUpdateWidget) or inside setState.
  void _showCurrent() {
    final outline = widget.outline.value;
    if (outline == null) return;
    final path = bookmarkPathTo(outline, widget.currentPage);
    // Still the same bookmark: leave the list where the reader put it.
    final moved = path.isNotEmpty && (_currentPath.isEmpty || !identical(path.last, _currentPath.last));
    _currentPath = path;
    if (path.length > 1) _expanded.addAll(path.sublist(0, path.length - 1));
    if (!moved) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent(outline));
  }

  /// Rows are built lazily, so first jump near the row by its index (rows
  /// are at least [_rowHeight] tall), then let the built row center itself.
  void _scrollToCurrent(List<PdfOutlineNode> outline) {
    if (!mounted || _tab != 0) return;
    final index = _visibleRows(outline).indexWhere((row) => identical(row.$1, _currentPath.last));
    final scroll = _listScroll;
    if (index < 0 || scroll == null || !scroll.hasClients) return;
    final position = scroll.position;
    scroll.jumpTo((index * _rowHeight - position.viewportDimension / 3).clamp(0, position.maxScrollExtent));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _currentRowKey.currentContext;
      if (row != null) Scrollable.ensureVisible(row, alignment: 0.3);
    });
  }

  static const _rowHeight = 46.0;

  /// The scroll controller of the outline list, from the sheet or panel.
  ScrollController? _listScroll;

  /// The outline as shown: each bookmark, then its children if opened.
  List<(PdfOutlineNode, int)> _visibleRows(List<PdfOutlineNode> outline) {
    final rows = <(PdfOutlineNode, int)>[];
    void walk(List<PdfOutlineNode> nodes, int depth) {
      for (final node in nodes) {
        rows.add((node, depth));
        if (_expanded.contains(node)) walk(node.children, depth + 1);
      }
    }

    walk(outline, 0);
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final mine = store.bookmarks[widget.fileKey] ?? const <int>[];
    if (widget.panel) return Padding(padding: const EdgeInsets.only(top: 16), child: _body(_panelScroll, mine));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scrollController) => _body(scrollController, mine),
    );
  }

  Widget _body(ScrollController scrollController, List<int> mine) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Penanda', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                Text('Daftar isi bawaan dari file PDF', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(value: 0, label: Text('Dari file')),
                ButtonSegment(value: 1, label: Text(widget.panel ? 'Tanda (${mine.length})' : 'Tanda saya (${mine.length})')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) {
                setState(() => _tab = s.first);
                // Back on the outline: show the current bookmark again.
                final outline = widget.outline.value;
                if (_tab == 0 && outline != null && _currentPath.isNotEmpty) {
                  WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent(outline));
                }
              },
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _tab == 0 ? _outlineList(scrollController) : _myList(scrollController, mine),
          ),
        ],
      );

  Widget _outlineList(ScrollController scrollController) => ValueListenableBuilder(
        valueListenable: widget.outline,
        builder: (context, outline, _) => outline == null
            ? const Center(child: ExcavatorLoader(label: 'Memuat daftar isi…'))
            : _outlineRows(outline, scrollController),
      );

  Widget _outlineRows(List<PdfOutlineNode> outline, ScrollController scrollController) {
    if (outline.isEmpty) {
      return const EmptyState(icon: Icons.toc, title: 'File ini tidak punya daftar isi bawaan');
    }
    final rows = _visibleRows(outline);
    _listScroll = scrollController;
    final current = _currentPath.isEmpty ? null : _currentPath.last;
    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final (node, depth) = rows[i];
        final isCurrent = identical(node, current);
        return Material(
          key: isCurrent ? _currentRowKey : null,
          color: isCurrent ? AppColors.navySoft : AppColors.surface,
          child: InkWell(
            onTap: () => widget.onGo(node.dest, null),
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: EdgeInsets.only(left: 8.0 + depth * 18, right: 4),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider))),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        node.title.trim(),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: depth == 0 || isCurrent ? FontWeight.w600 : FontWeight.w400,
                          color: isCurrent ? AppColors.navySoftInk : AppColors.ink,
                        ),
                      ),
                    ),
                  ),
                  if (node.dest != null)
                    Text('${node.dest!.pageNumber}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  if (node.children.isNotEmpty)
                    IconButton(
                      tooltip: _expanded.contains(node) ? 'Tutup' : 'Buka',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        if (!_expanded.remove(node)) _expanded.add(node);
                      }),
                      icon: Icon(_expanded.contains(node) ? Icons.expand_less : Icons.expand_more, size: 20),
                    )
                  else
                    const SizedBox(width: 12),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _myList(ScrollController scrollController, List<int> pages) {
    if (pages.isEmpty) {
      return const EmptyState(
        icon: Icons.bookmark_border,
        title: 'Belum ada tanda',
        message: 'Ketuk ikon pita untuk menandai halaman',
      );
    }
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        for (final page in pages)
          AppCard(
            onTap: () => widget.onGo(null, page),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.bookmark, color: AppColors.orange, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(widget.sectionFor(page) ?? 'Halaman $page',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                ),
                Text('hlm $page', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
      ].expand((w) => [w, const SizedBox(height: 8)]).toList(),
    );
  }
}

/// The bookmarks leading to the one [page] belongs to, outermost first: at
/// each level the last bookmark starting at or before [page], then down
/// into its children. Empty when [page] comes before every bookmark.
List<PdfOutlineNode> bookmarkPathTo(List<PdfOutlineNode> outline, int page) {
  final path = <PdfOutlineNode>[];
  var level = outline;
  while (true) {
    PdfOutlineNode? found;
    for (final node in level) {
      final start = node.dest?.pageNumber;
      if (start != null && start <= page && start >= (found?.dest!.pageNumber ?? 0)) found = node;
    }
    if (found == null) return path;
    path.add(found);
    level = found.children;
  }
}

/// The index's bookmark rows as a tree: an entry's children are the deeper
/// entries that follow it.
List<PdfOutlineNode> outlineFromToc(List<TocEntry> toc) {
  List<PdfOutlineNode> level(int from, int end) {
    final nodes = <PdfOutlineNode>[];
    var i = from;
    while (i < end) {
      var next = i + 1;
      while (next < end && toc[next].level > toc[i].level) {
        next++;
      }
      nodes.add(PdfOutlineNode(
        title: toc[i].title,
        dest: PdfDest(toc[i].page, PdfDestCommand.fit, null),
        children: level(i + 1, next),
      ));
      i = next;
    }
    return nodes;
  }

  return level(0, toc.length);
}
