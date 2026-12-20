import 'dart:math' as math;

import 'package:sqlite3/common.dart';

import 'platform/runtime.dart';

/// One page that matched a search, read from a manual's .sqlite index
/// (built by tools/build_packages.py: tables meta, toc, pages FTS5).
class SearchHit {
  const SearchHit({
    required this.fileKey,
    required this.page,
    required this.rank,
    required this.section,
    required this.snippet,
  });

  final String fileKey;
  final int page;
  final double rank;
  final String? section;

  /// Snippet text with matches wrapped in [matchStart]/[matchEnd].
  final String snippet;

  static const matchStart = '\u0001';
  static const matchEnd = '\u0002';
}

class SearchResult {
  const SearchResult({required this.hits, required this.pageCounts});

  /// Best hits across all files, best first.
  final List<SearchHit> hits;

  /// Number of matching pages per file key (can exceed the hits returned).
  final Map<String, int> pageCounts;

  int get totalPages => pageCounts.values.fold(0, (a, b) => a + b);
}

/// Turns what the mechanic typed into an FTS5 query: every word must match,
/// and the last word also matches as a prefix so results show while typing.
String toFtsQuery(String text) {
  final words = text
      .split(RegExp(r'\s+'))
      .map((w) => w.replaceAll('"', ''))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return '';
  final terms = [for (final w in words.take(words.length - 1)) '"$w"', '"${words.last}"*'];
  return terms.join(' ');
}

const _searchSql = '''
SELECT page, bm25(pages) AS rank,
       snippet(pages, 1, char(1), char(2), '…', 14) AS snip,
       (SELECT title FROM toc WHERE toc.page <= pages.page
        ORDER BY toc.page DESC, toc.seq DESC LIMIT 1) AS section
FROM pages
WHERE pages MATCH ?
ORDER BY rank
LIMIT ?
''';

/// Searches the given index files ({fileKey: path to .sqlite}).
///
/// Runs on a background isolate so typing stays smooth.
Future<SearchResult> searchIndexes(
  Map<String, String> indexes,
  String text, {
  int limitPerFile = 30,
}) {
  final query = toFtsQuery(text);
  if (query.isEmpty || indexes.isEmpty) {
    return Future.value(const SearchResult(hits: [], pageCounts: {}));
  }
  return runOverIndexes(
    indexes,
    (group) => searchIndexesSync(group, query, limitPerFile: limitPerFile),
    (parts) => SearchResult(
      hits: [for (final r in parts) ...r.hits]..sort((a, b) => a.rank.compareTo(b.rank)),
      pageCounts: {for (final r in parts) ...r.pageCounts},
    ),
  );
}

SearchResult searchIndexesSync(Map<String, String> indexes, String ftsQuery, {int limitPerFile = 30}) {
  final hits = <SearchHit>[];
  final counts = <String, int>{};
  for (final entry in indexes.entries) {
    final db = openIndex(entry.value);
    try {
      for (final row in db.select(_searchSql, [ftsQuery, limitPerFile])) {
        hits.add(SearchHit(
          fileKey: entry.key,
          page: row['page'] as int,
          rank: (row['rank'] as num).toDouble(),
          section: row['section'] as String?,
          snippet: (row['snip'] as String).replaceAll(RegExp(r'\s+'), ' ').trim(),
        ));
      }
      final count = db.select('SELECT count(*) AS n FROM pages WHERE pages MATCH ?', [ftsQuery]);
      final n = count.first['n'] as int;
      if (n > 0) counts[entry.key] = n;
    } on SqliteException {
      // A malformed query (e.g. only punctuation) simply matches nothing.
    } finally {
      db.close();
    }
  }
  hits.sort((a, b) => a.rank.compareTo(b.rank));
  return SearchResult(hits: hits, pageCounts: counts);
}

typedef TocEntry = ({int level, String title, int page});

/// The PDF's bookmarks as stored in its index, in document order. Used to
/// name the section of a page without parsing the PDF again.
List<TocEntry> loadToc(String indexPath) {
  try {
    final db = openIndex(indexPath);
    try {
      return [
        for (final row in db.select('SELECT level, title, page FROM toc ORDER BY seq'))
          (level: row['level'] as int, title: row['title'] as String, page: row['page'] as int),
      ];
    } finally {
      db.close();
    }
  } on SqliteException {
    return const [];
  }
}

/// [loadToc] on another isolate. Top-level on purpose: a closure made in a
/// widget's method can carry the widget along, and that can't be sent.
Future<List<TocEntry>> loadTocInBackground(String indexPath) => runInBackground(() => loadToc(indexPath), files: [indexPath]);

/// One page handed to the AI as a source, with its full text.
typedef PageText = ({String fileKey, int page, double rank, String? section, String text});

/// Turns the AI's English keywords into an FTS5 query where any word may
/// match; bm25 ranks pages that match more of them first.
String toFtsAnyQuery(String text) {
  final words = text
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.length > 1)
      .toSet();
  return words.map((w) => '"$w"').join(' OR ');
}

const _pageTextSql = '''
SELECT page, bm25(pages) AS rank, text,
       (SELECT title FROM toc WHERE toc.page <= pages.page
        ORDER BY toc.page DESC, toc.seq DESC LIMIT 1) AS section
FROM pages
WHERE pages MATCH ?
ORDER BY rank
LIMIT ?
''';

/// The best matching pages across [indexes] ({fileKey: path}), with text.
List<PageText> searchPageTextsSync(Map<String, String> indexes, String keywords, {int limit = 6}) {
  final query = toFtsAnyQuery(keywords);
  if (query.isEmpty) return const [];
  final pages = <PageText>[];
  for (final entry in indexes.entries) {
    try {
      final db = openIndex(entry.value);
      try {
        for (final row in db.select(_pageTextSql, [query, limit])) {
          pages.add((
            fileKey: entry.key,
            page: row['page'] as int,
            rank: (row['rank'] as num).toDouble(),
            section: row['section'] as String?,
            text: (row['text'] as String).replaceAll(RegExp(r'[ \t]+'), ' ').trim(),
          ));
        }
      } finally {
        db.close();
      }
    } on SqliteException {
      // Skip an unreadable index rather than failing the whole search.
    }
  }
  pages.sort((a, b) => a.rank.compareTo(b.rank));
  return pages.take(limit).toList();
}

/// The text of one page of a manual and the bookmark it falls under, read
/// from the manual's index; null when the index has no text for it.
({String text, String? section})? pageTextSync(String indexPath, int page) {
  try {
    final db = openIndex(indexPath);
    try {
      final rows = db.select('''
SELECT text,
       (SELECT title FROM toc WHERE toc.page <= pages.page
        ORDER BY toc.page DESC, toc.seq DESC LIMIT 1) AS section
FROM pages WHERE page = ?
''', [page]);
      if (rows.isEmpty) return null;
      final text = (rows.first['text'] as String? ?? '').replaceAll(RegExp(r'[ \t]+'), ' ').trim();
      return text.isEmpty ? null : (text: text, section: rows.first['section'] as String?);
    } finally {
      db.close();
    }
  } on SqliteException {
    return null;
  }
}

/// A stand-in table of contents for a manual without bookmarks (training
/// slides, for one): the first line of each page that reads like a title.
/// A run of pages under the same title keeps only its first page.
List<({int page, String title})> pageHeadingsSync(String indexPath) {
  final out = <({int page, String title})>[];
  try {
    final db = openIndex(indexPath);
    try {
      String? last;
      for (final row in db.select('SELECT page, text FROM pages ORDER BY page')) {
        final title = pageHeading(row['text'] as String? ?? '');
        if (title == null || title.toLowerCase() == last) continue;
        last = title.toLowerCase();
        out.add((page: row['page'] as int, title: title));
      }
    } finally {
      db.close();
    }
  } on SqliteException {
    // No index: no headings.
  }
  return out;
}

/// The first line of a page's text that reads like a title: some letters,
/// not too long, and not a page number or copyright line.
String? pageHeading(String text) {
  for (final raw in text.split('\n')) {
    final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (line.length < 4 || line.length > 90) continue;
    if (RegExp(r'[A-Za-z]').allMatches(line).length < 3) continue;
    if (RegExp(r'^(page|hal(aman)?\.?|slide)?\s*\d+(\s*(of|dari|/)\s*\d+)?$', caseSensitive: false).hasMatch(line)) continue;
    if (RegExp(r'copyright|all rights reserved|©', caseSensitive: false).hasMatch(line)) continue;
    return line;
  }
  return null;
}

/// Finds what the mechanic typed in a page's text the way the index matches
/// it: case does not matter, and the words may be split by spaces, dashes or
/// a line break ("01010-81640" also finds "01010 81640").
RegExp? queryPattern(String text) {
  final words = text
      .split(RegExp(r'[^A-Za-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .map(RegExp.escape)
      .toList();
  if (words.isEmpty) return null;
  return RegExp(words.join(r'[^A-Za-z0-9]*'), caseSensitive: false);
}

/// Each word of [text] on its own, for pages where the index found the
/// words apart from each other.
RegExp? wordsPattern(String text) {
  final words = text
      .split(RegExp(r'[^A-Za-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .map(RegExp.escape)
      .toList();
  if (words.isEmpty) return null;
  return RegExp(words.join('|'), caseSensitive: false);
}

/// A page of one manual that matches a search, and how often the words
/// appear on it (at least 1).
typedef PageMatch = ({int page, int count});

/// The pages of one manual matching a search, and the pattern that marks
/// the matches on them: the words together, or each word apart when the
/// manual has them only apart.
typedef PageSearch = ({List<PageMatch> pages, RegExp? pattern});

/// Every page of one manual's index that matches [text], in page order.
/// Used by the viewer, so a manual read online is searched in full without
/// fetching its pages first.
Future<PageSearch> searchPagesInIndex(String indexPath, String text) {
  final query = toFtsQuery(text);
  if (query.isEmpty) return Future.value((pages: const <PageMatch>[], pattern: null));
  return runInBackground(() => searchPagesInIndexSync(indexPath, query, text), files: [indexPath]);
}

/// Like Xodo, pages with the words together ("starting system") come
/// first: when there are any, pages that only have the words apart are
/// left out, since nothing on them could be marked as the phrase.
PageSearch searchPagesInIndexSync(String indexPath, String ftsQuery, String text) {
  final phrase = queryPattern(text);
  final words = wordsPattern(text);
  final db = openIndex(indexPath);
  try {
    final rows = db.select('SELECT page, text FROM pages WHERE pages MATCH ?', [ftsQuery]);
    /// Pages with their number of [pattern] matches; with [keepEmpty]
    /// also those with none (counted once).
    List<PageMatch> count(RegExp? pattern, {required bool keepEmpty}) {
      final pages = <PageMatch>[];
      for (final row in rows) {
        final n = pattern?.allMatches(row['text'] as String).length ?? 1;
        if (n > 0 || keepEmpty) pages.add((page: row['page'] as int, count: math.max(1, n)));
      }
      return pages..sort((a, b) => a.page.compareTo(b.page));
    }

    final together = count(phrase, keepEmpty: false);
    if (together.isNotEmpty) return (pages: together, pattern: phrase);
    return (pages: count(words, keepEmpty: true), pattern: words);
  } on SqliteException {
    return (pages: const <PageMatch>[], pattern: null);
  } finally {
    db.close();
  }
}
