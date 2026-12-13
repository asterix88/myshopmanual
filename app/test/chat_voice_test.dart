import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mymanual/src/screens/chat_screen.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';
import 'package:mymanual/src/voice.dart';

import 'store_test.dart' show fixtureServer;

/// Hears what the test says, like the phone's recognizer.
class FakeVoice implements VoiceInput {
  FakeVoice({this.startError});

  final String? startError;
  void Function(String)? words;
  void Function(String?)? end;
  bool cancelled = false;

  @override
  Future<String?> start({
    required void Function(String words) onWords,
    required void Function(double level) onLevel,
    required void Function(String? error) onEnd,
  }) async {
    if (startError != null) return startError;
    words = onWords;
    end = onEnd;
    onLevel(0.6);
    return null;
  }

  @override
  Future<void> stop() async => end?.call(null);

  @override
  Future<void> cancel() async => cancelled = true;
}

void main() {
  late AppStore store;
  var asked = 0;

  Future<void> open(WidgetTester tester, VoiceInput voice) async {
    await tester.runAsync(() async {
      final root = Directory.systemTemp.createTempSync('chat');
      store = await AppStore.open(root: root, client: fixtureServer());
      await store.setServerUrl('https://example.test');
    });
    final client = MockClient((_) async {
      asked++;
      return http.Response('{}', 500);
    });
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(theme: buildTheme(dark: false), home: ChatScreen(client: client, voice: voice)),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('spoken words go into the field, not sent', (tester) async {
    final voice = FakeVoice();
    await open(tester, voice);
    await tester.tap(find.byTooltip('Bicara'));
    await tester.pump();
    expect(find.text('Mendengarkan'), findsOneWidget);
    expect(find.byTooltip('Tambah foto'), findsNothing);
    voice.words!('D155 brake pressure rendah');
    await tester.pump();
    expect(find.text('D155 brake pressure rendah'), findsOneWidget);
    await tester.tap(find.byTooltip('Selesai'));
    await tester.pump();
    expect(find.text('Mendengarkan'), findsNothing);
    expect(find.widgetWithText(TextField, 'D155 brake pressure rendah'), findsOneWidget);
    expect(find.byTooltip('Kirim'), findsOneWidget);
    expect(asked, 0);
    store.dispose();
  });

  testWidgets('Batal drops what was heard', (tester) async {
    final voice = FakeVoice();
    await open(tester, voice);
    await tester.tap(find.byTooltip('Bicara'));
    await tester.pump();
    voice.words!('salah dengar');
    await tester.pump();
    await tester.tap(find.byTooltip('Batal'));
    await tester.pump();
    expect(voice.cancelled, isTrue);
    expect(find.text('Mendengarkan'), findsNothing);
    expect(find.text('salah dengar'), findsNothing);
    expect(find.byTooltip('Bicara'), findsOneWidget);
    store.dispose();
  });

  testWidgets('nothing heard or no mic shows a short notice', (tester) async {
    final voice = FakeVoice();
    await open(tester, voice);
    await tester.tap(find.byTooltip('Bicara'));
    await tester.pump();
    voice.end!('Suara tidak terdengar');
    await tester.pump();
    expect(find.text('Suara tidak terdengar'), findsOneWidget);
    expect(find.byTooltip('Bicara'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Coba lagi'));
    await tester.pump();
    expect(find.text('Mendengarkan'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 4));
    store.dispose();
  });

  testWidgets('the notice goes by itself or when swiped sideways', (tester) async {
    final voice = FakeVoice();
    await open(tester, voice);
    await tester.tap(find.byTooltip('Bicara'));
    await tester.pump();
    voice.end!('Suara tidak terdengar');
    await tester.pumpAndSettle();
    await tester.drag(find.text('Suara tidak terdengar'), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.text('Suara tidak terdengar'), findsNothing);
    await tester.tap(find.byTooltip('Bicara'));
    await tester.pump();
    voice.end!('Suara tidak terdengar');
    await tester.pumpAndSettle();
    expect(find.text('Suara tidak terdengar'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Suara tidak terdengar'), findsNothing);
    store.dispose();
  });

  testWidgets('a refused mic says so', (tester) async {
    await open(tester, FakeVoice(startError: 'Izin mikrofon belum diberikan'));
    await tester.tap(find.byTooltip('Bicara'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Izin mikrofon belum diberikan'), findsOneWidget);
    expect(find.text('Mendengarkan'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 4));
    store.dispose();
  });
}
