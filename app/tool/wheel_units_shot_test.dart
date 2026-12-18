// Home and folders of Sections Wheel and Support with the unit pictures:
//   flutter test tool/wheel_units_shot_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/main.dart';
import 'package:mymanual/src/models.dart';
import 'package:mymanual/src/screens/machine_screen.dart';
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
        // Section Support (folder names guessed for the preview)
        'XAHS 38KD': 'COMPRESSOR', 'DIECI SAMSON 75.10': 'TELEHANDLER', '2528CH-6X4': 'CRANE TRUCK',
        '2528RMC-6X4': 'LUBE TRUCK', 'B6+': 'TOWER LAMP', 'SAI 400': 'WELDING MACHINE', 'PS 100': 'GENSET',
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
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/wheel_home2_$themeMode.png'));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 500));
    await settle();
    for (final folder in ['HD', 'DT', 'Grader', 'Compactor', 'Compressor', 'Telehandler', 'Crane Truck', 'Lube Truck', 'Tower Lamp', 'Welding Machine', 'Genset']) {
      tester.state<NavigatorState>(find.byType(Navigator).first).push(
        MaterialPageRoute<void>(builder: (_) => MachineScreen(machine: Machine(folder.toUpperCase()))),
      );
      await settle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/wheel_${folder.toLowerCase()}_$themeMode.png'));
      await tester.pageBack();
      await settle();
    }
  });
}
