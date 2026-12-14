// Nyel AI answer written out word by word, frames for the preview video:
// flutter test tool/typing_shot_test.dart --update-goldens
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
import 'background_shot_test.dart' show answer, question;
import 'screenshot_test.dart' show loadFonts;

final dark = Platform.environment['SHOTS_THEME'] == 'dark';

void main() {
  testWidgets('typing frames', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    late AppStore store;
    await tester.runAsync(() async {
      await loadFonts();
      final root = Directory.systemTemp.createTempSync('shots');
      store = await AppStore.open(root: root, client: fixtureServer());
      await store.setServerUrl('https://example.test');
      store.setThemeMode(dark ? 'dark' : 'light');
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final reply = Completer<http.Response>();
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(dark: dark),
        home: ChatScreen(client: MockClient((_) => reply.future)),
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.enterText(find.byType(TextField), question);
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    final prefix = dark ? 'd_' : '';
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('frames/${prefix}f000.png'));
    reply.complete(http.Response.bytes(
      utf8.encode(jsonEncode({'finish_reason': 'stop', 'message': {'content': answer}})),
      200,
    ));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    // 25 frames a second until the card is complete.
    for (var f = 1; f <= 80; f++) {
      await tester.pump(const Duration(milliseconds: 40));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('frames/$prefix${'f${f.toString().padLeft(3, '0')}'}.png'),
      );
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    store.dispose();
  });
}
