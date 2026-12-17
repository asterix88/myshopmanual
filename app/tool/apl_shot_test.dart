// APL screens for mockups and review:
//   flutter test tool/apl_shot_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/main.dart';
import 'package:mymanual/src/store.dart';

import '../test/apl_test.dart' show sampleDoc, settle;
import '../test/store_test.dart' show fixtureCatalog, fixtureServer;
import 'screenshot_test.dart' show loadFonts;

Future<void> loadCellFont() async {
  // Android draws the sheet in Roboto; Liberation Sans has the same widths
  // as Arial, close enough for a picture.
  final f = FontLoader('Roboto');
  for (final w in ['Regular', 'Bold']) {
    final file = File('/usr/share/fonts/truetype/liberation/LiberationSans-$w.ttf');
    if (file.existsSync()) f.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await f.load();
}

void main() {
  for (final landscape in [false, true]) {
    testWidgets('apl ${landscape ? 'landscape' : 'portrait'}', (tester) async {
      tester.view.devicePixelRatio = 2.75;
      tester.view.physicalSize = const Size(1080, 2340);
      late AppStore store;
      await tester.runAsync(() async {
        await loadFonts();
        await loadCellFont();
        store = await AppStore.open(root: Directory.systemTemp.createTempSync('apl'), client: fixtureServer());
        await store.setServerUrl('https://example.test');
        await store.fetchApls();
      });
      await tester.pumpWidget(MyManualApp(store: store));
      await settle(tester);
      if (!landscape) {
        await tester.ensureVisible(find.byKey(const Key('tool-apl')));
        await settle(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/apl_0_home.png'));
      }
      await tester.ensureVisible(find.byKey(const Key('tool-apl')));
      await tester.tap(find.byKey(const Key('tool-apl')));
      await settle(tester);
      if (!landscape) await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/apl_1_list.png'));
      await tester.tap(find.text('OVH UC Part II Plan Januari 2027'));
      await settle(tester);
      if (landscape) {
        tester.view.physicalSize = const Size(2340, 1080);
        await settle(tester);
      }
      final sheet = sampleDoc().sheets.single;
      final b7 = sheet.rectOf(sheet.cells.firstWhere((c) => c.ref == 'B7'));
      await tester.tapAt(tester.getTopLeft(find.byKey(const Key('apl-grid'))) + b7.center);
      await tester.pump();
      final tag = landscape ? '4_landscape' : '2_sheet';
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/apl_$tag.png'));
      if (!landscape) {
        await tester.tap(find.byKey(const Key('apl-find')));
        await tester.pump();
        await tester.enterText(find.byKey(const Key('apl-find-field')), 'o-ring');
        await settle(tester);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        FocusManager.instance.primaryFocus?.unfocus();
        await settle(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/apl_6_find.png'));
        await tester.enterText(find.byKey(const Key('apl-find-field')), '20Y-30-00750');
        await settle(tester);
        await tester.tap(find.byKey(const Key('apl-find')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('apl-search')));
        await settle(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/apl_3_cari.png'));
      }
    });
  }

  testWidgets('apl empty', (tester) async {
    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    late AppStore store;
    await tester.runAsync(() async {
      await loadFonts();
      store = await AppStore.open(
        root: Directory.systemTemp.createTempSync('apl-empty'),
        client: fixtureServer(catalog: {...fixtureCatalog()}..remove('apl')),
      );
      await store.setServerUrl('https://example.test');
    });
    await tester.pumpWidget(MyManualApp(store: store));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('tool-apl')));
    await tester.tap(find.byKey(const Key('tool-apl')));
    await settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/apl_7_empty.png'));
  });
}
