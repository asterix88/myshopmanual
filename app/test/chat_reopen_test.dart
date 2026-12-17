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

import 'store_test.dart' show fixtureServer;

void main() {
  testWidgets('a question asked from a manual page survives closing the chat while the AI works', (tester) async {
    late AppStore store;
    await tester.runAsync(() async {
      final root = Directory.systemTemp.createTempSync('chat');
      store = await AppStore.open(root: root, client: fixtureServer());
      await store.setServerUrl('https://example.test');
    });
    final reply = Completer<http.Response>();
    final worker = MockClient((_) => reply.future);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(navigatorKey: navigator, theme: buildTheme(dark: false), home: const Scaffold()),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // Opened over the manual, asked, then back to the manual at once.
    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => ChatScreen(client: worker)));
    await settle();
    await tester.enterText(find.byType(TextField), 'Tekanan SL1 rendah');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await settle();
    navigator.currentState!.pop();
    await settle();

    // Opened again: the question is there and the AI is still working.
    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => ChatScreen(client: worker)));
    await settle();
    expect(find.text('Tekanan SL1 rendah'), findsOneWidget);
    expect(find.text('Memahami pertanyaan…'), findsOneWidget);

    reply.complete(http.Response.bytes(
      utf8.encode(jsonEncode({'finish_reason': 'stop', 'message': {'content': 'Cek filter oli.'}})),
      200,
    ));
    await settle();
    await settle();
    expect(find.text('Tekanan SL1 rendah'), findsOneWidget);
    expect(find.text('Cek filter oli.'), findsOneWidget);
    expect(find.text('Memahami pertanyaan…'), findsNothing);
    store.dispose();
  });
}
