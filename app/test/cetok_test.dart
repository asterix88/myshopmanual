import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mymanual/main.dart';
import 'package:mymanual/src/cetok.dart';
import 'package:mymanual/src/screens/cetok_screen.dart';
import 'package:mymanual/src/store.dart';

import 'store_test.dart' show fixtureServer;

const _parts = [
  {'id': 1, 'unit': 'PC210-10MO', 'pn': '600-211-1340; 600-211-1341', 'desc': 'CARTRIDGE', 'loc': 'LOGISTIK', 'qty': 4, 'status': 'rfu', 'remarks': ''},
  {'id': 2, 'unit': 'D375A-6R', 'pn': '195-27-33110', 'desc': 'BOLT', 'loc': 'LAYDOWN', 'qty': 0, 'status': null, 'remarks': 'BEKAS'},
];

final _history = [
  for (var i = 0; i < 30; i++)
    {
      'id': i,
      // Every 10 minutes going back; even ids PC210, odd ids D375.
      'ts': DateTime(2026, 12, 15, 12).subtract(Duration(minutes: 10 * i)).millisecondsSinceEpoch,
      'type': i % 3 == 0 ? 'masuk' : 'keluar',
      'unit': i.isEven ? 'PC210-10MO' : 'D375A-6R',
      'pn': 'PN-$i',
      'desc': 'PART $i',
      'qty': 1,
      'note': i % 3 == 2 ? 'TRANSFER KE LAYDOWN (NOT RFU) - RAK PENUH' : 'SERVIS',
      'nama': 'BUDI',
      'status': 'RFU',
      'loc': 'LOGISTIK',
      'wo': i == 0 ? '4410023' : null,
      'nrp': '12345',
    },
];

/// get_riwayat_page over [_history]: one unit (or every unit), newest first.
Map<String, Object?> historyPage(Map<String, dynamic> args) {
  final rows = [
    for (final r in _history)
      if (args['p_unit'] == null || r['unit'] == args['p_unit']) r,
  ];
  final size = args['p_page_size'] as int;
  final from = ((args['p_page'] as int) - 1) * size;
  return {'rows': rows.skip(from).take(size).toList(), 'total': rows.length};
}

/// A stand-in for Cetok Online's database: answers its RPCs and records them.
class FakeCetok {
  final calls = <(String, Map<String, dynamic>)>[];
  String? failWith;
  List<Map<String, Object?>> parts = [..._parts];

  Future<http.Response> handle(http.Request request) async {
    final function = request.url.pathSegments.last;
    final args = jsonDecode(request.body) as Map<String, dynamic>;
    calls.add((function, args));
    expect(request.headers['apikey'], 'test-key');
    expect(request.headers['authorization'], 'Bearer test-key');
    if (failWith != null) return http.Response(jsonEncode({'message': failWith}), 400);
    if (function == 'get_all_data') {
      return http.Response(jsonEncode({'parts': parts, 'transactions': []}), 200);
    }
    if (function == 'get_riwayat_page') return http.Response(jsonEncode(historyPage(args)), 200);
    return http.Response('null', 200);
  }
}

void main() {
  late Directory root;
  late FakeCetok server;
  Cetok cetok({http.Client? client}) => Cetok(
        cachePath: '${root.path}/cetok.json',
        client: client ?? MockClient(server.handle),
        baseUrl: Uri.parse('https://cetok.test'),
        key: 'test-key',
      );

  setUp(() {
    root = Directory.systemTemp.createTempSync('cetok');
    server = FakeCetok();
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('unit names match the manuals by model code', () {
    expect(unitModelCode('PC210-10MO'), 'PC210');
    expect(unitModelCode('D375A-6R'), 'D375');
    expect(unitModelCode('D85ESS-2'), 'D85');
    expect(unitModelCode('PC500LC-10R'), 'PC500');
    expect(unitModelCode('CAT395'), 'CAT395');
  });

  test('reads the stock like the website and keeps a copy for offline', () async {
    final c = cetok();
    await c.open();
    expect(server.calls.single.$1, 'get_all_data');
    expect(server.calls.single.$2, {'p_riwayat_limit': 1, 'p_show_hidden': false});
    expect(c.parts, hasLength(2));
    final first = c.parts.first;
    expect(first.numbers, ['600-211-1340', '600-211-1341']);
    expect(first.status, 'RFU');
    expect(first.remarks, isNull);
    expect(c.parts.last.status, isNull);
    expect(first.matches('1341'), isTrue);
    expect(first.matches('cartr'), isTrue);
    expect(first.matches('bolt'), isFalse);
    expect(c.units, ['PC210-10MO', 'D375A-6R']);
    expect(c.locations, ['LAYDOWN', 'LOGISTIK']);

    // Offline next time: the saved list shows, with the database's message.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final offline = cetok(client: MockClient((_) async => throw const SocketException('offline')));
    await offline.open();
    expect(offline.parts.map((p) => p.pn), c.parts.map((p) => p.pn));
    expect(offline.error, contains('Gagal terhubung'));
  });

  test('changes go through the existing database functions', () async {
    final c = cetok();
    await c.open();
    final part = c.parts.first;
    await c.take(part, qty: 2, note: ' servis ', name: ' budi ');
    expect(server.calls[1].$1, 'ambil_barang');
    expect(server.calls[1].$2, {'p_id': '1', 'p_qty': 2, 'p_note': 'servis', 'p_nama': 'budi'});
    expect(server.calls[2].$1, 'get_all_data');
    expect(c.name, 'budi');

    await c.move(part, qty: 1, location: 'LAYDOWN', status: 'NOT RFU', note: 'x', name: 'budi');
    expect(server.calls[3].$1, 'transfer_stok');
    expect(server.calls[3].$2,
        {'p_source_id': '1', 'p_qty': 1, 'p_dest_loc': 'LAYDOWN', 'p_dest_status': 'NOT RFU', 'p_note': 'x', 'p_nama': 'budi'});

    await c.add(
      unit: 'CAT395',
      pn: '123',
      desc: 'SEAL',
      location: 'FABRIKASI',
      qty: 3,
      status: 'RFU',
      remarks: '',
      name: 'budi',
    );
    expect(server.calls[5].$1, 'input_barang');
    // The purpose used for Ambil is offered next time.
    expect(c.recentNotes, ['SERVIS']);
    expect(server.calls[5].$2['p_unit'], 'CAT395');
    expect(server.calls[5].$2['p_qty'], 3);
  });

  test("the database's own message is shown when a change is refused", () async {
    final c = cetok();
    await c.open();
    server.failWith = 'Stok tidak cukup';
    await expectLater(
      c.take(c.parts.first, qty: 9, note: 'x', name: 'y'),
      throwsA(isA<CetokException>().having((e) => e.message, 'message', 'Stok tidak cukup')),
    );
  });

  test('history lines read like the website: input, take, transfer', () {
    final rows = [for (final r in _history.take(3)) CetokEntry.fromJson(r)];
    expect(rows.map((e) => e.kind), [CetokKind.input, CetokKind.take, CetokKind.move]);
    expect(rows[0].wo, '4410023');
    expect(rows[1].note, 'SERVIS');
    expect(rows[2].dest, 'LAYDOWN');
    expect(rows[2].note, 'RAK PENUH');
    expect(rows[2].time, DateTime(2026, 12, 15, 11, 40));
  });

  test('history of several units is read one unit each and merged newest first', () async {
    final history = CetokHistory(cetok(), units: ['D375A-6R', 'PC210-10MO']);
    await history.more();
    expect(history.total, 30);
    expect([for (final e in history.entries) e.id], [for (var i = 0; i < 20; i++) '$i']);
    await history.more();
    expect(history.entries.length, 30);
    expect(history.done, isTrue);
    final units = {for (final c in server.calls) c.$2['p_unit']};
    expect(units, {'D375A-6R', 'PC210-10MO'});

    final one = CetokHistory(cetok(), units: ['D375A-6R'], kind: CetokKind.move, search: ' pn ');
    await one.more();
    expect(one.entries.every((e) => e.unit == 'D375A-6R'), isTrue);
    expect(server.calls.last.$2, containsPair('p_jenis', 'transfer'));
    expect(server.calls.last.$2, containsPair('p_search', 'pn'));
  });

  testWidgets('the Cetok Online tile on Home opens Cetok Online; a part opens its details', (tester) async {
    late AppStore store;
    final manuals = fixtureServer();
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/get_riwayat_page')) {
        return http.Response(jsonEncode(historyPage(jsonDecode(request.body) as Map<String, dynamic>)), 200);
      }
      if (request.url.path.startsWith('/rest/v1/rpc/')) {
        return http.Response(jsonEncode({'parts': _parts}), 200);
      }
      return manuals.send(request).then(http.Response.fromStream);
    });
    await tester.runAsync(() async {
      store = await AppStore.open(root: root, client: client);
    });
    await tester.pumpWidget(MyManualApp(store: store));
    await tester.pumpAndSettle();

    expect(find.text('Manual'), findsOneWidget);
    expect(find.text('Operasional'), findsOneWidget);
    // The small test screen has to scroll down to it.
    await tester.ensureVisible(find.text('Cetok Online'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cetok Online'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 20 && find.text('CARTRIDGE').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(find.byType(CetokScreen), findsOneWidget);
    for (final tab in ['Stok', 'Ambil', 'Transfer', 'Input', 'Riwayat']) {
      expect(find.text(tab), findsOneWidget);
    }
    expect(find.text('CARTRIDGE'), findsOneWidget);
    expect(find.text('2 part'), findsOneWidget);
    // An empty row shows 0, not "Habis".
    expect(find.text('0'), findsOneWidget);
    expect(find.text('Habis'), findsNothing);

    // Unit filter: a sheet where several units can be ticked.
    Future<void> pickUnits(List<String> units, {bool history = false}) async {
      final button = find.byKey(const Key('cetok-unit'));
      await tester.tap(history ? button.last : button.first);
      await tester.pumpAndSettle();
      expect(find.text('Model unit'), findsOneWidget);
      for (final u in units) {
        await tester.tap(find.byKey(ValueKey('unit-$u')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('cetok-unit-apply')));
      await tester.pumpAndSettle();
    }

    await pickUnits(['PC210-10MO']);
    expect(find.text('1 part · 1 unit'), findsOneWidget);
    expect(find.text('BOLT'), findsNothing);
    await pickUnits(['D375A-6R']);
    expect(find.text('2 part · 2 unit'), findsOneWidget);
    expect(find.text('2 unit'), findsWidgets);
    await tester.tap(find.byTooltip('Hapus filter unit').first);
    await tester.pumpAndSettle();
    expect(find.text('2 part'), findsOneWidget);

    // Closing a part's details doesn't bring the keyboard back.
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    bool searchFocused() => tester.widget<EditableText>(find.byType(EditableText).first).focusNode.hasFocus;
    expect(searchFocused(), isTrue);
    await tester.tap(find.text('CARTRIDGE'));
    await tester.pumpAndSettle();
    expect(find.text('Buka di Partsbook'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('Buka di Partsbook'), findsNothing);
    expect(searchFocused(), isFalse);

    // Riwayat: newest first, grouped by day; the unit choice carries over.
    await pickUnits(['D375A-6R']);
    await tester.tap(find.byKey(const Key('cetok-tab-4')));
    for (var i = 0; i < 20 && find.text('PART 1').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('15 riwayat · 1 unit'), findsOneWidget);
    expect(find.text('PART 1'), findsOneWidget);
    expect(find.text('PART 0'), findsNothing);
    await tester.scrollUntilVisible(find.text('PART 5'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.textContaining('LOGISTIK', findRichText: true), findsWidgets);
    expect(find.byIcon(Icons.arrow_forward), findsWidgets);
    expect(find.text('RAK PENUH'), findsWidgets);
    expect(find.text('D375A-6R'), findsWidgets);
    await tester.tap(find.byTooltip('Hapus filter unit').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cetok-tab-0')));
    await tester.pumpAndSettle();

    // Location filter: a sheet with each location and its count.
    await tester.tap(find.byKey(const Key('cetok-location')));
    await tester.pumpAndSettle();
    expect(find.text('Semua lokasi'), findsWidgets);
    await tester.tap(find.text('LAYDOWN').last);
    await tester.pumpAndSettle();
    expect(find.text('1 part'), findsOneWidget);
    expect(find.text('CARTRIDGE'), findsNothing);
    await tester.tap(find.byTooltip('Hapus filter lokasi'));
    await tester.pumpAndSettle();
    expect(find.text('CARTRIDGE'), findsOneWidget);

    // A part's details; Transfer opens the Transfer tab with it picked.
    await tester.tap(find.text('CARTRIDGE'));
    await tester.pumpAndSettle();
    expect(find.text('Buka di Partsbook'), findsOneWidget);
    expect(find.text('PART NUMBER'), findsOneWidget);
    expect(find.textContaining('Tanya'), findsNothing);
    await tester.tap(find.text('Transfer').last);
    await tester.pumpAndSettle();
    expect(find.text('Ganti'), findsOneWidget);
    expect(find.text('Isi lokasi tujuan'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('cetok-move-location')));
    await tester.enterText(find.byKey(const Key('cetok-move-location')), 'LOGISTIK');
    await tester.pumpAndSettle();
    expect(find.text('Tujuan sama dengan asal'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('status-NOT RFU')));
    await tester.tap(find.byKey(const Key('status-NOT RFU')));
    await tester.pumpAndSettle();
    expect(find.text('Isi nama'), findsOneWidget);
    final name = find.widgetWithText(TextField, 'Nama kamu');
    await tester.ensureVisible(name);
    await tester.enterText(name, 'BUDI');
    await tester.pumpAndSettle();
    expect(find.text('Transfer 1 pcs'), findsOneWidget);

    // Ambil starts with nothing picked.
    await tester.tap(find.byKey(const Key('cetok-tab-1')));
    await tester.pumpAndSettle();
    expect(find.text('Pilih part'), findsOneWidget);

    // No Partsbook on this server: the search says so.
    await tester.tap(find.byKey(const Key('cetok-tab-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CARTRIDGE'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buka di Partsbook'));
    await tester.pumpAndSettle();
    expect(find.text('Cari di Partsbook'), findsOneWidget);
    expect(find.text('Belum ada Partsbook di MyManual.'), findsOneWidget);
  });
}
