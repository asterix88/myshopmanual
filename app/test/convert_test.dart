import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/main.dart';
import 'package:mymanual/src/screens/convert_screen.dart';
import 'package:mymanual/src/screens/home_screen.dart';
import 'package:mymanual/src/screens/search_screen.dart';
import 'package:mymanual/src/screens/unit_tabs.dart';
import 'package:mymanual/src/simplex.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/units.dart';

import 'shell_test.dart' show shown;
import 'store_test.dart' show fixtureServer;

String convert(UnitKind kind, double value, String from, String to) =>
    formatValue(convertUnit(value, kind.unit(from), kind.unit(to)));

void main() {
  test('pressure and torque match the manuals', () {
    expect(convert(pressure, 4980, 'psi', 'kg/cm²'), '350.1');
    expect(convert(pressure, 4980, 'psi', 'MPa'), '34.34');
    expect(convert(pressure, 1, 'psi', 'kg/cm²'), '0.07031');
    expect(convert(pressure, 1, 'bar', 'kg/cm²'), '1.02');
    expect(convert(pressure, 34.3, 'MPa', 'kg/cm²'), '349.8');
    expect(convert(pressure, 1, 'kg/cm²', 'psi'), '14.22');
    expect(convert(pressure, 1, 'atm', 'kPa'), '101.3');
    expect(convert(torque, 98, 'N·m', 'kgf·m'), '9.993');
    expect(convert(torque, 98, 'N·m', 'lb·ft'), '72.28');
    expect(convert(torque, 10, 'N·m', 'lb·in'), '88.51');
    expect(convert(torque, 10, 'kgf·m', 'kgf·cm'), '1000');
  });

  test('SimpleX charts: Enerpac from its factors, Hytorc as printed', () {
    final s3000 = enerpac.named('S3000X');
    expect(s3000.rows(TorqueSystem.metric).first, (70, 444));
    expect(s3000.rows(TorqueSystem.metric), contains((240, 1521)));
    expect(s3000.rows(TorqueSystem.metric).last, (690, 4373));
    expect(s3000.rows(TorqueSystem.metric), hasLength(63));
    expect(s3000.rows(TorqueSystem.imperial).first, (1000, 323));
    expect(s3000.rows(TorqueSystem.imperial).last, (10000, 3225));
    expect(enerpac.named('S1500X').rows(TorqueSystem.metric), contains((90, 255)));
    expect(enerpac.named('S6000X').rows(TorqueSystem.metric).last, (690, 8338));
    expect(hytorc.named('3MXT').rows(TorqueSystem.metric).last, (690, 4379));
    expect(hytorc.named('5MXT').rows(TorqueSystem.imperial).first, (1500, 835));
    expect(hytorc.named('5MXT').maxPressure(TorqueSystem.imperial), 10000);
    // The fitted factor stays close to every printed row.
    for (final series in hytorc.series) {
      for (final system in TorqueSystem.values) {
        for (final (p, t) in series.rows(system)) {
          expect((p * series.factor(system) - t).abs() / t, lessThan(0.014), reason: '${series.name} $p');
        }
      }
    }
    expect(groupDigits(1331), '1 331');
    expect(groupDigits(444), '444');
  });

  test('numbers are read with a dot or a comma and shown like the manuals', () {
    expect(parseNumber('34,3'), 34.3);
    expect(parseNumber(' 4 980 '), 4980);
    expect(parseNumber(''), isNull);
    expect(parseNumber('abc'), isNull);
    expect(formatValue(null), '–');
    expect(formatValue(1), '1');
    expect(formatValue(34336), '34 336');
    expect(formatValue(257540.4), '257 540');
  });

  test('a row title loses the unit after its colon', () {
    expect(rowTitle('STANDARD VALUE TABLE FOR ENGINE: PC210-10M0'), 'Standard Value Table for Engine');
    expect(rowTitle('Standard value table: PC210-10M0, PC210LC-10M0'), 'Standard value table');
    expect(rowTitle('Table of fuel, coolant and lubricants'), 'Table of fuel, coolant and lubricants');
    expect(rowTitle('Engine: oil pressure'), 'Engine: oil pressure');
  });

  test('Home greets by the time of day and the first name', () {
    expect(greeting('AHMAD ANAS SUKUMA', DateTime(2026, 10, 27, 12)), 'Selamat siang, Ahmad');
    expect(greeting('budi', DateTime(2026, 10, 27, 7)), 'Selamat pagi, Budi');
    expect(greeting(null, DateTime(2026, 10, 27, 16)), 'Selamat sore');
    expect(greeting('Anas', DateTime(2026, 10, 27, 21)), 'Selamat malam, Anas');
  });

  testWidgets('Konversi opens from Home, converts as the number is typed and remembers the units', (tester) async {
    late AppStore store;
    final root = Directory.systemTemp.createTempSync('convert');
    await tester.runAsync(() async {
      store = await AppStore.open(root: root, client: fixtureServer());
    });
    await tester.pumpWidget(MyManualApp(store: store));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('tool-convert')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tool-convert')));
    await tester.pumpAndSettle();
    expect(find.byType(ConvertScreen), findsOneWidget);

    await tester.enterText(find.byKey(const Key('convert-input')), '4980');
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('convert-result'))).data, '350.1');
    expect(find.text('34.34'), findsOneWidget);

    // The unit on the right of the Ke card picks another unit.
    await tester.tap(find.byKey(const Key('convert-to')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('bar').last);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('convert-result'))).data, '343.4');

    await tester.tap(find.text('Torsi'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('convert-input')), '98');
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('convert-result'))).data, '9.993');
    expect(find.text('lb·ft'), findsOneWidget);
    expect(store.lastConvert, (kind: 'torsi', from: 'N·m', to: 'kgf·m'));

    await tester.pageBack();
    await tester.pumpAndSettle();
    root.deleteSync(recursive: true);
  });

  testWidgets('SimpleX works out the pump pressure; the keyboard opens only from the number box', (tester) async {
    late AppStore store;
    final root = Directory.systemTemp.createTempSync('convert');
    await tester.runAsync(() async {
      store = await AppStore.open(root: root, client: fixtureServer());
    });
    await tester.pumpWidget(MyManualApp(store: store));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('tool-convert')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tool-convert')));
    await tester.pumpAndSettle();

    bool typing() => tester
        .state<EditableTextState>(find.descendant(of: find.byKey(const Key('convert-input')), matching: find.byType(EditableText)))
        .widget
        .focusNode
        .hasFocus;
    String result() => tester.widget<Text>(find.byKey(const Key('convert-result'))).data!;

    // Opening Konversi and changing tabs leaves the keyboard closed.
    expect(typing(), isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byKey(const Key('convert-tab-2')));
    await tester.pumpAndSettle();
    expect(typing(), isFalse);
    expect(find.text('Torque Conversion Table'), findsOneWidget);
    expect(find.byKey(const Key('simplex-series-S3000X')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('convert-input')), '1500');
    await tester.pump();
    expect(result(), '236.7');
    expect(find.text('Pressure · Torque factor 6.3370'), findsOneWidget);
    expect(typing(), isTrue);

    // Picking ft.lb from the menu drops the focus; it does not come back
    // when the menu closes.
    await tester.tap(find.byKey(const Key('convert-from')));
    await tester.pumpAndSettle();
    expect(typing(), isFalse);
    await tester.tap(find.text('ft.lb').last);
    await tester.pumpAndSettle();
    expect(typing(), isFalse);
    expect(result(), '4 651');
    expect(store.lastConvert, (kind: 'simplex', from: 'Enerpac/S3000X', to: 'imperial'));

    // The chart is folded until tapped.
    expect(find.text('3 225'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('simplex-table')));
    await tester.tap(find.byKey(const Key('simplex-table')));
    await tester.pumpAndSettle();
    expect(find.text('3 225'), findsOneWidget);
    expect(find.text('Psi = Torque / 0.3225'), findsOneWidget);
    expect(typing(), isFalse);
    // Fold it again; the list is lazy, so the brand row at the top comes back.
    await tester.tap(find.byKey(const Key('simplex-table')));
    await tester.pumpAndSettle();
    expect(find.text('3 225'), findsNothing);
    await tester.dragUntilVisible(find.byKey(const Key('simplex-brand')), find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();

    // Hytorc, 3MXT: past 10 000 psi is past the tool.
    await tester.tap(find.byKey(const Key('simplex-brand')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hytorc').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('simplex-series-3MXT')), findsOneWidget);
    expect(find.text('Pressure · Torque factor 0.3223'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('convert-input')), '5000');
    await tester.pump();
    expect(result(), '–');
    expect(find.text('Melebihi kapasitas (maks 10 000 psi)'), findsOneWidget);

    // Swap: the pressure is typed and the torque worked out.
    await tester.enterText(find.byKey(const Key('convert-input')), '1000');
    await tester.pump();
    expect(result(), '3 103');
    await tester.tap(find.byKey(const Key('convert-swap')));
    await tester.pumpAndSettle();
    expect(typing(), isFalse);
    expect(result(), '1 000');

    // The clear button empties the box and closes the keyboard.
    await tester.tap(find.byKey(const Key('convert-input')));
    await tester.pump();
    expect(typing(), isTrue);
    await tester.tap(find.byKey(const Key('convert-clear')));
    await tester.pumpAndSettle();
    expect(typing(), isFalse);
    expect(result(), '–');

    await tester.pageBack();
    await tester.pumpAndSettle();
    root.deleteSync(recursive: true);
  });

  testWidgets('the search box on Home opens Cari', (tester) async {
    late AppStore store;
    final root = Directory.systemTemp.createTempSync('convert');
    await tester.runAsync(() async {
      store = await AppStore.open(root: root, client: fixtureServer());
    });
    await tester.pumpWidget(MyManualApp(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('home-search')));
    await tester.pumpAndSettle();
    expect(shown(SearchScreen), isTrue);
    expect(shown(HomeScreen), isFalse);
    root.deleteSync(recursive: true);
  });

  testWidgets('one section keeps the greeting; tapping the name does nothing', (tester) async {
    late AppStore store;
    final root = Directory.systemTemp.createTempSync('convert');
    await tester.runAsync(() async {
      store = await AppStore.open(root: root, client: fixtureServer());
    });
    await tester.pumpWidget(MyManualApp(store: store));
    await tester.pumpAndSettle();
    expect(find.textContaining('Selamat '), findsOneWidget);
    expect(find.byKey(const Key('home-section')), findsNothing);
    await tester.tap(find.byKey(const Key('home-brand')));
    await tester.pumpAndSettle();
    expect(find.text('Pilih section'), findsNothing);
    root.deleteSync(recursive: true);
  });

  testWidgets('several sections: tap MyManual, pick a section', (tester) async {
    Map<String, dynamic> unit(String id, String section, String kelompok) =>
        {'id': id, 'section': section, 'kelompok': kelompok, 'files': const []};
    final catalog = {
      'generated_at': '2026-10-29T00:00:00Z',
      'units': [unit('PC210', 'TRACK', 'EXCAVATOR'), unit('HD785', 'WHEEL', 'HD'), unit('GD825', 'WHEEL', 'GRADER')],
    };
    late AppStore store;
    final root = Directory.systemTemp.createTempSync('convert');
    await tester.runAsync(() async {
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
    });
    await tester.pumpWidget(MyManualApp(store: store));
    await tester.pumpAndSettle();
    expect(find.textContaining('Selamat '), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('home-section')), matching: find.text('Track')), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-brand')));
    await tester.pumpAndSettle();
    expect(find.text('Pilih section'), findsOneWidget);
    expect(find.text('Grader, HD'), findsOneWidget);
    await tester.tap(find.byKey(const Key('section-WHEEL')));
    await tester.pumpAndSettle();
    expect(store.homeSection, 'WHEEL');
    expect(find.text('Pilih section'), findsNothing);
    expect(find.text('Section Wheel'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('home-section')), matching: find.text('Wheel')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    root.deleteSync(recursive: true);
  });
}
