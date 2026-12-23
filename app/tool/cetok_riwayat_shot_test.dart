// Cetok Online Riwayat + multi-unit chips, for review:
// flutter test tool/cetok_riwayat_shot_test.dart --update-goldens
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mymanual/src/screens/cetok_screen.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';

import '../test/store_test.dart' show fixtureServer;
import 'screenshot_test.dart' show loadFonts;

final dark = Platform.environment['SHOTS_THEME'] == 'dark';

const _parts = [
  {'id': 1, 'unit': 'PC500LC-10R', 'pn': 'ND499000-6160', 'desc': 'RPS SENSOR PC500/D155', 'loc': 'RAK ABU - ELECTRICAL COMP', 'qty': 3, 'status': 'RFU'},
  {'id': 2, 'unit': 'D155A-6R', 'pn': '707-04-0Z180', 'desc': 'TILT CYLINDER', 'loc': 'LAYDOWN', 'qty': 1, 'status': 'RFU', 'remarks': 'EKS D5152 ROD BROKEN'},
  {'id': 3, 'unit': 'PC210-10MO', 'pn': '208-03-22410', 'desc': 'PLUG DRAIN RADIATOR', 'loc': 'KONTAINER PUTIH', 'qty': 1, 'status': 'RFU'},
  {'id': 4, 'unit': 'PC500LC-10R', 'pn': '600-319-3750', 'desc': 'FUEL FILTER', 'loc': 'KONTAINER PUTIH', 'qty': 12, 'status': 'RFU'},
  {'id': 5, 'unit': 'D155A-6R', 'pn': '17A-30-00670', 'desc': 'IDLER ASSY', 'loc': 'LAYDOWN', 'qty': 0, 'status': 'NOT RFU'},
  {'id': 6, 'unit': 'PC2000-11R', 'pn': '209-60-77530', 'desc': 'ELEMENT', 'loc': 'LOGISTIK', 'qty': 2, 'status': 'RFU'},
];

List<Map<String, Object?>> _history() {
  final now = DateTime.now();
  DateTime at(int daysAgo, int h, int m) => DateTime(now.year, now.month, now.day - daysAgo, h, m);
  Map<String, Object?> row(int id, DateTime t, String type, String unit, String pn, String desc, int qty, String loc,
          String note, String name, String nrp, [String? wo]) =>
      {'id': id, 'ts': t.millisecondsSinceEpoch, 'type': type, 'unit': unit, 'pn': pn, 'desc': desc, 'qty': qty,
        'loc': loc, 'note': note, 'nama': name, 'nrp': nrp, 'status': 'RFU', 'wo': wo};
  return [
    row(1, at(0, 22, 5), 'keluar', 'PC500LC-10R', 'ND499000-6160', 'RPS SENSOR PC500/D155', 1, 'RAK ABU - ELECTRICAL COMP', 'GANTI SENSOR RPM', 'BUDI', '12345', '4410023'),
    row(2, at(0, 20, 41), 'keluar', 'D155A-6R', '707-04-0Z180', 'TILT CYLINDER', 1, 'WORKSHOP', 'TRANSFER KE LAYDOWN (RFU)', 'ANDI', '12388'),
    row(3, at(0, 15, 10), 'masuk', 'PC500LC-10R', '600-319-3750', 'FUEL FILTER', 12, 'KONTAINER PUTIH', '', 'RINA', '12402', '4410019'),
    row(4, at(1, 16, 32), 'keluar', 'D155A-6R', '17A-30-00670', 'IDLER ASSY', 1, 'LAYDOWN', 'SERVIS 500 HM', 'BUDI', '12345'),
  ];
}

Future<void> settle(WidgetTester tester, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    late AppStore store;
    final manuals = fixtureServer();
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/get_riwayat_page')) {
        final args = jsonDecode(request.body) as Map<String, dynamic>;
        final rows = [for (final r in _history()) if (args['p_unit'] == null || r['unit'] == args['p_unit']) r];
        return http.Response(jsonEncode({'rows': rows, 'total': rows.length}), 200);
      }
      if (request.url.path.startsWith('/rest/v1/rpc/')) return http.Response(jsonEncode({'parts': _parts}), 200);
      return manuals.send(request).then(http.Response.fromStream);
    });
    await tester.runAsync(() async {
      await loadFonts();
      final root = Directory.systemTemp.createTempSync('shots');
      store = await AppStore.open(root: root, client: client);
      store.setThemeMode(dark ? 'dark' : 'light');
    });
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(dark: dark), home: const CetokScreen()),
    ));
    await settle(tester);
  }

  Future<void> shot(String name) =>
      expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/${dark ? 'd_' : ''}cetok_$name.png'));

  Future<void> pick(WidgetTester tester, List<String> units, {bool history = false, bool apply = true}) async {
    for (var i = 0; i < 30 && find.text('RPS SENSOR PC500/D155').evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    final button = find.byKey(const Key('cetok-unit'));
    await tester.tap(history ? button.last : button.first);
    await settle(tester);
    for (final u in units) {
      await tester.tap(find.byKey(ValueKey('unit-$u')));
      await settle(tester, 1);
    }
    await settle(tester, 2);
    if (apply) {
      await tester.tap(find.byKey(const Key('cetok-unit-apply')));
      await settle(tester);
    }
  }

  testWidgets('0 stok', (tester) async {
    await open(tester);
    await shot('0_stok');
  });

  testWidgets('1 lembar unit', (tester) async {
    await open(tester);
    await pick(tester, ['PC500LC-10R', 'D155A-6R'], apply: false);
    await shot('1_lembar_unit');
  });

  testWidgets('1b stok beberapa unit', (tester) async {
    await open(tester);
    await pick(tester, ['PC500LC-10R', 'D155A-6R']);
    await shot('1b_stok_unit');
  });

  testWidgets('2 riwayat', (tester) async {
    await open(tester);
    await pick(tester, ['PC500LC-10R']);
    await tester.tap(find.byKey(const Key('cetok-tab-4')));
    await settle(tester);
    await shot('2_riwayat');
  });

  testWidgets('3 jenis', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('cetok-tab-4')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('cetok-kind')));
    await settle(tester);
    await shot('3_jenis');
  });
}
