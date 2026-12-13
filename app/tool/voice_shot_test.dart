// Nyel AI by voice, for the mockup: flutter test tool/voice_shot_test.dart --update-goldens
// SHOTS_THEME=dark for the dark theme.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mymanual/src/screens/chat_screen.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';
import 'package:mymanual/src/voice.dart';

import '../test/store_test.dart' show fixtureServer;
import 'screenshot_test.dart' show loadFonts;

final dark = Platform.environment['SHOTS_THEME'] == 'dark';

class ShotVoice implements VoiceInput {
  void Function(String)? words;
  void Function(String?)? end;

  @override
  Future<String?> start({
    required void Function(String words) onWords,
    required void Function(double level) onLevel,
    required void Function(String? error) onEnd,
  }) async {
    words = onWords;
    end = onEnd;
    onLevel(0.7);
    return null;
  }

  @override
  Future<void> stop() async => end?.call(null);

  @override
  Future<void> cancel() async {}
}

Future<void> settle(WidgetTester tester, [int n = 4]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  late AppStore store;
  Future<ShotVoice> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    await tester.runAsync(() async {
      await loadFonts();
      final root = Directory.systemTemp.createTempSync('shots');
      store = await AppStore.open(root: root, client: fixtureServer());
      await store.setServerUrl('https://example.test');
      store.setThemeMode(dark ? 'dark' : 'light');
    });
    final voice = ShotVoice();
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(dark: dark),
        home: ChatScreen(client: MockClient((_) async => http.Response('{}', 500)), voice: voice),
      ),
    ));
    await settle(tester);
    return voice;
  }

  Future<void> shot(String name) =>
      expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/${dark ? 'd_' : ''}suara_$name.png'));

  const said = 'D155 brake pressure SL1 rendah, apa penyebabnya';

  testWidgets('1 mulai', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Bicara'));
    await settle(tester);
    await shot('1_mulai');
  });

  testWidgets('2 mendengarkan', (tester) async {
    final voice = await open(tester);
    await tester.tap(find.byTooltip('Bicara'));
    await settle(tester, 1);
    voice.words!(said);
    await settle(tester);
    await shot('2_mendengarkan');
  });

  testWidgets('3 teks di kolom', (tester) async {
    final voice = await open(tester);
    await tester.tap(find.byTooltip('Bicara'));
    await settle(tester, 1);
    voice.words!(said);
    await settle(tester, 1);
    await tester.tap(find.byTooltip('Selesai'));
    await settle(tester);
    await shot('3_teks');
  });

  testWidgets('4 tidak terdengar', (tester) async {
    debugDisableShadows = false;
    final voice = await open(tester);
    await tester.tap(find.byTooltip('Bicara'));
    await settle(tester, 1);
    voice.end!('Suara tidak terdengar');
    await settle(tester, 3);
    await shot('4_tidak_terdengar');
    debugDisableShadows = true;
  });

  testWidgets('5 mode belajar', (tester) async {
    final voice = await open(tester);
    await tester.tap(find.byType(Switch));
    await settle(tester, 8);
    await tester.tap(find.byTooltip('Bicara'));
    await settle(tester, 1);
    voice.words!('Karena tekanan oli ke brake kurang');
    await settle(tester);
    await shot('5_belajar');
  });
}
