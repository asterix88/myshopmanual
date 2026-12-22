// Kelola manual at 1440x900 for previews:
//   flutter test tool/kelola_shot_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/admin_api.dart';
import 'package:mymanual/src/manage_api.dart';
import 'package:mymanual/src/screens/manage/manage_screen.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';

import '../test/manage_test.dart' show FakeManageServer;
import '../test/store_test.dart' show fixtureCatalog, fixtureServer, testSession;
import 'screenshot_test.dart' show loadFonts;

void main() {
  testWidgets('kelola manual', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(2880, 1800);
    addTearDown(tester.view.reset);
    final server = FakeManageServer()
      ..spekHapus = 'Removal of cab*\nAir conditioner'
      ..builds = [
        {'job': '20261221030000-aaaaaa', 'unit': 'CAT395', 'by': 'Anas', 'summary': 'Upload Service Manual 395.pdf', 'state': 'failed', 'step': 'verifying', 'message': 'Service Manual 395.pdf: terbaca 0 dari 1766 halaman', 'updated_at': '2026-12-21T03:00:00Z'},
        {'job': '20261221020000-bbbbbb', 'unit': 'PC1250-11', 'by': 'Anas', 'summary': 'Upload SM PC1250.pdf', 'state': 'building', 'updated_at': '2026-12-21T02:10:00Z'},
        {'job': '20261220020000-cccccc', 'unit': 'PC1250-11', 'by': 'Anas', 'summary': 'Ubah pengaturan', 'state': 'done', 'updated_at': '2026-12-20T07:40:00Z'},
        {'job': '20261221040000-eeeeee', 'unit': 'PC210', 'apl': true, 'by': 'Anas', 'summary': 'Upload E5138 APL PC210-10M0 - OVH UC.xlsx', 'state': 'done', 'updated_at': '2026-12-21T04:00:00Z'},
        {'job': '20261219020000-dddddd', 'unit': 'PC1250-11', 'by': 'Rudi Hartono', 'summary': 'Hapus OMM lama.pdf', 'state': 'done', 'updated_at': '2026-12-19T01:15:00Z'},
      ]
      ..trash.add({'key': 'trash/2026-12-19/units/PC1250-11/omm.pdf', 'size': 48200000, 'date': '2026-12-19', 'unit': 'PC1250-11', 'path': 'OMM lama.pdf'});
    late AppStore store;
    await tester.runAsync(() async {
      await loadFonts();
      final catalog = fixtureCatalog();
      final unit = (catalog['units'] as List).single as Map<String, dynamic>;
      final file = (unit['files'] as List).single as Map<String, dynamic>;
      Map<String, dynamic> f(String id, String path, int mb, int pages) =>
          {...file, 'id': id, 'title': path.split('/').last.replaceAll('.pdf', ''), 'source_path': path, 'pages': pages,
            'pdf': {...file['pdf'] as Map, 'size': mb * 1000000}, 'updated_at': '2026-12-18T04:00:00Z'};
      Map<String, dynamic> u(String id, String kelompok, [List<Map<String, dynamic>> files = const []]) =>
          {...unit, 'id': id, 'name': id, 'section': 'TRACK', 'kelompok': kelompok, 'files': files};
      catalog['units'] = [
        u('PC1250-11', 'EXCAVATOR', [
          f('sm', 'SM PC1250.pdf', 212, 1766),
          f('omm', 'OMM PC1250.pdf', 31, 402),
          f('pb', 'Partsbook PC1250.pdf', 96, 1180),
          f('wiring', 'Diagram/Electrical Circuit Diagram.pdf', 8, 12),
        ]),
        for (final id in ['PC2000-11R', 'CAT395', 'PC500LC-10', 'PC210-10MO']) u(id, 'EXCAVATOR', [f('sm', 'SM.pdf', 100, 900)]),
        for (final id in ['D375A-8', 'D155A-6R', 'D85ESS-2']) u(id, 'BULLDOZER', [f('sm', 'SM.pdf', 100, 900)]),
      ];
      Map<String, dynamic> sheet(String model, String file, int parts, int kb) => {
            'id': file.toLowerCase().replaceAll(' ', '-'), 'code': file.split(' ').first, 'unit': model, 'title': file,
            'parts': parts, 'model': model, 'section': 'TRACK', 'file': file, 'size': kb * 1000,
            'updated_at': '2026-12-21T04:00:00Z', 'json': {'path': 'apl/x.json', 'size': 1, 'sha256': ''},
          };
      catalog['apl'] = [
        sheet('PC210', 'E5138 APL PC210-10M0 - OVH UC PART II.xlsx', 149, 86),
        sheet('PC210', 'E5140 APL PC210-10M0 - OVH ENGINE.xlsx', 212, 104),
        sheet('D85', 'D5842 APL D85ESS-2 - OVH UC.xlsx', 131, 77),
      ];
      final root = Directory.systemTemp.createTempSync('shots');
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
      await store.signIn(testSession(admin: true), refreshNow: false);
    });
    final api = ManageApi(AdminApi(store, server.client, base: Uri.parse('https://ai.test')));
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(theme: buildTheme(dark: false), debugShowCheckedModeBanner: false, home: ManageScreen(api: api)),
    ));
    await settle();
    await tester.tap(find.byKey(const Key('manage-unit-PC1250-11')));
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/kelola_unit.png'));
    await tester.tap(find.byKey(const Key('manage-unit-CAT395')));
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/kelola_gagal.png'));
    await tester.tap(find.byKey(const Key('manage-apl-PC210')));
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/kelola_apl.png'));
    await tester.tap(find.byKey(const Key('manage-new-unit')));
    await settle();
    await tester.tap(find.byKey(const Key('manage-new-folder')));
    await settle();
    await tester.tap(find.text('Folder baru…').last);
    await settle();
    await tester.enterText(find.byKey(const Key('manage-new-name')), 'GS-500');
    await tester.enterText(find.byKey(const Key('manage-new-section')), 'SUPPORT');
    await tester.enterText(find.byKey(const Key('manage-new-kelompok')), 'GENSET');
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/kelola_unit_baru.png'));
    await tester.tap(find.byKey(const Key('manage-new-create')));
    await settle();
    await tester.tap(find.byKey(const Key('manage-unit-PC1250-11')));
    await settle();
    await tester.tap(find.byKey(const Key('manage-subfolder')));
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/kelola_subfolder.png'));
    await tester.tap(find.text('Sub folder baru…').last);
    await settle();
    await tester.enterText(find.byKey(const Key('manage-new-subfolder')), 'Wiring Diagram');
    await tester.tap(find.text('Buat').last);
    await settle();
    await tester.tap(find.byKey(const Key('manage-trash')));
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/kelola_sampah.png'));
    await tester.pumpWidget(const SizedBox());
  });
}
