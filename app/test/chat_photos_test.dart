import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mymanual/src/ai.dart';
import 'package:mymanual/src/screens/chat_screen.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';

import 'store_test.dart' show fixtureServer;

void main() {
  testWidgets('a question with photos that fails to send puts them back in the input', (tester) async {
    AiChat.retryDelay = Duration.zero;
    late AppStore store;
    late File photo;
    await tester.runAsync(() async {
      final root = Directory.systemTemp.createTempSync('chat');
      store = await AppStore.open(root: root, client: fixtureServer());
      await store.setServerUrl('https://example.test');
      photo = File('${root.path}/p.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
    });
    final offline = MockClient((_) async => throw const SocketException('no connection'));
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(theme: buildTheme(dark: false), home: ChatScreen(client: offline, photos: [photo])),
    ));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Kirim'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Kode apa ini?');
    await tester.tap(find.byTooltip('Kirim'));
    // The question, then the failed answer, are saved to the phone before
    // the photos come back.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    // The thumbnail with its × is back, and so are the words.
    expect(find.bySemanticsLabel('Hapus foto'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Kode apa ini?'), findsOneWidget);
    store.dispose();
  });
}
