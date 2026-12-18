// Home and folders of Section Wheel with the unit pictures:
//   flutter test tool/wheel_units_shot_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/main.dart';
import 'package:mymanual/src/store.dart';

import '../test/store_test.dart' show fixtureCatalog, fixtureServer, testSession;
import 'screenshot_test.dart' show loadFonts;

void main() {
  final themeMode = Platform.environment['SHOTS_THEME'] ?? 'light';
  testWidgets('wheel units', (tester) async {
    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = Size(392.7 * 2.75, 392.7 * 2.75 * 2340 / 1080);
    late AppStore store;
    await tester.runAsync(() async {
      await loadFonts();
      final catalog = fixtureCatalog();
      final unit = (catalog['units'] as List).single as Map<String, dynamic>;
      const units = {
        'HD 785-7': 'HD', 'CAT 777E': 'HD', 'AROCS 48X45K': 'DT', 'AROCS 40X42K': 'DT',
        'GD825A-2': 'GRADER', 'GD705-5': 'GRADER', 'SV 700TF': 'COMPACTOR',
      };
      catalog['units'] = [
        for (final e in units.entries)
          {...unit, 'id': e.key, 'name': e.key, 'section': 'WHEEL', 'kelompok': e.value},
      ];
      final root = Directory.systemTemp.createTempSync('shots');
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
      await store.signIn(testSession(admin: true), refreshNow: false);
      store.setThemeMode(themeMode);
    });
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    await tester.pumpWidget(MyManualApp(store: store));
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/wheel_home_$themeMode.png'));
    for (final folder in ['HD', 'DT', 'Grader', 'Compactor']) {
      final f = find.text(folder);
      if (f.evaluate().isEmpty) {
        debugPrint('no folder $folder');
        continue;
      }
      await tester.ensureVisible(f.first);
      await tester.tap(f.first);
      await settle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/wheel_${folder.toLowerCase()}_$themeMode.png'));
      await tester.pageBack();
      await settle();
    }
  });
}
