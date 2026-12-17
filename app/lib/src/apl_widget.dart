import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import 'apl.dart';
import 'diagnostics.dart';
import 'screens/apl_screen.dart' show aplThumbPng, tidyAplTitle;
import 'store.dart';

/// A tap on an APL widget: open [apl] (null: let the user pick one for
/// [widget]), with Cari di sheet open or at [cell].
class AplWidgetTap {
  const AplWidgetTap({required this.widget, this.apl, this.find = false, this.cell});

  factory AplWidgetTap.fromMap(Map<Object?, Object?> m) => AplWidgetTap(
        widget: (m['widget'] as int?) ?? 0,
        apl: m['apl'] as String?,
        find: m['find'] == true,
        cell: m['cell'] as String?,
      );

  final int widget;
  final String? apl;
  final bool find;
  final String? cell;
}

/// The APL home-screen widget (AplWidget.kt). The app writes what each
/// widget shows (title, first three part numbers, preview); the widget only
/// reads it, so it works offline. APL are replaced on the server from time
/// to time: a widget whose APL is gone asks to pick another one.
class AplWidgets {
  static const _channel = MethodChannel('mymanual/aplwidget');

  /// How a widget names its APL: stable while the file name stays the same.
  static String keyOf(AplEntry e) => '${e.section}/${e.model}/${e.id}';

  static AplEntry? entryFor(AppStore store, String? key) {
    if (key == null) return null;
    for (final e in store.catalog.apl) {
      if (keyOf(e) == key) return e;
    }
    return null;
  }

  static Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null; // Tests.
    } catch (e) {
      Diagnostics.log('aplwidget $method: $e');
      return null;
    }
  }

  /// Whether the launcher can place a widget from inside the app.
  static Future<bool> supported() async => await _call<bool>('supported') ?? false;

  /// Writes [entry]'s widget data, then asks the launcher to place one.
  static Future<bool> pin(AppStore store, AplEntry entry) async {
    await publish(store, entry);
    return await _call<bool>('pin', {'apl': keyOf(entry)}) ?? false;
  }

  /// [entry] chosen for [widget] (from the launcher's widget list, or after
  /// its APL was replaced).
  static Future<void> bind(AppStore store, int widget, AplEntry entry) async {
    await publish(store, entry);
    await _call<void>('bind', {'widget': widget, 'apl': keyOf(entry)});
  }

  /// Back from a sheet opened by the widget: to the home screen.
  static Future<void> toBack() => _call<bool>('toBack');

  /// Writes what the widgets of [entry] show.
  static Future<void> publish(AppStore store, AplEntry entry) async {
    final doc = await loadAplCached(entry, store.readApl);
    final thumb = await aplThumbPng(doc);
    await _call<void>('publish', {'apl': keyOf(entry), 'data': jsonEncode(widgetData(doc)), 'thumb': thumb});
  }

  /// After the catalog changes: widgets of a newer APL version get its data;
  /// widgets of an APL taken off the server ask for another one.
  static Future<void> sync(AppStore store) async {
    final bound = await _call<Map<Object?, Object?>>('bound');
    if (bound == null || bound.isEmpty) return;
    final gone = <String>[];
    for (final MapEntry(key: key, value: sha) in bound.entries) {
      final entry = entryFor(store, key as String?);
      if (entry == null) {
        if (store.catalog.generatedAt != null) gone.add(key as String);
        continue;
      }
      if (entry.json?.sha256 == sha || !store.aplReady(entry)) continue;
      try {
        await publish(store, entry);
      } catch (e) {
        Diagnostics.log('aplwidget publish ${entry.id}: $e');
      }
    }
    if (gone.isNotEmpty) await _call<void>('retire', {'apl': gone});
  }

  /// Calls [onTap] when a widget is tapped, also when that tap started the
  /// app.
  static Future<void> listen(void Function(AplWidgetTap tap) onTap) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open' && call.arguments is Map) onTap(AplWidgetTap.fromMap(call.arguments as Map));
    });
    final first = await _call<Map<Object?, Object?>>('takeOpen');
    if (first != null) onTap(AplWidgetTap.fromMap(first));
  }
}

/// What a widget shows of [doc]: title, "PC210 · E5138 · 149 PN", and the
/// first three part numbers of the start sheet with description and qty.
Map<String, Object?> widgetData(AplDoc doc) {
  final e = doc.entry;
  return {
    'title': tidyAplTitle(e.title),
    'meta': [if (e.group.isNotEmpty) e.group, if (e.code.isNotEmpty) e.code, '${e.parts} PN'].join(' · '),
    'sha': e.json?.sha256 ?? '',
    'rows': doc.sheets.isEmpty ? const [] : firstParts(doc.sheets[doc.start]),
  };
}

final _descHeader = RegExp(r'^\s*DESC', caseSensitive: false);
final _qtyHeader = RegExp(r'^\s*(QTY|QUANTITY|JUMLAH)\b', caseSensitive: false);

List<Map<String, String>> firstParts(AplSheet sheet, {int count = 3}) {
  final col = sheet.pnCol;
  if (col == null) return const [];
  final header = sheet.headerRow ?? 0;
  final byPlace = {for (final c in sheet.cells) (c.row, c.col): c};
  int? colOf(RegExp r) {
    for (final c in sheet.cells) {
      if (c.row == header && r.hasMatch(c.text)) return c.col;
    }
    return null;
  }

  final desc = colOf(_descHeader) ?? col + 1;
  final qty = colOf(_qtyHeader);
  final out = <Map<String, String>>[];
  final pns = [for (final c in sheet.cells) if (c.col == col && c.row > header && c.partNumber && c.text.trim().isNotEmpty) c]
    ..sort((a, b) => a.row.compareTo(b.row));
  for (final c in pns.take(count)) {
    out.add({
      'pn': c.text.trim(),
      'desc': byPlace[(c.row, desc)]?.text.trim() ?? '',
      'qty': qty == null ? '' : byPlace[(c.row, qty)]?.text.trim() ?? '',
      'ref': c.ref,
    });
  }
  return out;
}
