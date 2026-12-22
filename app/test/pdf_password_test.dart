import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/models.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/widgets/pdf_password.dart';

import 'store_test.dart' show fixtureServer, testSession;

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('pdfpw'));
  tearDown(() => root.deleteSync(recursive: true));

  ManualFile manual({bool locked = true}) => ManualFile.fromJson('PC2000', {
    'id': 'training',
    'title': 'Training Hydraulic PC2000',
    'pages': 96,
    'locked': locked,
    'pdf': {'path': 'a', 'size': 1, 'sha256': 's'},
    'index': {'path': 'b', 'size': 1, 'sha256': 'i'},
  });

  testWidgets('a locked manual: the known password first, then the reader is asked', (tester) async {
    late AppStore store;
    await tester.runAsync(() async {
      store = await AppStore.open(root: root, client: fixtureServer());
      await store.signIn(testSession(), refreshNow: false);
    });
    final file = manual();
    expect(file.toJson()['locked'], isTrue);
    expect(askPdfPassword(tester.element(find.byType(Container).first), store, manual(locked: false)), isNull);

    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: Builder(builder: (c2) {
      context = c2;
      return const SizedBox();
    })))));
    store.setPdfPassword(file.key, 'old', remember: true);
    final ask = askPdfPassword(context, store, file)!;
    expect(await ask(), 'old');

    // PDFium asks again: 'old' was wrong.
    final next = ask();
    await tester.pumpAndSettle();
    expect(find.text('Password salah'), findsOneWidget);
    expect(store.pdfPassword(file.key), isNull);
    await tester.enterText(find.byKey(const Key('pdf-password')), 'trainer');
    await tester.pump();
    await tester.tap(find.byKey(const Key('pdf-password-open')));
    await tester.pumpAndSettle();
    expect(await next, 'trainer');
    expect(store.pdfPassword(file.key), 'trainer');
    expect(store.knownPdfPassword(file)!(), 'trainer');
    store.dispose();
  });
}
