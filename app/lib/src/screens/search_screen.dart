import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../models.dart';
import '../search.dart';
import '../store.dart';
import '../theme.dart';
import '../voice.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import '../widgets/rise.dart';
import 'desktop/layout.dart';
import 'shell.dart';
import 'viewer_screen.dart';

/// Search across every manual, downloaded or not, using each manual's index.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.voice, this.initialQuery, this.model});

  /// The speech recognizer behind the mic button; tests pass a fake.
  final VoiceInput? voice;

  /// Opened as a page over another screen (a part number tapped in APL):
  /// searched at once, with a back button in the header.
  final String? initialQuery;

  /// The unit model the search starts limited to (PC210), shown as a chip
  /// the user can remove to search every model.
  final String? model;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> with WidgetsBindingObserver {
  final _field = TextEditingController();
  final _fieldFocus = FocusNode();
  DocType? _type;
  late String? _model = widget.model;
  SearchResult? _result;
  String _query = '';

  /// Website layout: the hit shown in the preview beside the results.
  SearchHit? _preview;
  Timer? _debounce;
  int _session = 0;

  /// The search on screen, counted for the usage statistics once it is
  /// finished: Enter, a result opened, the box cleared or a different
  /// search typed, Cari left, or the app put away. Words typed on the way
  /// ("reli" on the way to "relief valve") are not counted.
  ({String query, int hits})? _uncounted;
  AppStore? _store;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final q = widget.initialQuery;
    if (q != null && q.isNotEmpty) {
      _field.text = q;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        StoreScope.read(context).addRecentSearch(q);
        _run();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = StoreScope.read(context);
    // Another tab of the app is open now.
    final visible = TickerMode.valuesOf(context).enabled;
    if (_visible && !visible) _count();
    // Website layout: the box is ready to type in when Cari opens.
    if (visible && !_visible && isDesktop(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fieldFocus.requestFocus();
      });
    }
    _visible = visible;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _count();
  }

  @override
  void dispose() {
    _count();
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    if (_listening) _voice.cancel().ignore();
    _heard.dispose();
    _level.dispose();
    _field.dispose();
    _fieldFocus.dispose();
    super.dispose();
  }

  // Searching by voice: a sheet shows what is heard; once the mechanic stops
  // talking the words go into the box and the search runs.
  late final VoiceInput _voice = widget.voice ?? PhoneVoiceInput();
  bool _listening = false;
  final _heard = ValueNotifier('');
  final _level = ValueNotifier(0.0);

  Future<void> _startVoice() async {
    if (_listening) return;
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    _heard.value = '';
    _level.value = 0;
    _listening = true;
    // Batal, a swipe down or back closes the sheet: the words are dropped.
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        // As tall as its content, not the default 9/16 of the screen.
        isScrollControlled: true,
        builder: (sheet) => _ListeningSheet(heard: _heard, level: _level, onCancel: () => Navigator.of(sheet).pop()),
      ).whenComplete(_cancelVoice),
    );
    final error = await _voice.start(
      onWords: (words) => _heard.value = words,
      onLevel: (level) => _level.value = level,
      onEnd: _voiceEnded,
    );
    if (error != null) await _voiceEnded(error);
  }

  Future<void> _voiceEnded(String? error) async {
    if (!mounted || !_listening) return;
    _listening = false;
    Navigator.of(context).pop();
    final words = _heard.value.trim();
    if (words.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(
            content: Text(error ?? 'Suara tidak terdengar'),
            duration: const Duration(seconds: 3),
            action: SnackBarAction(label: 'Coba lagi', onPressed: _startVoice),
          ),
        );
      return;
    }
    _field.value = TextEditingValue(
      text: words,
      selection: TextSelection.collapsed(offset: words.length),
    );
    StoreScope.read(context).addRecentSearch(words);
    await _run();
    _count();
  }

  void _cancelVoice() {
    if (!_listening) return;
    _listening = false;
    _voice.cancel().ignore();
  }

  void _count() {
    final search = _uncounted;
    _uncounted = null;
    if (search != null) _store?.usage.searched(search.query, search.hits);
  }

  /// "reli" and "relief valve" are one search being typed.
  static bool _sameSearch(String a, String b) {
    final x = a.toLowerCase();
    final y = b.toLowerCase();
    return x.startsWith(y) || y.startsWith(x);
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _run);
  }

  Future<void> _run() async {
    final query = _field.text.trim();
    final session = ++_session;
    if (query.isEmpty) {
      _count();
      setState(() {
        _query = '';
        _result = null;
      });
      return;
    }
    final indexes = StoreScope.read(context).searchableIndexes(type: _type, model: _model);
    final result = await searchIndexes(indexes, query);
    if (!mounted || session != _session) return;
    setState(() {
      _query = query;
      _result = result;
      _preview = null;
    });
    if (_uncounted case final before? when !_sameSearch(before.query, query)) _count();
    _uncounted = (query: query, hits: result.hits.length);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final result = _result;

    final preview = _preview;
    final results = SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
                ),
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (widget.initialQuery != null) ...[
                          IconButton(
                            key: const Key('search-back'),
                            tooltip: 'Kembali',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(Icons.arrow_back),
                          ),
                          const SizedBox(width: 4),
                        ],
                        const Text('Cari', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _field,
                      focusNode: _fieldFocus,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => _schedule(),
                      style: TextStyle(fontSize: 13, color: AppColors.ink),
                      onSubmitted: (text) async {
                        store.addRecentSearch(text);
                        await _run();
                        _count();
                      },
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: AppColors.background,
                        hintText: 'Part number, kode error, komponen',
                        hintStyle: TextStyle(fontSize: 13, color: AppColors.faint),
                        hintMaxLines: 1,
                        prefixIcon: Padding(
                          padding: const EdgeInsets.all(12),
                          child: AppIcon(AppGlyph.search, size: 20, color: AppColors.muted),
                        ),
                        suffixIcon: Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_field.text.isNotEmpty)
                                IconButton(
                                  tooltip: 'Hapus',
                                  onPressed: () {
                                    _field.clear();
                                    _run();
                                  },
                                  icon: const Icon(Icons.close, size: 20),
                                ),
                              IconButton(
                                tooltip: 'Cari dengan suara',
                                style: IconButton.styleFrom(
                                  backgroundColor: AppColors.surface,
                                  fixedSize: const Size(40, 40),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  elevation: 1,
                                  shadowColor: const Color(0x14101828),
                                ),
                                onPressed: _startVoice,
                                icon: const AppIcon(AppGlyph.mic, size: 20),
                              ),
                            ],
                          ),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    // Cari from an APL shows only the model chip (part numbers
                    // need no document type); once removed the row goes.
                    if (widget.model == null || _model != null) ...[
                      const SizedBox(height: 12),
                      // One row; with the model chip it scrolls sideways
                      // instead of wrapping Partsbook onto a second line.
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.none,
                        child: Wrap(
                          spacing: 8,
                          children: [
                            if (_model case final model?)
                              InputChip(
                                key: const Key('search-model'),
                                label: Text(model),
                                tooltip: 'Hapus filter model',
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                labelPadding: const EdgeInsets.only(left: 4),
                                backgroundColor: AppColors.orangeSoft,
                                labelStyle: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.orangeText,
                                  fontWeight: FontWeight.w600,
                                ),
                                side: BorderSide(color: AppColors.orange),
                                shape: const StadiumBorder(),
                                deleteIcon: Icon(Icons.close, size: 16, color: AppColors.orangeText),
                                onDeleted: () {
                                  setState(() => _model = null);
                                  _run();
                                },
                                onPressed: () {
                                  setState(() => _model = null);
                                  _run();
                                },
                              ),
                            if (widget.model == null)
                              for (final type in [null, DocType.shopManual, DocType.omm, DocType.partsbook])
                                ChoiceChip(
                                  label: Text(type?.label ?? 'Semua'),
                                  selected: _type == type,
                                  showCheckmark: false,
                                  // Compact so all four filters fit on one row on a 360 dp phone.
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                                  selectedColor: AppColors.navyFill,
                                  labelStyle: TextStyle(
                                    fontSize: 12,
                                    color: _type == type ? Colors.white : AppColors.inkSoft,
                                    fontWeight: _type == type ? FontWeight.w600 : FontWeight.w400,
                                  ),
                                  side: BorderSide(color: _type == type ? AppColors.navyFill : AppColors.border),
                                  shape: const StadiumBorder(),
                                  onSelected: (_) {
                                    setState(() => _type = type);
                                    _run();
                                  },
                                ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (store.searchableIndexes().isEmpty)
              const SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.cloud_download_outlined,
                  title: 'Indeks belum tersedia',
                  message: 'Perlu koneksi internet',
                  action: RetryButton(),
                ),
              )
            else if (result == null)
              SliverToBoxAdapter(child: _start(store))
            else if (result.hits.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.search_off,
                  title: 'Tidak ada hasil untuk "$_query"',
                  message: 'Cek ejaan atau ganti filter',
                ),
              )
            else
              ..._resultSlivers(result),
            // Room to scroll the last results out from under the bottom bar.
            SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
          ],
        ),
      );
    return Scaffold(
      body: preview == null || !isDesktop(context)
          ? results
          : Row(
              children: [
                Expanded(child: results),
                _Preview(
                  key: ValueKey('${preview.fileKey}@${preview.page}'),
                  hit: preview,
                  query: _query,
                  onClose: () => setState(() => _preview = null),
                ),
              ],
            ),
    );
  }

  /// Before typing: the last searches, one tap to search again.
  Widget _start(AppStore store) {
    final recent = store.recentSearches;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (recent.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                'TERAKHIR DICARI',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1, color: AppColors.muted),
              ),
            ),
            AppCard(
              child: Column(
                children: [
                  for (final (i, q) in recent.indexed)
                    Rise(
                      key: ValueKey('recent-$q'),
                      delay: Rise.stagger(i),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () {
                                _field.text = q;
                                store.addRecentSearch(q);
                                _run();
                              },
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                                child: Row(
                                  children: [
                                    AppIcon(AppGlyph.clock, size: 18, color: AppColors.muted),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        q,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Hapus dari riwayat',
                            onPressed: () => store.removeRecentSearch(q),
                            icon: Icon(Icons.close, size: 18, color: AppColors.faint),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 32),
              child: Column(
                children: [
                  DocTile(AppGlyph.search, size: 56),
                  SizedBox(height: 12),
                  Text('Cari di semua manual', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _resultSlivers(SearchResult result) {
    final store = StoreScope.read(context);
    // Group hits by file, files ordered by their best hit.
    final groups = <String, List<SearchHit>>{};
    for (final hit in result.hits) {
      groups.putIfAbsent(hit.fileKey, () => []).add(hit);
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
          child: Text(
            '${result.totalPages} halaman cocok di ${groups.length} file',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ),
      ),
      SliverList.separated(
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          final key = groups.keys.elementAt(i);
          final hits = groups[key]!;
          final file = store.fileByKey(key);
          if (file == null) return const SizedBox.shrink();
          final count = result.pageCounts[key] ?? hits.length;
          final first = hits.first;
          // One card per file: it opens at the best hit with the words
          // searched inside, where < | > walks through every hit in the file.
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              child: InkWell(
                onTap: () {
                  store.addRecentSearch(_query);
                  _count();
                  // On a wide screen the page shows beside the results first.
                  if (isDesktop(context)) {
                    setState(() => _preview = first);
                  } else {
                    openViewer(context, file, page: first.page, query: _query);
                  }
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                      child: Row(
                        children: [
                          DocTile(docGlyph(file), size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  store.unitNameOf(file),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.5,
                                    color: AppColors.muted,
                                  ),
                                ),
                                Text(file.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (first.section != null)
                                  Text(
                                    first.section!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                  ),
                                const SizedBox(height: 2),
                                HighlightedSnippet(first.snippet),
                                const SizedBox(height: 6),
                                Text(
                                  '$count halaman ditemukan',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.navy),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(Icons.chevron_right, color: AppColors.muted),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ];
  }
}

/// The sheet shown while listening: a mic that swells with the voice, the
/// words heard so far, and Batal.
class _ListeningSheet extends StatelessWidget {
  const _ListeningSheet({required this.heard, required this.level, required this.onCancel});

  final ValueListenable<String> heard;
  final ValueListenable<double> level;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Mendengarkan', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 16),
            ValueListenableBuilder<double>(
              valueListenable: level,
              builder: (context, v, _) => SizedBox(
                width: 132,
                height: 132,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    for (final (size, alpha) in [(100 + 32 * v, 0.08), (80 + 20 * v, 0.14)])
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.navy.withValues(alpha: alpha),
                        ),
                      ),
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.navyFill),
                      child: const Center(child: AppIcon(AppGlyph.mic, size: 32, color: Colors.white)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: ValueListenableBuilder<String>(
                valueListenable: heard,
                builder: (context, words, _) => Text(
                  words,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
              ),
            ),
            const SizedBox(height: 12),
            ValueListenableBuilder<double>(
              valueListenable: level,
              builder: (context, v, _) => SizedBox(
                height: 32,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final f in const [.25, .45, .7, 1.0, .6, .85, .4, .65, .9, .5, .35, .2])
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        width: 4,
                        height: 6 + 26 * f * v,
                        decoration: BoxDecoration(color: AppColors.navy, borderRadius: BorderRadius.circular(2)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(onPressed: onCancel, child: const Text('Batal')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Website layout: the page of a hit, drawn beside the results, with a
/// button that opens the manual there.
class _Preview extends StatefulWidget {
  const _Preview({super.key, required this.hit, required this.query, required this.onClose});

  final SearchHit hit;
  final String query;
  final VoidCallback onClose;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  /// The manual, read from the server in pieces; null until the hit's page
  /// is measured.
  PdfDocument? _document;
  Object? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _open();
  }

  Future<void> _open() async {
    final store = StoreScope.read(context);
    final file = store.fileByKey(widget.hit.fileKey);
    if (file == null) return;
    try {
      final document = await PdfDocument.openUri(
        store.pdfUri(file),
        headers: store.sessionHeaders,
        preferRangeAccess: true,
        useProgressiveLoading: true,
      );
      final page = widget.hit.page;
      // Measure only this page: the rest of a big manual is not fetched.
      if (!document.pages[page - 1].isLoaded) {
        await document.loadPagesProgressively(
          startPageNumber: page,
          loadUnitDuration: Duration.zero,
          onPageLoadProgress: (_, _, _) => !document.pages[page - 1].isLoaded,
        );
      }
      if (!mounted) {
        await document.dispose();
        return;
      }
      setState(() => _document = document);
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _document?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final file = store.fileByKey(widget.hit.fileKey);
    return Container(
      key: const Key('search-preview'),
      width: 400,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(left: BorderSide(color: AppColors.line)),
      ),
      child: file == null
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 4, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              file.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              'Hlm ${widget.hit.page}${widget.hit.section == null ? '' : ' · ${widget.hit.section}'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(tooltip: 'Tutup', onPressed: widget.onClose, icon: const Icon(Icons.close, size: 20)),
                    ],
                  ),
                ),
                Expanded(
                  child: ColoredBox(
                    color: AppColors.viewerBackground,
                    child: _document != null
                        ? Padding(
                            padding: const EdgeInsets.all(12),
                            child: PdfPageView(
                              document: _document,
                              pageNumber: widget.hit.page,
                              alignment: Alignment.topCenter,
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 6)],
                              ),
                            ),
                          )
                        : _error != null
                        ? Center(
                            child: Text(
                              'Halaman tidak bisa ditampilkan',
                              style: TextStyle(fontSize: 12, color: AppColors.muted),
                            ),
                          )
                        : const Center(child: CircularProgressIndicator()),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton(
                    key: const Key('search-preview-open'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => openViewer(context, file, page: widget.hit.page, query: widget.query),
                    child: Text('Buka di hlm ${widget.hit.page}'),
                  ),
                ),
              ],
            ),
    );
  }
}
