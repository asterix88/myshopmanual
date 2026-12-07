// Home as on Anas's phone (8 units, quiz card, last read), for mockups:
//   HOME_VARIANT=x flutter test --dart-define=HOME_VARIANT=x tool/home_options_shot_test.dart --update-goldens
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
  final variant = const String.fromEnvironment('HOME_VARIANT', defaultValue: 'a');
  const rank = int.fromEnvironment('QUIZ_RANK');
  testWidgets('home', (tester) async {
    // Screen width in dp and the phone's font size (Setelan > Tampilan).
    final dp = double.parse(Platform.environment['SHOTS_DP'] ?? '392.7');
    final font = double.parse(Platform.environment['SHOTS_FONT'] ?? '1');
    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = Size(dp * 2.75, dp * 2.75 * 2340 / 1080);
    tester.platformDispatcher.textScaleFactorTestValue = font;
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
      final file = store.catalog.files.firstWhere((f) => f.unitId == 'D155A-6R');
      store.setLastRead(file.key, 412, section: 'Track shoe');
      store.setThemeMode(themeMode);
      QuizApi.lastHome = QuizHome({
        'daily': 'belum', 'streak': 0, 'best_streak': 4,
        'xp_week': rank > 0 ? 120 : 0, 'rank_week': rank,
        'questions': 120, 'day': '2026-12-06',
      });
    });
    await tester.pumpWidget(MyManualApp(store: store));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 400));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/home_${variant}_$themeMode.png'));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/home_${variant}_${themeMode}_end.png'));
    // Cari with a typed query, scrolled, to show the bar stays.
    await tester.tap(find.text('Cari').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '511');
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 400));
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/cari_${variant}_$themeMode.png'));
  });
}
