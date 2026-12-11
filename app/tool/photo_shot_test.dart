// Nyel AI with photos, for the mockup: flutter test tool/photo_shot_test.dart --update-goldens
// Photos come from PHOTOS_DIR (monitor.jpg, roller.jpg, hose.jpg, plate.jpg).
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

final dir = Platform.environment['PHOTOS_DIR'] ?? '/home/user/mock/photos';
final dark = Platform.environment['SHOTS_THEME'] == 'dark';
File photo(String name) => File('$dir/$name.jpg');

Future<void> settle(WidgetTester tester, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

http.Client worker(String answer, {Completer<void>? hold}) {
  var round = 0;
  return MockClient((_) async {
    round++;
    if (hold != null) await hold.future;
    final reply = round == 1
        ? {
            'message': {
              'role': 'assistant',
              'content': null,
              'tool_calls': [
                {
                  'id': 'c1',
                  'type': 'function',
                  'function': {'name': 'search_manuals', 'arguments': jsonEncode({'query': 'filter', 'unit': ''})},
                },
              ],
            },
          }
        : {'message': {'role': 'assistant', 'content': answer}};
    return http.Response(jsonEncode(reply), 200);
  });
}

void main() {
  late AppStore store;
  Future<void> setUp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    await tester.runAsync(() async {
      await loadFonts();
      final root = Directory.systemTemp.createTempSync('shots');
      store = await AppStore.open(root: root, client: fixtureServer());
      await store.setServerUrl('https://example.test');
      store.setThemeMode(dark ? 'dark' : 'light');
      await store.download(store.catalog.files.single, unitName: 'TEST1-1');
    });
  }

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(dark: dark), home: screen),
    ));
    await settle(tester);
  }

  Future<void> shot(String name) =>
      expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/${dark ? 'd_' : ''}foto_$name.png'));

  testWidgets('1 kolom', (tester) async {
    await setUp(tester);
    await show(tester, ChatScreen(client: worker('')));
    await shot('1_kolom');
  });

  testWidgets('2 sheet', (tester) async {
    await setUp(tester);
    await show(tester, ChatScreen(client: worker('')));
    await tester.tap(find.byTooltip('Tambah foto'));
    await tester.pumpAndSettle();
    await shot('2_sheet');
  });

  testWidgets('3 satu foto', (tester) async {
    await setUp(tester);
    await show(tester, ChatScreen(client: worker(''), photos: [photo('monitor')]));
    await tester.enterText(find.byType(TextField), 'PC210 bunyi alarm, muncul kode ini');
    await settle(tester);
    await shot('3_satu_foto');
  });

  testWidgets('4 batas', (tester) async {
    // Real soft shadow under the snackbar, not the test's solid outline.
    debugDisableShadows = false;
    await setUp(tester);
    await show(tester, ChatScreen(client: worker(''), photos: [photo('hose'), photo('plate'), photo('roller'), photo('monitor')]));
    await tester.enterText(find.byType(TextField), 'Hose ini bocor, part number-nya apa?');
    await tester.tap(find.byTooltip('Tambah foto'));
    await settle(tester, 3);
    await shot('4_batas');
    debugDisableShadows = true;
  });

  const monitorAnswer = 'Di layar terbaca kode **E15** dengan failure code **CA431**.\n\n'
      'Tabel troubleshooting CA431 memuat penyebab dan langkah cek [S1]:\n'
      '1. Cek konektor sensor sesuai tabel tersebut.\n'
      '2. Ukur tahanan harness pada pin yang disebut di tabel.\n'
      '3. Hapus kode, start engine, lihat apakah muncul lagi.';

  testWidgets('5 mengirim', (tester) async {
    await setUp(tester);
    final hold = Completer<void>();
    await show(tester, ChatScreen(client: worker(monitorAnswer, hold: hold), photos: [photo('monitor')]));
    await tester.enterText(find.byType(TextField), 'PC210 bunyi alarm, muncul kode ini');
    await tester.tap(find.byTooltip('Kirim'));
    await settle(tester, 12);
    await shot('5_mengirim');
    hold.complete();
    await settle(tester);
  });

  // The question's photo before it has loaded (the first moments after Kirim).
  testWidgets('5b foto dimuat', (tester) async {
    await setUp(tester);
    final hold = Completer<void>();
    // A photo the bubble has not drawn yet: copied fresh, so not in the cache.
    late File fresh;
    await tester.runAsync(() async {
      fresh = await photo('monitor').copy('${Directory.systemTemp.createTempSync('p').path}/m.jpg');
    });
    await show(tester, ChatScreen(client: worker(monitorAnswer, hold: hold), photos: [fresh]));
    await tester.enterText(find.byType(TextField), 'PC210 bunyi alarm, muncul kode ini');
    await tester.tap(find.byTooltip('Kirim'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await shot('5b_foto_dimuat_${Platform.environment['SHOT_TAG'] ?? 'sesudah'}');
    hold.complete();
    await settle(tester);
  });

  testWidgets('6 jawaban monitor', (tester) async {
    await setUp(tester);
    await show(tester, ChatScreen(client: worker(monitorAnswer), photos: [photo('monitor')]));
    await tester.enterText(find.byType(TextField), 'PC210 bunyi alarm, muncul kode ini');
    await tester.tap(find.byTooltip('Kirim'));
    await settle(tester, 10);
    await tester.pumpAndSettle();
    await settle(tester);
    await shot('6_jawaban_monitor');
  });

  testWidgets('7 jawaban komponen', (tester) async {
    await setUp(tester);
    await show(
        tester,
        ChatScreen(
            client: worker('Dari posisinya di atas track, ini kemungkinan besar **carrier roller**. '
                'Rembesan di sisi roller biasanya dari floating seal.\n\n'
                'Cara bongkar pasang [S1] dan nomor part [S2] ada di sumber berikut.'),
            photos: [photo('roller')]));
    await tester.enterText(find.byType(TextField), 'D155 ini komponen apa? Bocor oli');
    await tester.tap(find.byTooltip('Kirim'));
    await settle(tester, 10);
    await tester.pumpAndSettle();
    await settle(tester);
    await shot('7_jawaban_komponen');
  });

  testWidgets('8 layar penuh', (tester) async {
    await setUp(tester);
    await show(tester, ChatScreen(client: worker(monitorAnswer), photos: [photo('monitor')]));
    await tester.enterText(find.byType(TextField), 'PC210 bunyi alarm, muncul kode ini');
    await tester.tap(find.byTooltip('Kirim'));
    await settle(tester, 10);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    await settle(tester);
    await shot('8_layar_penuh');
  });
}
