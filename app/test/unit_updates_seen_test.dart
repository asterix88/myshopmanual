import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/screens/desktop/desktop_unit.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/screens/unit_screen.dart';
import 'package:mymanual/src/store.dart';

import 'store_test.dart' show fixtureCatalog, fixtureServer;

void main() {
  /// A store whose server just added a manual to the fixture unit.
  Future<AppStore> storeWithNewManual(WidgetTester tester) async {
    final catalog = fixtureCatalog();
    final root = Directory.systemTemp.createTempSync('unit-seen');
    late AppStore store;
    await tester.runAsync(() async {
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
      store.dispose();
      final unit = (catalog['units'] as List).single as Map<String, dynamic>;
      final file = (unit['files'] as List).single as Map<String, dynamic>;
      unit['files'] = [file, {...file, 'id': 'Shop_Manual_New'}];
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.refresh();
    });
    expect(store.unseenUpdates, hasLength(1));
    return store;
  }

  for (final (name, page) in [
    ('phone unit page', (String id) => UnitScreen(unitId: id)),
    ('web unit page', (String id) => DesktopUnitScreen(unitId: id)),
  ]) {
    testWidgets('opening the $name clears its updates from the bell', (tester) async {
      final store = await storeWithNewManual(tester);
      final unitId = store.unseenUpdates.single.file.unitId;
      await tester.pumpWidget(StoreScope(store: store, child: MaterialApp(home: page(unitId))));
      await tester.pump();
      expect(store.unseenUpdates, isEmpty);
      expect(store.listedUpdates, hasLength(1));
      // Let the state save (400 ms timer) run before the test ends.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    });
  }
}
