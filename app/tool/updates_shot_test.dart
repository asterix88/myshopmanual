// Update manual page (bell) on the phone and on the web on a PC:
// ignore_for_file: invalid_use_of_visible_for_testing_member
//   THUMBS=/tmp/thumbs flutter test tool/updates_shot_test.dart --update-goldens
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/screens/desktop/layout.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/screens/updates_screen.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';

import '../test/store_test.dart' show fixtureCatalog, fixtureServer, testSession;
import 'screenshot_test.dart' show loadFonts;

void main() {
  final thumbs = Platform.environment['THUMBS'] ?? '/tmp/thumbs';

  Future<AppStore> openStore(WidgetTester tester) async {
    late AppStore store;
    await tester.runAsync(() async {
      await loadFonts();
      final root = Directory.systemTemp.createTempSync('shots');
      final base = fixtureCatalog();
      final unit = (base['units'] as List).single as Map<String, dynamic>;
      final file = (unit['files'] as List).single as Map<String, dynamic>;
      Map<String, dynamic> f(String id, String title, String look, int mb, {String date = '2026-12-22T04:00:00Z'}) {
        final jpg = File('$thumbs/$look.jpg').readAsBytesSync();
        final sha = sha256.convert(jpg).toString();
        File('${root.path}/thumbs/${sha.substring(0, 12)}.jpg')
          ..createSync(recursive: true)
          ..writeAsBytesSync(jpg);
        return {
          ...file, 'id': id, 'title': title, 'updated_at': date,
          'pdf': {...file['pdf'] as Map, 'size': mb * 1000000},
          'thumb': {'path': 'units/$id.jpg', 'size': jpg.length, 'sha256': sha},
        };
      }

      Map<String, dynamic> u(String id, List<Map<String, dynamic>> files) =>
          {...unit, 'id': id, 'name': id, 'files': files};
      final omm210 = f('omm210', 'OMM PC210-10MO', 'omm', 18);
      final pb375 = f('pb375', 'Partsbook D375A-8', 'pb', 96);
      Map<String, dynamic> catalog(List<Map<String, dynamic>> units) => {...base, 'units': units};

      // Last week: the user has two manuals on the phone.
      final before = catalog([u('PC210-10MO', [omm210]), u('D375A-8', [pb375]), u('PC2000-11R', [])]);
      store = await AppStore.open(root: root, client: fixtureServer(catalog: before));
      await store.setServerUrl('https://example.test');
      await store.signIn(testSession(), refreshNow: false);
      for (final file in store.catalog.files) {
        await store.download(file, unitName: file.unitId);
      }
      store.dispose();

      // Today: new manuals, a new OMM version, the partsbook withdrawn.
      final newOmm = {...omm210, 'pdf': {...omm210['pdf'] as Map, 'sha256': 'f' * 64}, 'updated_at': '2026-12-23T03:00:00Z'};
      final now = catalog([
        u('PC210-10MO', [newOmm, f('tr210', 'Training Hydraulic PC210', 'tr', 48, date: '2026-12-23T02:00:00Z')]),
        u('D375A-8', [f('sd375', 'Electrical Diagram D375A-8', 'sd', 12, date: '2026-12-20T02:00:00Z')]),
        u('PC2000-11R', [f('sm2000', 'Shop Manual PC2000-11R', 'sm', 212, date: '2026-12-23T01:00:00Z')]),
      ]);
      store = await AppStore.open(root: root, client: fixtureServer(catalog: now));
      await store.refresh();
      // D375A-8 was opened already: its updates are listed as earlier ones.
      store.markUnitUpdatesSeen('D375A-8');
    });
    return store;
  }

  Future<void> settle(WidgetTester tester) async {
    // Pictures load and decode outside the fake clock.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  for (final dark in [false, true]) {
    testWidgets('phone, ${dark ? 'dark' : 'light'}', (tester) async {
      tester.view.devicePixelRatio = 2.75;
      tester.view.physicalSize = const Size(1080, 2340);
      addTearDown(tester.view.reset);
      final store = await openStore(tester);
      if (dark) store.setThemeMode('dark');
      await tester.pumpWidget(StoreScope(
        store: store,
        child: MaterialApp(theme: buildTheme(dark: dark), debugShowCheckedModeBanner: false, home: const UpdatesScreen()),
      ));
      await settle(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/update_hp_${dark ? 'gelap' : 'terang'}.png'));
    });
  }

  testWidgets('web on a PC', (tester) async {
    debugWebLayout = true;
    addTearDown(() => debugWebLayout = null);
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(2560, 1500);
    addTearDown(tester.view.reset);
    final store = await openStore(tester);
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(theme: buildTheme(dark: false), debugShowCheckedModeBanner: false, home: const UpdatesScreen()),
    ));
    await settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/update_web.png'));
  });
}
