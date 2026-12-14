// Nyel AI answering while the app is in the background, for the mockup:
// flutter test tool/background_shot_test.dart --update-goldens
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mymanual/src/screens/chat_screen.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';

import '../test/store_test.dart' show fixtureServer;
import 'screenshot_test.dart' show loadFonts;

Future<void> settle(WidgetTester tester, [int n = 4]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

const question = 'D155 brake pressure SL1 rendah, apa penyebabnya';
const answer = 'Penyebab paling umum tekanan SL1 rendah pada D155:\n\n'
    '1. **Filter oli power train tersumbat**: aliran ke valve brake berkurang.\n'
    '2. **Kebocoran seal piston brake**: tekanan turun saat ditahan.\n'
    '3. **Relief valve brake salah setel**: cek setting sesuai nilai standar.\n'
    '4. **Pompa power train aus**: debit turun, terutama saat oli panas.\n\n'
    'Mulai dari filter dan level oli, lalu ukur tekanan di port SL1 dengan mesin full throttle.';

void main() {
  late AppStore store;
  Future<void> open(WidgetTester tester, http.Client client) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    await tester.runAsync(() async {
      await loadFonts();
      final root = Directory.systemTemp.createTempSync('shots');
      store = await AppStore.open(root: root, client: fixtureServer());
      await store.setServerUrl('https://example.test');
      store.setThemeMode('light');
    });
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(dark: false),
        home: ChatScreen(client: client),
      ),
    ));
    await settle(tester);
    await tester.enterText(find.byType(TextField), question);
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await settle(tester, 6);
  }

  testWidgets('1 menjawab', (tester) async {
    final never = Completer<http.Response>();
    await open(tester, MockClient((_) => never.future));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/bg_1_menjawab.png'));
  });

  testWidgets('2 jawaban', (tester) async {
    await open(
      tester,
      MockClient((_) async => http.Response.bytes(
            utf8.encode(jsonEncode({'finish_reason': 'stop', 'message': {'content': answer}})),
            200,
          )),
    );
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/bg_2_jawaban.png'));
  });
}
