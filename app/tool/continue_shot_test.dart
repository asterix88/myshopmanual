// Home's continue card (with its ×) and a unit page's 'Terakhir dibuka', for the mockup:
//   SHOTS_THEME=dark flutter test tool/continue_shot_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/main.dart';
import 'package:mymanual/src/quiz.dart';
import 'package:mymanual/src/store.dart';

import '../test/store_test.dart' show fixtureCatalog, fixtureServer, testSession;
import 'screenshot_test.dart' show loadFonts;

void main() {
  final themeMode = Platform.environment['SHOTS_THEME'] ?? 'light';
  testWidgets('continue cards', (tester) async {
    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    late AppStore store;
    await tester.runAsync(() async {
      await loadFonts();
      final catalog = fixtureCatalog();
      final unit = (catalog['units'] as List).single as Map<String, dynamic>;
      catalog['units'] = [
        for (final id in ['PC2000-11R', 'PC1250-11', 'CAT395', 'PC500LC-10', 'PC210-10MO'])
          {...unit, 'id': id, 'name': id, 'kind': 'Excavator'},
        for (final id in ['D375A-8', 'D155A-6R', 'D85ESS-2'])
          {...unit, 'id': id, 'name': id, 'kind': 'Bulldozer'},
      ];
      final root = Directory.systemTemp.createTempSync('shots');
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
      await store.signIn(testSession(), refreshNow: false);
      final pc210 = store.catalog.files.firstWhere((f) => f.unitId == 'PC210-10MO');
      final d155 = store.catalog.files.firstWhere((f) => f.unitId == 'D155A-6R');
      await store.download(pc210, unitName: pc210.unitId);
      await store.download(d155, unitName: d155.unitId);
      store.setLastRead(pc210.key, 236, section: 'Swing machinery');
      store.setLastRead(d155.key, 412, section: 'Track shoe');
      store.setThemeMode(themeMode);
      QuizApi.lastHome = QuizHome({
        'daily': 'belum', 'streak': 0, 'best_streak': 4, 'xp_week': 0, 'rank_week': 0,
        'questions': 120, 'day': '2026-12-21',
      });
    });
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    await tester.pumpWidget(MyManualApp(store: store));
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/lanjut_home_$themeMode.png'));
    await tester.tap(find.byTooltip('Tutup').first);
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/lanjut_home_tutup_$themeMode.png'));
    await tester.tap(find.text('Excavator').first);
    await settle();
    await tester.tap(find.text('PC210-10MO').first);
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/lanjut_unit_$themeMode.png'));
  });
}
