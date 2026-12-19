// Cari's unit and type filters, for review: flutter test tool/cari_filter_shot_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/screens/search_screen.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';

import '../test/store_test.dart' show fixtureServer;
import 'screenshot_test.dart' show loadFonts;

void main() {
  testWidgets('Cari filters', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    late AppStore store;
    await tester.runAsync(() async {
      await loadFonts();
      store = await AppStore.open(root: Directory.systemTemp.createTempSync('shots'), client: fixtureServer());
      await store.setServerUrl('https://example.test');
    });
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(dark: false),
        home: const Scaffold(body: SearchScreen()),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('OMM'));
    await tester.pump(const Duration(seconds: 1));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/cari_filter_1.png'));
    await tester.tap(find.byKey(const Key('search-unit')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('search-unit-TEST1')).first);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/cari_filter_2.png'));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async => store.dispose());
  });
}
