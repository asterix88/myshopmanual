import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/main.dart';
import 'package:mymanual/src/apl.dart';
import 'package:mymanual/src/screens/apl_screen.dart';
import 'package:mymanual/src/screens/search_screen.dart';
import 'package:mymanual/src/store.dart';

import 'store_test.dart' show fixtureServer;

AplDoc sampleDoc() {
  final index = jsonDecode(File('assets/apl/index.json').readAsStringSync()) as List;
  final entry = AplEntry.fromJson(index.first as Map<String, dynamic>);
  final json = jsonDecode(File('assets/apl/${entry.id}.json').readAsStringSync()) as Map<String, dynamic>;
  return parseApl(entry, json);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  test('the APL sheet keeps Excel\'s cells, merges and part numbers', () {
    final doc = sampleDoc();
    expect(doc.entry.code, 'E5138');
    expect(doc.entry.unit, 'PC210-10M0');
    // SUMMARY COST is hidden in the file, so only the visible sheet shows.
    expect([for (final s in doc.sheets) s.name], ['OVH UC 12000']);
    final sheet = doc.sheets[doc.start];
    final title = sheet.cells.firstWhere((c) => c.row == 1 && c.col == 1);
    expect(title.text, 'APL OVH UNDERCARRIAGE');
    expect((title.colSpan, title.rowSpan), (8, 2));
    final b7 = sheet.cells.firstWhere((c) => c.ref == 'B7');
    expect(b7.text, '20Y-30-00750');
    expect(b7.partNumber, isTrue);
    expect(sheet.cells.firstWhere((c) => c.ref == 'B3').partNumber, isFalse);
    expect(sheet.cells.firstWhere((c) => c.ref == 'E5').text, 'Rp 135.133.000,00');
    final section = sheet.cells.firstWhere((c) => c.ref == 'A4');
    expect(section.style.fill, const Color(0xFF002060));
    expect(section.style.color, Colors.white);
    expect(sheet.cells.where((c) => c.partNumber), hasLength(149));
    expect(sheet.cellAt(sheet.rectOf(b7).center), b7);
    // Header row and part number column stay in view; rows are finger-sized.
    expect((sheet.headerRow, sheet.pnCol), (3, 2));
    expect(sheet.rowHeight.every((h) => h == 0 || h >= minRowHeight), isTrue);
    expect(sheet.find('track roller'), hasLength(3));
    expect(columnName(28), 'AB');
    expect(tidyAplTitle('OVH UC PART II PLAN JANUARI 2027'), 'OVH UC Part II Plan Januari 2027');
    expect(aplModel(doc.entry), 'PC210');
  });

  testWidgets('APL opens from Home; a tapped part number searches Cari over the sheet', (tester) async {
    late AppStore store;
    final root = Directory.systemTemp.createTempSync('apl');
    await tester.runAsync(() async {
      store = await AppStore.open(root: root, client: fixtureServer());
    });
    await tester.pumpWidget(MyManualApp(store: store));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('tool-apl')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tool-apl')));
    await settle(tester);
    expect(find.byType(AplListScreen), findsOneWidget);
    expect(find.text('OVH UC Part II Plan Januari 2027'), findsOneWidget);

    await tester.tap(find.text('OVH UC Part II Plan Januari 2027'));
    await settle(tester);
    expect(find.byType(AplDocScreen), findsOneWidget);
    expect(find.byKey(const Key('apl-search')), findsNothing);

    final sheet = sampleDoc().sheets.single;
    final b7 = sheet.rectOf(sheet.cells.firstWhere((c) => c.ref == 'B7'));
    await tester.tapAt(tester.getTopLeft(find.byKey(const Key('apl-grid'))) + b7.center);
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('apl-formula'))).data, '20Y-30-00750');
    expect(find.byKey(const Key('apl-search')), findsOneWidget);

    // A description cell is picked too, but has no search button.
    final c7 = sheet.rectOf(sheet.cells.firstWhere((c) => c.ref == 'C7'));
    await tester.tapAt(tester.getTopLeft(find.byKey(const Key('apl-grid'))) + c7.center);
    await tester.pump();
    expect(find.byKey(const Key('apl-search')), findsNothing);

    // Find in the sheet: matches counted, next moves on.
    await tester.tap(find.byKey(const Key('apl-find')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('apl-find-field')), 'track roller');
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('apl-find-count'))).data, '1/3');
    await tester.tap(find.byKey(const Key('apl-find-next')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('apl-find-count'))).data, '2/3');
    await tester.tap(find.byKey(const Key('apl-find')));
    await tester.pump();

    await tester.tapAt(tester.getTopLeft(find.byKey(const Key('apl-grid'))) + b7.center);
    await tester.pump();
    await tester.tap(find.byKey(const Key('apl-search')));
    await settle(tester);
    final search = tester.widget<SearchScreen>(find.byType(SearchScreen).last);
    expect(search.initialQuery, '20Y-30-00750');
    expect(find.widgetWithText(TextField, '20Y-30-00750'), findsOneWidget);
    expect(search.model, 'PC210');
    expect(find.byKey(const Key('search-model')), findsOneWidget);
    // Only part numbers are searched from an APL: no document type chips.
    expect(find.widgetWithText(ChoiceChip, 'Semua'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Partsbook'), findsNothing);
    await tester.tap(find.byKey(const Key('search-model')));
    await tester.pump();
    expect(find.byKey(const Key('search-model')), findsNothing);

    await tester.tap(find.byKey(const Key('search-back')));
    await settle(tester);
    expect(find.byType(AplDocScreen), findsOneWidget);
  });
}
