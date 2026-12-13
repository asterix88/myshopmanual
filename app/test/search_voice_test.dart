import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/screens/search_screen.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';

import 'chat_voice_test.dart' show FakeVoice;
import 'store_test.dart' show fixtureServer;

void main() {
  late AppStore store;

  Future<void> open(WidgetTester tester, FakeVoice voice) async {
    await tester.runAsync(() async {
      final root = Directory.systemTemp.createTempSync('search-voice');
      store = await AppStore.open(root: root, client: fixtureServer());
    });
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(dark: false),
          home: SearchScreen(voice: voice),
        ),
      ),
    );
    await tester.pump();
  }

  tearDown(() => store.dispose());

  testWidgets('what is heard goes into the search box', (tester) async {
    final voice = FakeVoice();
    await open(tester, voice);
    await tester.tap(find.byTooltip('Cari dengan suara'));
    await tester.pumpAndSettle();
    expect(find.text('Mendengarkan'), findsOneWidget);

    voice.words!('track roller torque');
    await tester.pump();
    expect(find.text('track roller torque'), findsOneWidget);

    voice.end!(null);
    await tester.pumpAndSettle();
    expect(find.text('Mendengarkan'), findsNothing);
    expect(find.widgetWithText(TextField, 'track roller torque'), findsOneWidget);
    expect(store.recentSearches.first, 'track roller torque');
  });

  testWidgets('nothing heard: a notice with Coba lagi', (tester) async {
    final voice = FakeVoice();
    await open(tester, voice);
    await tester.tap(find.byTooltip('Cari dengan suara'));
    await tester.pumpAndSettle();
    voice.end!('Suara tidak terdengar');
    await tester.pumpAndSettle();
    expect(find.text('Mendengarkan'), findsNothing);
    expect(find.widgetWithText(SnackBar, 'Suara tidak terdengar'), findsOneWidget);
    expect(find.widgetWithText(SnackBar, 'Coba lagi'), findsOneWidget);
  });

  testWidgets('Batal drops the words', (tester) async {
    final voice = FakeVoice();
    await open(tester, voice);
    await tester.tap(find.byTooltip('Cari dengan suara'));
    await tester.pumpAndSettle();
    voice.words!('salah dengar');
    await tester.pump();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(voice.cancelled, isTrue);
    expect(find.text('Mendengarkan'), findsNothing);
    expect(find.widgetWithText(TextField, 'salah dengar'), findsNothing);
  });
}
