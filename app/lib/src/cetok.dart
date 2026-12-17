import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'platform/io.dart';

/// One row of Cetok Online's stock: one part number of one unit model at one
/// location with one status (RFU / NOT RFU, or none once it ran out).
class CetokPart {
  const CetokPart({
    required this.id,
    required this.unit,
    required this.pn,
    required this.desc,
    required this.loc,
    required this.qty,
    this.status,
    this.remarks,
  });

  factory CetokPart.fromJson(Map<String, dynamic> json) => CetokPart(
        id: '${json['id']}',
        unit: json['unit'] as String? ?? '',
        pn: json['pn'] as String? ?? '',
        desc: json['desc'] as String? ?? '',
        loc: (json['loc'] as String? ?? '').trim(),
        qty: (json['qty'] as num?)?.toInt() ?? 0,
        status: _blankToNull(json['status'] as String?)?.toUpperCase(),
        remarks: _blankToNull(json['remarks'] as String?),
      );

  static String? _blankToNull(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

  final String id;
  final String unit;

  /// May hold several part numbers separated by commas or semicolons.
  final String pn;
  final String desc;
  final String loc;
  final int qty;
  final String? status;
  final String? remarks;

  Map<String, dynamic> toJson() => {
        'id': id,
        'unit': unit,
        'pn': pn,
        'desc': desc,
        'loc': loc,
        'qty': qty,
        'status': status,
        'remarks': remarks,
      };

  /// The part numbers in [pn], one per entry, like the website shows them.
  List<String> get numbers => [
        for (final n in pn.split(RegExp(r'[,;]+'))) if (n.trim().isNotEmpty) n.trim(),
      ];

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return q.isEmpty || pn.toLowerCase().contains(q) || desc.toLowerCase().contains(q);
  }
}

/// What one line of Cetok Online's history records.
enum CetokKind { input, take, move }

/// One line of Cetok Online's history (riwayat), as its website shows it.
/// A transfer is stored as a take whose note reads
/// "TRANSFER KE `location` (`status`)" with " - `note`" when one was typed.
class CetokEntry {
  const CetokEntry({
    required this.id,
    required this.time,
    required this.kind,
    required this.unit,
    required this.pn,
    required this.desc,
    required this.qty,
    this.loc = '',
    this.dest,
    this.note,
    this.name,
    this.nrp,
    this.status,
    this.wo,
    this.woTake,
  });

  factory CetokEntry.fromJson(Map<String, dynamic> json) {
    final raw = (json['note'] as String? ?? '').trim();
    final moved = json['type'] != 'masuk' ? _transfer.firstMatch(raw) : null;
    final kind = json['type'] == 'masuk' ? CetokKind.input : (moved != null || raw.startsWith('TRANSFER KE ') ? CetokKind.move : CetokKind.take);
    final ts = json['ts'];
    return CetokEntry(
      id: '${json['id']}',
      time: ts is num ? DateTime.fromMillisecondsSinceEpoch(ts.round()) : DateTime.tryParse('$ts')?.toLocal() ?? DateTime(2000),
      kind: kind,
      unit: json['unit'] as String? ?? '',
      pn: json['pn'] as String? ?? '',
      desc: json['desc'] as String? ?? '',
      qty: (json['qty'] as num?)?.toInt() ?? 0,
      loc: (json['loc'] as String? ?? '').trim(),
      dest: moved?[1],
      note: CetokPart._blankToNull(moved == null ? raw : moved[3]),
      name: CetokPart._blankToNull(json['nama'] as String?),
      nrp: CetokPart._blankToNull('${json['nrp'] ?? ''}'),
      status: CetokPart._blankToNull(json['status'] as String?)?.toUpperCase(),
      wo: CetokPart._blankToNull(json['wo'] as String?),
      woTake: CetokPart._blankToNull(json['wo_ambil'] as String?),
    );
  }

  static final _transfer = RegExp(r'^TRANSFER KE (.+?) \((RFU|NOT RFU)\)(?: - (.*))?$');

  final String id;
  final DateTime time;
  final CetokKind kind;
  final String unit;
  final String pn;
  final String desc;
  final int qty;
  final String loc;

  /// Where a transfer went.
  final String? dest;
  final String? note;
  final String? name;
  final String? nrp;
  final String? status;
  final String? wo;
  final String? woTake;
}

/// The history list with its filters, read a page at a time. Several units
/// are read one unit each (the database filters by one unit) and merged
/// newest first.
class CetokHistory {
  CetokHistory(this._cetok, {required this.units, this.kind, this.search = ''})
      : _sources = [for (final u in units.isEmpty ? const <String?>[null] : units) _Source(u)];

  static const pageSize = 20;

  final Cetok _cetok;
  final List<String> units;
  final CetokKind? kind;
  final String search;
  final List<_Source> _sources;

  final List<CetokEntry> entries = [];

  /// Lines matching the filters, all units together; null before the first page.
  int? total;

  bool get done => _sources.every((s) => s.rows.isEmpty && s.finished);

  /// Reads up to [pageSize] more lines.
  Future<void> more() async {
    final target = entries.length + pageSize;
    while (entries.length < target) {
      await Future.wait([for (final s in _sources) if (s.rows.isEmpty && !s.finished) _fetch(s)]);
      total = _sources.fold<int>(0, (n, s) => n + (s.total ?? 0));
      _Source? next;
      for (final s in _sources) {
        if (s.rows.isEmpty) continue;
        if (next == null || s.rows.first.time.isAfter(next.rows.first.time)) next = s;
      }
      if (next == null) return;
      entries.add(next.rows.removeAt(0));
    }
  }

  Future<void> _fetch(_Source s) async {
    final data = await _cetok._rpc('get_riwayat_page', {
      'p_page': s.page + 1,
      'p_page_size': pageSize,
      'p_jenis': switch (kind) {
        CetokKind.input => 'masuk',
        CetokKind.take => 'keluar',
        CetokKind.move => 'transfer',
        null => null,
      },
      'p_unit': s.unit,
      'p_search': search.trim().isEmpty ? null : search.trim(),
      'p_show_hidden': _cetok.showAll,
    });
    final rows = (data is Map ? data['rows'] : null) as List? ?? const [];
    s.page++;
    s.total = (data is Map ? data['total'] as num? : null)?.toInt() ?? 0;
    s.rows.addAll([for (final r in rows) CetokEntry.fromJson((r as Map).cast<String, dynamic>())]);
    if (rows.length < pageSize || s.page * pageSize >= s.total!) s.finished = true;
  }
}

class _Source {
  _Source(this.unit);
  final String? unit;
  final rows = <CetokEntry>[];
  int page = 0;
  int? total;
  bool finished = false;
}

class CetokException implements Exception {
  CetokException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The model code a unit name starts with (PC210-10MO -> PC210, D375A-6R ->
/// D375), so Cetok Online's units match the manuals' units.
String unitModelCode(String unit) =>
    RegExp(r'^[A-Z]+\d+').firstMatch(unit.toUpperCase().replaceAll(RegExp(r'[\s_]'), ''))?[0] ?? unit.toUpperCase();

/// One section's Cetok Online: its Supabase project and the unit models
/// offered in Input. The MyManual server sends the ones of the NRP's
/// sections (ai-worker/cetok.json), so a section gets its Cetok without an
/// app update; a section with none shows "Fitur sedang dalam tahap
/// pengembangan".
class CetokSite {
  const CetokSite({required this.url, required this.key, this.units = const [], this.showAll});

  factory CetokSite.fromJson(Map<String, dynamic> json) => CetokSite(
        url: json['url'] as String? ?? '',
        key: json['key'] as String? ?? '',
        units: [for (final u in json['unit'] as List? ?? const []) '$u'],
        showAll: json['show_all'] as bool?,
      );

  /// Track's Cetok, used until the server has answered once (phones that
  /// updated the app offline keep working).
  static const track = CetokSite(
    url: 'https://zdmlydqxvtvuktcfijzx.supabase.co',
    key: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InpkbWx5ZHF4dnR2dWt0Y2Zpanp4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODcxMjE2NTksImV4cCI6MjEwMjY5NzY1OX0.HbZY03oiDZ9J7RkakbtVR3S3Dze89ttd2NbLQkqGYPY',
    units: [
      'PC2000-11R',
      'PC1250SP-11',
      'CAT395',
      'PC500LC-10R',
      'PC210-10MO',
      'D375A-6R',
      'D155A-6R',
      'D85ESS-2',
    ],
  );

  /// The Supabase project. The key is the public (anon) one the website
  /// ships; what it may do is limited by the database's own rules.
  final String url;
  final String key;

  /// Unit models for new stock, as on the website.
  final List<String> units;

  /// Every location (true) or some (false), as the server settled it; null
  /// from a server that only sends the admin's choice.
  final bool? showAll;

  bool get usable => url.startsWith('https://') && key.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'url': url,
        'key': key,
        'unit': units,
        if (showAll != null) 'show_all': showAll,
      };
}

/// Cetok Online's parts stock, read and changed through the same database
/// functions (Supabase RPC) as its website and WhatsApp bot, so the stock
/// rules (no negative stock, upper case, every change in its history) stay
/// in the database. The last list read is kept on the phone for offline use.
/// One per section; [site] says which database.
class Cetok extends ChangeNotifier {
  Cetok({required this.cachePath, required this.client, this.showAllSetting, CetokSite? site, Uri? baseUrl, String? key})
      : site = baseUrl == null && key == null
            ? site ?? CetokSite.track
            : CetokSite(
                url: (baseUrl ?? Uri.parse((site ?? CetokSite.track).url)).toString(),
                key: key ?? (site ?? CetokSite.track).key,
                units: (site ?? CetokSite.track).units,
              );

  /// The database this stock comes from; the server may change it.
  CetokSite site;

  /// Unit models for new stock, as on the website.
  List<String> get unitModels => site.units.isEmpty ? CetokSite.track.units : site.units;

  final String cachePath;

  /// Asks the MyManual server whether an admin chose to show every location;
  /// null when it can't be reached (the last answer stays).
  final Future<bool?> Function()? showAllSetting;

  /// true: every location, like stock-spareparts.vercel.app. false (the
  /// default): only LOGISTIK, FABRIKASI, LAYDOWN and TRACKINDO, like
  /// cetok-online.vercel.app (the database hides the rest).
  bool showAll = false;
  final http.Client client;
  Uri get _base => Uri.parse(site.url);
  String get _key => site.key;

  List<CetokPart> parts = const [];
  DateTime? updated;
  bool loading = false;
  String? error;

  /// The name last used for a transaction, filled in next time.
  String name = '';

  /// The last purposes typed for Ambil, newest first, offered as shortcuts.
  List<String> recentNotes = const [];

  bool _loaded = false;
  bool _again = false;

  /// Reads the copy kept on the phone, then the live stock.
  Future<void> open() async {
    if (!_loaded) {
      _loaded = true;
      try {
        final file = File(cachePath);
        if (await file.exists()) {
          final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
          parts = [for (final p in json['parts'] as List? ?? const []) CetokPart.fromJson(p as Map<String, dynamic>)];
          final at = json['updated'] as String?;
          updated = at == null ? null : DateTime.tryParse(at);
          name = json['name'] as String? ?? '';
          recentNotes = [for (final n in json['notes'] as List? ?? const []) '$n'];
          showAll = json['show_all'] as bool? ?? false;
          notifyListeners();
        }
      } on Object catch (e) {
        debugPrint('cetok cache unreadable: $e');
      }
    }
    await refresh();
  }

  Future<void> refresh() async {
    if (loading) {
      // A change was saved while reading: read again once this one is done.
      _again = true;
      return;
    }
    loading = true;
    notifyListeners();
    try {
      showAll = await showAllSetting?.call() ?? showAll;
      final data = await _rpc('get_all_data', {'p_riwayat_limit': 1, 'p_show_hidden': showAll});
      final list = (data is Map ? data['parts'] : null) as List? ?? const [];
      parts = [for (final p in list) CetokPart.fromJson((p as Map).cast<String, dynamic>())];
      updated = DateTime.now();
      error = null;
      unawaited(_save());
    } on CetokException catch (e) {
      error = e.message;
    } finally {
      loading = false;
      notifyListeners();
    }
    if (_again) {
      _again = false;
      await refresh();
    }
  }

  /// Takes [qty] of [part] out of stock.
  Future<void> take(CetokPart part, {required int qty, required String note, required String name}) async {
    await _write('ambil_barang', {'p_id': part.id, 'p_qty': qty, 'p_note': note.trim(), 'p_nama': name.trim()}, name);
    final used = note.trim().toUpperCase();
    if (used.isEmpty) return;
    recentNotes = [used, ...recentNotes.where((n) => n != used)].take(3).toList();
    notifyListeners();
    unawaited(_save());
  }

  /// Moves [qty] of [part] to another location and/or status.
  Future<void> move(
    CetokPart part, {
    required int qty,
    required String location,
    required String status,
    required String note,
    required String name,
  }) =>
      _write('transfer_stok', {
        'p_source_id': part.id,
        'p_qty': qty,
        'p_dest_loc': location.trim(),
        'p_dest_status': status,
        'p_note': note.trim(),
        'p_nama': name.trim(),
      }, name);

  /// Adds stock: a new row, or more of an existing one.
  Future<void> add({
    required String unit,
    required String pn,
    required String desc,
    required String location,
    required int qty,
    required String status,
    required String remarks,
    required String name,
  }) =>
      _write('input_barang', {
        'p_unit': unit,
        'p_pn': pn.trim(),
        'p_desc': desc.trim(),
        'p_loc': location.trim(),
        'p_qty': qty,
        'p_nama': name.trim(),
        'p_status': status,
        'p_remarks': remarks.trim(),
      }, name);

  Future<void> _write(String function, Map<String, dynamic> args, String usedName) async {
    await _rpc(function, args);
    name = usedName.trim();
    await refresh();
  }

  /// Locations in the stock list, for filters and suggestions.
  List<String> get locations {
    final seen = <String, String>{};
    for (final p in parts) {
      if (p.loc.isNotEmpty) seen.putIfAbsent(p.loc.toLowerCase(), () => p.loc);
    }
    return seen.values.toList()..sort();
  }

  /// Unit models in the stock list, in the website's order first.
  List<String> get units {
    final inStock = {for (final p in parts) p.unit};
    return [
      for (final u in unitModels) if (inStock.contains(u)) u,
      ...(inStock.difference(unitModels.toSet()).toList()..sort()),
    ];
  }

  Future<dynamic> _rpc(String function, Map<String, dynamic> args) async {
    final http.Response response;
    try {
      response = await client
          .post(
            _base.resolve('/rest/v1/rpc/$function'),
            headers: {
              'apikey': _key,
              'authorization': 'Bearer $_key',
              'content-type': 'application/json',
            },
            body: jsonEncode(args),
          )
          .timeout(const Duration(seconds: 30));
    } on Exception {
      throw CetokException('Gagal terhubung ke Cetok Online. Periksa koneksi internet kamu');
    }
    final body = utf8.decode(response.bodyBytes);
    dynamic data;
    try {
      data = body.isEmpty ? null : jsonDecode(body);
    } on FormatException {
      data = null;
    }
    if (response.statusCode >= 300) {
      // The database's own message, e.g. "Stok tidak cukup".
      final message = data is Map ? data['message'] as String? : null;
      throw CetokException(message ?? 'Cetok Online sedang bermasalah (kode ${response.statusCode}).');
    }
    return data;
  }

  Future<void> _save() async {
    try {
      final file = File(cachePath);
      await file.parent.create(recursive: true);
      final tmp = File('$cachePath.${DateTime.now().microsecondsSinceEpoch}.tmp');
      await tmp.writeAsString(jsonEncode({
        'parts': [for (final p in parts) p.toJson()],
        'updated': updated?.toIso8601String(),
        'name': name,
        'notes': recentNotes,
        'show_all': showAll,
      }));
      await tmp.rename(cachePath);
    } on Object catch (e) {
      debugPrint('saving cetok cache failed: $e');
    }
  }
}
