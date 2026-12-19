import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/screens/viewer_screen.dart';
import 'package:mymanual/src/search.dart';

void main() {
  // Chapters 1 (p.1) and 2 (p.10); chapter 2 has sections on p.10 and p.15,
  // and the p.15 section a subsection on p.17.
  final outline = outlineFromToc(const <TocEntry>[
    (title: 'Bab 1', page: 1, level: 0),
    (title: 'Bab 2', page: 10, level: 0),
    (title: 'Bagian 2.1', page: 10, level: 1),
    (title: 'Bagian 2.2', page: 15, level: 1),
    (title: 'Sub 2.2.1', page: 17, level: 2),
  ]);
  List<String> titles(int page) => [for (final n in bookmarkPathTo(outline, page)) n.title];

  test('finds the deepest bookmark of the page, parents first', () {
    expect(titles(18), ['Bab 2', 'Bagian 2.2', 'Sub 2.2.1']);
    expect(titles(16), ['Bab 2', 'Bagian 2.2']);
    expect(titles(12), ['Bab 2', 'Bagian 2.1']);
    expect(titles(3), ['Bab 1']);
  });

  test('a page before every bookmark has none', () {
    final late = outlineFromToc(const <TocEntry>[(title: 'Bab 1', page: 5, level: 0)]);
    expect(bookmarkPathTo(late, 2), isEmpty);
  });
}
