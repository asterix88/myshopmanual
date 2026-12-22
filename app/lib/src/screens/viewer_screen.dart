/// The PDF viewer. This file holds the screen itself: opening the manual
/// (downloaded or online), the app bar, page changes, last-read and the
/// bookmarks button. The rest is split into `viewer/` (part files, so they
/// share the screen's private state):
///
/// - `search.dart`     find in this manual, hit highlighting, search bar
/// - `torque.dart`     yellow torque marks and their bar
/// - `page_bar.dart`   page number box and the Nyel AI button
/// - `bookmarks.dart`  the bookmarks sheet
/// - `layout.dart`     page layout that keeps the reading position steady
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';

import '../diagnostics.dart';
import '../models.dart';
import '../page_image.dart';
import '../page_sizes.dart';
import '../pdf_ready.dart';
import '../platform/io.dart';
import '../remote_pdf.dart';
import '../search.dart';
import '../specs.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import '../widgets/excavator_loader.dart';
import '../widgets/pdf_password.dart';
import 'chat_screen.dart';
import 'desktop/layout.dart';
import 'desktop/web_address.dart';
import 'quiz_admin_screen.dart';
import 'shell.dart';

part 'viewer/bookmarks.dart';
part 'viewer/layout.dart';
part 'viewer/page_bar.dart';
part 'viewer/search.dart';
part 'viewer/torque.dart';

/// Opens a manual, optionally at [page] and with [query] highlighted. A
/// downloaded manual opens from the phone; any other is read from the server.
/// With [torque] the torque values of a component's remove & install
/// chapter are marked.
/// Opens [file] at [page], or without one where it was last left.
Future<void> openViewer(BuildContext context, ManualFile file, {int? page, String? query, TorqueScan? torque}) {
  page ??= StoreScope.of(context).lastPages[file.key];
  Diagnostics.log('open ${file.key} p${page ?? 1}');
  // On the website layout the manual takes the whole window, side menu too.
  return Navigator.of(context, rootNavigator: isDesktop(context)).push(
    MaterialPageRoute(
      builder: (_) => ViewerScreen(fileKey: file.key, initialPage: page, initialQuery: query, torque: torque),
    ),
  );
}

/// A handle on the right edge that shows the page number; dragging it
/// scrolls through the whole document fast.
Widget pageScrollThumb(PdfViewerController controller) => PdfViewerScrollThumb(
  controller: controller,
  orientation: ScrollbarOrientation.right,
  thumbSize: const Size(46, 30),
  margin: 0,
  thumbBuilder: (context, size, page, controller) => Container(
    key: const Key('page-thumb'),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: AppColors.navyFill,
      borderRadius: const BorderRadius.horizontal(left: Radius.circular(15)),
      boxShadow: const [BoxShadow(color: Color(0x33101828), blurRadius: 6, offset: Offset(0, 2))],
    ),
    child: Text(
      page == null ? '' : '$page',
      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  ),
);

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key, required this.fileKey, this.initialPage, this.initialQuery, this.torque});

  final String fileKey;
  final int? initialPage;
  final String? initialQuery;

  /// The chapter whose torque values are marked.
  final TorqueScan? torque;

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  final _controller = PdfViewerController();

  /// pdfrx only allows a searcher once the document is loaded, so it is
  /// created in [_onViewerReady].
  PdfTextSearcher? _searcher;
  final _searchField = TextEditingController();
  final _searchFocus = FocusNode();

  bool _searching = false;

  /// Pages matching the search, read from the manual's index, so a manual
  /// read online is searched in full without fetching its pages; null
  /// before a search, or when there is no index (then [_searcher] is used).
  List<PageMatch>? _hits;
  int _hitTotal = 0;

  /// The match shown, counted over the whole manual.
  int _hitAt = 0;
  String _searchStatus = '';
  RegExp? _hitPattern;

  /// Increases with every search, so a slower earlier one is ignored.
  int _searchRun = 0;

  /// Matches drawn on each page, read from the page's text once it loads.
  final Map<int, List<PdfPageTextRange>> _pageHits = {};
  final Set<int> _pageHitsLoading = {};
  PdfDocument? _document;

  /// Torque lines marked on [ViewerScreen.torque], in page order;
  /// null while they are being read.
  List<PdfPageTextRange>? _torque;
  int _torqueAt = -1;
  int _page = 1;

  /// The page shown, for the nyel AI panel beside the pages (website layout).
  final _livePage = ValueNotifier<int>(1);

  /// Website layout: Penanda left of the pages and nyel AI right of them.
  bool _tocOpen = true;
  bool? _aiOpen;
  int _pageCount = 0;
  Timer? _saveTimer;
  late AppStore _store;
  List<TocEntry> _toc = const [];

  /// The bookmarks; null while they are still being read.
  final _outline = ValueNotifier<List<PdfOutlineNode>?>(null);

  /// Chosen once when the screen opens, so a download finishing while
  /// reading does not reload the document.
  ManualFile? _file;

  /// Asks for the password of a locked manual (null for the others).
  PdfPasswordProvider? _password;
  bool _online = false;
  RemotePdf? _remote;

  @override
  void initState() {
    super.initState();
    _page = widget.initialPage ?? 1;
    _livePage.value = _page;
    _showAddress();
    _resumeServerDrawing = pauseServerDrawing();
    // Known beforehand: no torque value in the chapter, or no text to find
    // one in (a scanned manual). Say so without waiting for the document.
    final marks = widget.torque?.marks;
    if (widget.torque != null && (marks == null || marks.isEmpty)) _torque = const [];
    final query = widget.initialQuery?.trim();
    if (query != null && query.isNotEmpty) {
      _searching = true;
      _searchField.text = query;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = StoreScope.read(context);
    if (_file != null) return;
    final store = _store;
    final manual = store.localManual(widget.fileKey);
    _file = manual?.file ?? store.catalog.file(widget.fileKey);
    if (_file != null) {
      store.usage.opened(_file!);
      _password = askPdfPassword(context, store, _file!);
    }
    _online = manual == null;
    // The browser reads the manual itself (PdfViewer.uri).
    if (_online && !kIsWeb) {
      final dir = Directory(store.pdfBlockDir(_file!));
      _remote = RemotePdf(
        size: _file!.pdf.size,
        dir: dir,
        fetch: (start, end) => store.fetchPdfRange(_file!, start, end),
      );
      unawaited(
        RemotePdf.prune(
          Directory(store.pdfBlockRoot),
          maxBytes: 400 << 20,
          keep: dir,
        ).catchError((Object e) => Diagnostics.log('prune pdf pieces: $e')),
      );
    }
    if (manual != null) _toc = loadToc(store.indexPath(manual.file));
    if (_file != null) {
      final index = store.readyIndexPath(_file!);
      _knownSizes =
          (index == null ? null : PageSizes.fromIndex(index)) ?? PageSizes.fromFile(store.pageSizeCachePath(_file!));
      Diagnostics.log('page sizes: ${_knownSizes == null ? 'unknown' : '${_knownSizes!.sizes.length} known'}');
    }
  }

  /// The pages' sizes before PDFium has measured them; null when neither the
  /// index nor an earlier visit has them. See [PageSizes].
  PageSizes? _knownSizes;

  /// Keeps the sizes PDFium measured, for a manual whose index has none, so
  /// the next opening lays the pages out right from the start.
  void _savePageSizes() {
    final document = _document;
    final file = _file;
    if (document == null || file == null || (_knownSizes?.isComplete ?? false)) return;
    PageSizes.save(_store.pageSizeCachePath(file), [
      for (final page in document.pages)
        page.isLoaded && page.width > 0 && page.height > 0 ? Size(page.width, page.height) : null,
    ]);
  }

  /// Pages for the AI are not drawn from the server while a manual is open
  /// here: they share PDFium's one worker, and this page comes first.
  late void Function() _resumeServerDrawing;

  /// [setState] for the search and torque parts under viewer/ (extensions
  /// may not call it directly: it is protected).
  void _update(VoidCallback fn) => setState(fn);

  /// The web version's address names this manual and page: `/baca/<unit>/<id>?hlm=12`.
  void _showAddress() => WebAddress.cover.value = '${webPath(['baca', ...widget.fileKey.split('/')])}?hlm=$_page';

  @override
  void dispose() {
    WebAddress.cover.value = null;
    _livePage.dispose();
    if (_fullScreen) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _savePageSizes();
    _resumeServerDrawing();
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      _saveLastRead();
    }
    _searcher?.dispose();
    _searchField.dispose();
    _searchFocus.dispose();
    _outline.dispose();
    super.dispose();
  }

  String? _sectionFor(int page) {
    String? best;
    for (final entry in _toc) {
      if (entry.page > page) break;
      best = entry.title;
    }
    return best;
  }

  void _onViewerReady(PdfDocument document, PdfViewerController controller) {
    Diagnostics.log('viewer ready, ${document.pages.length} pages');
    _document = document;
    _searcher ??= PdfTextSearcher(_controller)..addListener(_onSearchChanged);
    setState(() => _pageCount = document.pages.length);
    // pdfrx opens a page lower than the screen (landscape) centered.
    final initialPage = widget.initialPage ?? 1;
    if (initialPage > 1) _jumpTo(initialPage);
    if (_online && _file!.searchable) {
      _loadOnlineToc();
    } else {
      document.loadOutline().then((outline) {
        if (!mounted) return;
        _outline.value = outline;
        setState(() {
          if (_toc.isEmpty) _toc = _tocFromOutline(outline);
        });
      });
    }
    if (widget.torque != null) _markTorque(document);
    final query = _searchField.text.trim();
    if (query.isNotEmpty) {
      // Opened from "Cari": stay on the page from the search result, but
      // highlight every match so next/previous work right away.
      _runSearch(query, fromPage: widget.initialPage);
    }
  }

  /// Jumps straight to the page, without a slide. Online, an animated jump
  /// paints every page it passes, and the viewer fetches each of those from
  /// the server before the page asked for. And while page sizes are still
  /// being learned, a slide under way would be cut short where it was.
  /// The page's top goes to the top of the screen; pdfrx would center a page
  /// lower than the screen, such as a landscape page, between its neighbours.
  Future<void> _jumpTo(int page) =>
      _controller.goToPage(pageNumber: page, anchor: PdfPageAnchor.topCenter, duration: Duration.zero);

  /// Online, reading the PDF's bookmarks makes PDFium fetch every bookmark
  /// from the server one by one, and the pages wait behind it. The manual's
  /// index has the same bookmarks, so take them from there.
  Future<void> _loadOnlineToc() async {
    final file = _file!;
    var toc = const <TocEntry>[];
    try {
      final got = await _store.aiIndexes(where: (f) => f.key == file.key);
      final index = got[file.key];
      if (index != null) toc = await loadTocInBackground(index);
      Diagnostics.log('online toc: ${index == null ? 'no index' : '${toc.length} entries'}');
    } catch (e) {
      Diagnostics.log('online toc: $e');
    }
    if (!mounted) return;
    // Without an index (no signal when it was needed) there are no
    // bookmarks rather than a wait for PDFium to read them over the network.
    _outline.value = outlineFromToc(toc);
    setState(() => _toc = [...toc]..sort((a, b) => a.page.compareTo(b.page)));
  }

  static List<TocEntry> _tocFromOutline(List<PdfOutlineNode> outline) {
    final entries = <TocEntry>[];
    void walk(List<PdfOutlineNode> nodes, int level) {
      for (final node in nodes) {
        final page = node.dest?.pageNumber;
        if (page != null) entries.add((level: level, title: node.title.trim(), page: page));
        walk(node.children, level + 1);
      }
    }

    walk(outline, 1);
    // Sections are looked up in page order.
    entries.sort((a, b) => a.page.compareTo(b.page));
    return entries;
  }

  void _onPageChanged(int? page) {
    if (page == null || page == _page) return;
    setState(() => _page = page);
    _livePage.value = page;
    _showAddress();
    // Saving notifies every screen in the stack, so wait until scrolling
    // settles instead of saving on each page that flies past.
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), _saveLastRead);
  }

  void _saveLastRead() {
    _saveTimer = null;
    _store.setLastRead(widget.fileKey, _page, section: _sectionFor(_page));
    _countChapter();
  }

  String? _chapter;

  /// The top-level bookmark of the page the reader stopped on, counted once
  /// per visit for the usage statistics.
  void _countChapter() {
    if (_toc.isEmpty || _file == null) return;
    final top = _toc.map((e) => e.level).reduce((a, b) => a < b ? a : b);
    String? chapter;
    for (final entry in _toc) {
      if (entry.page > _page) break;
      if (entry.level == top) chapter = entry.title;
    }
    if (chapter == null || chapter == _chapter) return;
    _chapter = chapter;
    _store.usage.chapter(_file!, chapter);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final file = _file;
    if (file == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.picture_as_pdf_outlined, title: 'File ini tidak ditemukan'),
      );
    }
    final bookmarked = store.isBookmarked(file.key, _page);
    final section = _sectionFor(_page);

    final full = _fullScreen;
    final desktop = isDesktop(context);
    // The nyel AI panel starts open where the pages keep room beside it.
    final aiPanel = desktop && (_aiOpen ?? MediaQuery.sizeOf(context).width >= 1360);
    return PopScope(
      // Back first leaves full screen, like Xodo.
      canPop: !full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _setFullScreen(false);
      },
      child: Scaffold(
        backgroundColor: AppColors.viewerBackground,
        appBar: full
            ? null
            : AppBar(
                // Navy bars above and below the pages, so the navy match
                // buttons and the orange Nyel AI button belong with them.
                backgroundColor: AppColors.header,
                foregroundColor: Colors.white,
                systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(statusBarColor: AppColors.header),
                iconTheme: const IconThemeData(color: Colors.white),
                titleTextStyle: const TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15),
                    ),
                    Text(
                      [
                        store.unitNameOf(file),
                        if (file.type != DocType.other) file.type.label,
                        if (_online) 'online',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 11, color: AppColors.headerMuted, fontWeight: FontWeight.w400),
                    ),
                  ],
                ),
                actions: [
                  if (desktop) ...[
                    IconButton(
                      tooltip: 'Perkecil',
                      onPressed: _controller.zoomDown,
                      icon: const Icon(Icons.remove, color: Colors.white),
                    ),
                    IconButton(
                      tooltip: 'Perbesar',
                      onPressed: _controller.zoomUp,
                      icon: const Icon(Icons.add, color: Colors.white),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (store.session?.managesQuiz ?? false)
                    IconButton(
                      tooltip: 'Buat soal quiz dari halaman ini',
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        showDragHandle: true,
                        builder: (_) => QuizGenerateSheet(file: file, page: _page),
                      ),
                      icon: const AppIcon(AppGlyph.quiz, color: Colors.white, size: 22),
                    ),
                  IconButton(
                    tooltip: 'Cari di file ini',
                    onPressed: _toggleSearch,
                    icon: _searching
                        ? const Icon(Icons.search_off, color: Colors.white)
                        : const AppIcon(AppGlyph.search, color: Colors.white, size: 22),
                  ),
                  IconButton(
                    tooltip: bookmarked ? 'Hapus tanda halaman ini' : 'Tandai halaman ini',
                    onPressed: () => store.toggleBookmark(file.key, _page),
                    icon: AppIcon(
                      bookmarked ? AppGlyph.bookmarkOn : AppGlyph.bookmark,
                      color: Colors.white,
                      accent: AppColors.orange,
                      size: 22,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Penanda',
                    onPressed: desktop ? () => setState(() => _tocOpen = !_tocOpen) : () => _showBookmarks(file),
                    icon: const AppIcon(AppGlyph.contents, color: Colors.white, size: 22),
                  ),
                  if (desktop)
                    IconButton(
                      key: const Key('viewer-ai-toggle'),
                      tooltip: aiPanel ? 'Tutup Nyel AI' : 'Nyel AI',
                      onPressed: () => setState(() => _aiOpen = !aiPanel),
                      icon: const AppIcon(AppGlyph.nyel, color: Colors.white, size: 22),
                    ),
                ],
                bottom: _searching
                    ? _searchBar()
                    : widget.torque != null
                    ? _torqueBar()
                    : null,
              ),
        body: Row(
          children: [
            if (desktop && _tocOpen)
              Container(
                width: 300,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  border: Border(right: BorderSide(color: AppColors.line)),
                ),
                child: _BookmarksSheet(
                  panel: true,
                  fileKey: file.key,
                  outline: _outline,
                  currentPage: _page,
                  sectionFor: _sectionFor,
                  onGo: _go,
                ),
              ),
            Expanded(child: _pages(file, store, full: full, aiPanel: aiPanel)),
            if (aiPanel)
              Container(
                key: const Key('viewer-ai-panel'),
                width: 400,
                decoration: BoxDecoration(border: Border(left: BorderSide(color: AppColors.line))),
                child: ChatScreen(file: file, page: _page, livePage: _livePage),
              ),
          ],
        ),
        bottomNavigationBar: _pageCount == 0 || full
            ? null
            : _PageBar(page: _page, pageCount: _pageCount, section: section, onJump: _jumpTo),
      ),
    );
  }

  /// The pages with the match pill and the nyel AI button over them.
  Widget _pages(ManualFile file, AppStore store, {required bool full, required bool aiPanel}) {
    return Stack(
          children: [
            Positioned.fill(
              child: AfterPdfReady(
                child: _online && kIsWeb
                  ? PdfViewer.uri(
                      store.pdfUri(file),
                      headers: store.sessionHeaders,
                      preferRangeAccess: true,
                      controller: _controller,
                      initialPageNumber: widget.initialPage ?? 1,
                      passwordProvider: _password,
                      params: _viewerParams,
                    )
                  : _online
                  ? PdfViewer.custom(
                      // Fetch only the parts of the PDF being viewed, in small
                      // pieces, so a 350 MB manual opens in seconds.
                      fileSize: file.pdf.size,
                      read: _remote!.read,
                      sourceName: 'remote:${file.key}@${file.pdf.sha256}',
                      controller: _controller,
                      initialPageNumber: widget.initialPage ?? 1,
                      passwordProvider: _password,
                      params: _viewerParams,
                    )
                  : PdfViewer.file(
                      store.pdfPath(file),
                      controller: _controller,
                      initialPageNumber: widget.initialPage ?? 1,
                      passwordProvider: _password,
                      params: _viewerParams,
                    ),
              ),
            ),
            // On the left: the Nyel AI button has the right corner.
            if (full)
              // Full screen keeps only the Nyel AI button.
              const Positioned(left: 0, top: 0, child: SizedBox.shrink())
            else if (_searching && _matchCount > 0)
              Positioned(left: _matchPillLeft, bottom: _matchPillBottom, child: _matchPill())
            else if (!_searching && (_torque?.isNotEmpty ?? false))
              Positioned(
                left: _matchPillLeft,
                bottom: _matchPillBottom,
                child: _matchPill(prev: _prevTorque, next: _nextTorque),
              ),
            if (!aiPanel) Positioned(right: 16, bottom: 16, child: _AiButton(onPressed: () => _askAi(file))),
          ],
        );
  }

  /// Full screen: a tap on the page hides the bars (also Android's status
  /// and navigation bars), leaving only the pages and the Nyel AI button;
  /// another tap, or back, brings them back. Like Xodo.
  bool _fullScreen = false;

  void _setFullScreen(bool on) {
    if (on == _fullScreen || !mounted) return;
    setState(() => _fullScreen = on);
    SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  bool _onTap(BuildContext context, PdfViewerController controller, PdfViewerGeneralTapHandlerDetails details) {
    // While typing a search the tap only closes the keyboard.
    if (isDesktop(context)) return false;
    if (details.type == PdfViewerGeneralTapType.tap && !_searchFocus.hasFocus) _setFullScreen(!_fullScreen);
    return false;
  }

  /// Opens Nyel AI over the viewer with the page shown now attached, so the
  /// mechanic can ask "terjemahkan halaman ini"; back returns here.
  Future<void> _askAi(ManualFile file) async {
    if (isDesktop(context)) {
      setState(() => _aiOpen = true);
      return;
    }
    // The chat covers the viewer, which then draws nothing: the AI may draw
    // pages of online manuals meanwhile.
    _resumeServerDrawing();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(file: file, page: _page),
      ),
    );
    if (mounted) _resumeServerDrawing = pauseServerDrawing();
  }

  /// Built once: the viewer re-lays out whenever its params change.
  late final PdfViewerParams _viewerParams = PdfViewerParams(
    backgroundColor: AppColors.viewerBackground,
    margin: 8,
    layoutPages: _fitWidthLayout,
    sizeDelegateProvider: const _SteadySizeDelegateProvider(),
    // Read online, measuring all pages up front would fetch most of the
    // file before the first page shows, so measure pages as they scroll in.
    behaviorControlParams: PdfViewerBehaviorControlParams(loadPageDimensionsOnDemand: _online),
    onViewerReady: _onViewerReady,
    onPageChanged: _onPageChanged,
    viewerOverlayBuilder: (context, size, handleLinkTap) => [if (!_fullScreen) pageScrollThumb(_controller)],
    onGeneralTap: _onTap,
    pagePaintCallbacks: [_paintHits, _paintTorque],
    loadingBannerBuilder: (context, bytesDownloaded, totalBytes) =>
        Center(child: ExcavatorLoader(label: _online ? 'Loading material…' : null)),
    errorBannerBuilder: (context, error, stackTrace, documentRef) {
      Diagnostics.log('viewer error: $error');
      return EmptyState(
        icon: _online ? Icons.cloud_off : Icons.error_outline,
        title: _online ? 'Gagal membuka file secara online' : 'File tidak bisa dibuka',
        message: _online
            ? 'Periksa koneksi internet kamu, atau unduh file ini untuk dibaca secara luring'
            : 'Hapus lalu unduh ulang file ini',
      );
    },
  );

  /// Pages one under the other, each as wide as the column with its own
  /// height, like Xodo: a landscape page takes only its own (low) height, so
  /// several of them fit on the screen.
  ///
  /// Sizes known beforehand ([_knownSizes]) come first: then the layout is
  /// final from the start and nothing moves while PDFium measures the pages.
  /// Otherwise a page not measured yet keeps the estimate pdfrx gives it
  /// (the size of page 1).
  PdfPageLayout _fitWidthLayout(List<PdfPage> pages, PdfViewerParams params) {
    const width = 600.0;
    final margin = params.margin;
    final known = _knownSizes;
    final rects = <Rect>[];
    var y = margin;
    for (var i = 0; i < pages.length; i++) {
      final page = pages[i];
      final size = known?[i] ?? (page.width > 0 && page.height > 0 ? Size(page.width, page.height) : null);
      final height = size != null ? width * size.height / size.width : width * 1.4142;
      rects.add(Rect.fromLTWH(margin, y, width, height));
      y += height + margin;
    }
    return PdfPageLayout(pageLayouts: rects, documentSize: Size(width + margin * 2, y));
  }

  /// The match shown when searching without an index.
  int _fallbackAt = 0;
  bool _fallbackJump = false;

  void _showBookmarks(ManualFile file) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      showDragHandle: true,
      builder: (sheetContext) => _BookmarksSheet(
        fileKey: file.key,
        outline: _outline,
        currentPage: _page,
        sectionFor: _sectionFor,
        onGo: (dest, page) {
          Navigator.pop(sheetContext);
          _go(dest, page);
        },
      ),
    );
  }

  void _go(PdfDest? dest, int? page) {
    if (dest != null && _online) {
      // Online, the page may not be measured yet, so a position inside
      // it would be off; open the page from its top instead.
      _jumpTo(dest.pageNumber);
    } else if (dest != null) {
      _controller.goToDest(dest, duration: Duration.zero);
    } else if (page != null) {
      _jumpTo(page);
    }
  }
}
