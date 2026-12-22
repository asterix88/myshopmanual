// Locked manuals for previews: flutter test tool/password_shot_test.dart --update-goldens
// ignore_for_file: use_build_context_synchronously
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/admin_api.dart';
import 'package:mymanual/src/manage_api.dart';
import 'package:mymanual/src/platform/picked_file.dart';
import 'package:mymanual/src/screens/manage/folder_files.dart';
import 'package:mymanual/src/screens/manage/manage_controller.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/screens/unit_screen.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';
import 'package:mymanual/src/widgets/pdf_password.dart';

import '../test/manage_test.dart' show FakeManageServer;
import '../test/store_test.dart' show fixtureCatalog, fixtureServer, testSession;
import 'screenshot_test.dart' show loadFonts;

void main() {
  testWidgets('locked manuals', (tester) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    late AppStore store;
    await tester.runAsync(() async {
      await loadFonts();
      final catalog = fixtureCatalog();
      final unit = (catalog['units'] as List).single as Map<String, dynamic>;
      final file = (unit['files'] as List).single as Map<String, dynamic>;
      Map<String, dynamic> f(String id, String title, int mb, int pages, {bool locked = false}) =>
          {...file, 'id': id, 'title': title, 'source_path': '$title.pdf', 'pages': pages, 'locked': locked,
            'pdf': {...file['pdf'] as Map, 'size': mb * 1000000}}..remove('thumb');
      unit['files'] = [
        f('sm', 'SM PC2000-11', 212, 1766),
        f('omm', 'OMM PC2000-11', 18, 412),
        f('th', 'Training Hydraulic PC2000', 48, 96, locked: true),
        f('te', 'Training Engine PC2000', 31, 64, locked: true),
      ];
      store = await AppStore.open(root: Directory.systemTemp.createTempSync('shots'), client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
      await store.signIn(testSession(admin: true), refreshNow: false);
    });
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    // Kelola manual: the locked PDF waits for its password.
    tester.view.physicalSize = const Size(1800, 1000);
    final api = ManageApi(AdminApi(store, FakeManageServer().client, base: Uri.parse('https://ai.test')));
    final c = ManageController(store, api);
    await tester.runAsync(() async {
      await c.start();
      final locked = Uint8List(48000000)..setAll(100, '/Encrypt 9 0 R'.codeUnits);
      await c.addFiles([MemoryFile('Training Hydraulic PC2000.pdf', locked)]);
    });
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        theme: buildTheme(dark: false),
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: AppColors.background,
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: ListenableBuilder(listenable: c, builder: (_, _) => SingleChildScrollView(child: FolderFiles(controller: c))),
          ),
        ),
      ),
    ));
    await settle();
    await tester.enterText(find.byKey(const Key('manage-password')), 'trainer2026');
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/password_kelola.png'));

    // The phone: the unit page, then the password asked on opening.
    tester.view.physicalSize = const Size(780, 1688);
    late BuildContext context;
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        theme: buildTheme(dark: false),
        debugShowCheckedModeBanner: false,
        home: Builder(builder: (c) {
          context = c;
          return const UnitScreen(unitId: 'TEST1');
        }),
      ),
    ));
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/password_unit.png'));
    final file = store.catalog.file('TEST1/th')!;
    store.setPdfPassword(file.key, 'x', remember: false);
    final ask = askPdfPassword(context, store, file)!;
    await ask();
    ask();
    await settle();
    await tester.enterText(find.byKey(const Key('pdf-password')), 'trainer');
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/password_dialog.png'));
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
