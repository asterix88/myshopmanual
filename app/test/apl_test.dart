import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mymanual/main.dart';
import 'package:mymanual/src/apl.dart';
import 'package:mymanual/src/apl_widget.dart';
import 'package:mymanual/src/screens/apl_screen.dart';
import 'package:mymanual/src/screens/search_screen.dart';
import 'package:mymanual/src/store.dart';

import 'store_test.dart' show fixtureCatalog, fixtureServer;

/// test/fixtures served like the R2 bucket (fixtureServer, for clients
/// that wrap it).
Future<http.Response> serveFixture(http.Request r) async {
  final path = r.url.path.replaceFirst(RegExp(r'^/'), '');
  if (path == 'catalog.json') return http.Response(jsonEncode(fixtureCatalog()), 200);
  final file = File('test/fixtures/$path');
  return file.existsSync() ? http.Response.bytes(file.readAsBytesSync(), 200) : http.Response('not found', 404);
}

AplDoc sampleDoc() {
  final entry = AplEntry.fromJson((fixtureCatalog()['apl'] as List).single as Map<String, dynamic>);
  final json = jsonDecode(File('test/fixtures/${entry.json!.path}').readAsStringSync()) as Map<String, dynamic>;
  return parseApl(entry, json);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  // Give up on the first dropped connection.
  setUp(() {
    AppStore.retryDelays = const [];
    clearAplCache();
  });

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
      await store.setServerUrl('https://example.test');
      await store.fetchApls();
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
    // The Unit filter starts on the APL's model; only part numbers are
    // searched from an APL, so no document type chips.
    expect(find.descendant(of: find.byKey(const Key('search-unit')), matching: find.text('PC210')), findsOneWidget);
    expect(find.text('Partsbook'), findsNothing);
    await tester.tap(find.byKey(const Key('search-unit')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('search-unit-PC210')).first);
    await tester.pump();
    await tester.pump();
    expect(find.descendant(of: find.byKey(const Key('search-unit')), matching: find.text('Unit')), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await tester.pump();

    await tester.tap(find.byKey(const Key('search-back')));
    await settle(tester);
    expect(find.byType(AplDocScreen), findsOneWidget);
  });

  test('the home-screen widget shows the first three part numbers', () {
    final data = widgetData(sampleDoc());
    expect(data['title'], 'OVH UC Part II Plan Januari 2027');
    expect(data['meta'], 'PC210 · E5138 · 149 PN');
    final rows = (data['rows'] as List).cast<Map<String, String>>();
    expect(rows, hasLength(3));
    expect([for (final r in rows) r['pn']], ['22U-32-07611', '20Y-27-77110', '20Y-30-00750']);
    expect(rows.first['ref'], 'B5');
    expect(rows.first['qty'], '1');
    expect(rows.first['desc'], isNotEmpty);
    expect([for (final r in rows) r['qty']], everyElement(isNotEmpty));
    expect(AplWidgets.keyOf(sampleDoc().entry), 'TRACK/PC210/${sampleDoc().entry.id}');
  });

  testWidgets('the widget preview is drawn to a PNG', (tester) async {
    final png = await tester.runAsync(() => aplThumbPng(sampleDoc()));
    expect(png, isNotNull);
    expect(png!.sublist(1, 4), 'PNG'.codeUnits);
  });

  testWidgets('a sheet opened from the widget starts at its part number; + explains where widgets are', (tester) async {
    late AppStore store;
    final root = Directory.systemTemp.createTempSync('apl');
    await tester.runAsync(() async {
      store = await AppStore.open(root: root, client: fixtureServer());
      await store.setServerUrl('https://example.test');
      await store.fetchApls();
    });
    await tester.pumpWidget(MyManualApp(store: store));
    await tester.pumpAndSettle();
    final entry = store.catalog.apl.single;
    expect(AplWidgets.entryFor(store, AplWidgets.keyOf(entry)), entry);
    expect(AplWidgets.entryFor(store, 'TRACK/PC210/gone'), isNull);

    final navigator = Navigator.of(tester.element(find.byType(Scaffold).first));
    unawaited(navigator.push(MaterialPageRoute<void>(
      builder: (_) => AplDocScreen(entry: entry, read: store.readApl, fromWidget: true, startCell: 'B7'),
    )));
    await settle(tester);
    expect(find.byType(AplDocScreen), findsOneWidget);
    await settle(tester);
    expect(tester.widget<Text>(find.byKey(const Key('apl-formula'))).data, '20Y-30-00750');
    expect(find.byKey(const Key('apl-search')), findsOneWidget);

    // Not a phone with a launcher here: the + button says where to look.
    await tester.tap(find.byKey(const Key('apl-widget')));
    await settle(tester);
    expect(find.text('Tambahkan widget MyManual dari daftar widget HP'), findsOneWidget);

    unawaited(navigator.push(MaterialPageRoute<void>(
      builder: (_) => AplDocScreen(entry: entry, read: store.readApl, startFind: true),
    )));
    await settle(tester);
    expect(find.byKey(const Key('apl-find-field')), findsOneWidget);

    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const AplListScreen(pickFor: 7))));
    await settle(tester);
    expect(find.text('Pilih APL'), findsOneWidget);
  });

  group('APL from the server', () {
    test('is downloaded in the background after a refresh and read offline', () async {
      var requests = 0;
      final counting = MockClient((r) async {
        if (r.url.path.startsWith('/apl/')) requests++;
        return serveFixture(r);
      });
      final root = Directory.systemTemp.createTempSync('apl-server');
      final store = await AppStore.open(root: root, client: counting);
      await store.setServerUrl('https://example.test');
      final entry = store.catalog.apl.single;
      expect((entry.section, entry.model), ('TRACK', 'PC210'));
      expect(aplModel(entry), 'PC210');
      expect(store.aplReady(entry), isFalse);
      await store.fetchApls();
      expect(store.aplReady(entry), isTrue);
      expect(requests, 1);
      final doc = parseApl(entry, jsonDecode(await store.readApl(entry)) as Map<String, dynamic>);
      expect(doc.sheets.single.name, 'OVH UC 12000');
      expect(requests, 1, reason: 'the phone copy is read, not the server');
      store.dispose();
    });

    Future<AppStore> openList(WidgetTester tester, http.Client client) async {
      late AppStore store;
      await tester.runAsync(() async {
        store = await AppStore.open(root: Directory.systemTemp.createTempSync('apl-list'), client: client);
        await store.setServerUrl('https://example.test');
        await store.fetchApls();
      });
      await tester.pumpWidget(MyManualApp(store: store));
      await settle(tester);
      await tester.ensureVisible(find.byKey(const Key('tool-apl')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('tool-apl')));
      await settle(tester);
      return store;
    }

    testWidgets('no APL for the section yet', (tester) async {
      await openList(tester, fixtureServer(catalog: {...fixtureCatalog()}..remove('apl')));
      expect(find.byKey(const Key('apl-empty')), findsOneWidget);
      expect(find.text('Belum ada APL'), findsOneWidget);
      expect(find.text('APL section TRACK akan tampil di sini'), findsOneWidget);
    });

    testWidgets('never online: retry fetches the list', (tester) async {
      var online = false;
      final store = await openList(
        tester,
        MockClient((r) async => online ? serveFixture(r) : throw const SocketException('offline')),
      );
      expect(find.byKey(const Key('apl-offline')), findsOneWidget);
      expect(find.text('Perlu koneksi internet'), findsOneWidget);
      online = true;
      await tester.tap(find.byKey(const Key('apl-retry')));
      await settle(tester);
      await tester.runAsync(store.fetchApls);
      await settle(tester);
      expect(find.text('PC210'), findsOneWidget);
      expect(find.text('OVH UC Part II Plan Januari 2027'), findsOneWidget);
    });
  });
}
