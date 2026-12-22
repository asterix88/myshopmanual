import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mymanual/src/auth.dart';
import 'package:mymanual/src/models.dart';
import 'package:mymanual/src/screens/viewer_screen.dart';
import 'package:mymanual/src/search.dart';
import 'package:mymanual/src/store.dart';

/// test/fixtures holds a tiny manual built by tools/build_packages.py.
final fixtures = Directory('test/fixtures');

Map<String, dynamic> fixtureCatalog() =>
    jsonDecode(File('${fixtures.path}/catalog.json').readAsStringSync()) as Map<String, dynamic>;

/// Serves files from test/fixtures like the R2 bucket would.
MockClient fixtureServer({Map<String, dynamic>? catalog, Set<String>? corrupt}) {
  return MockClient((request) async {
    final path = request.url.path.replaceFirst(RegExp(r'^/'), '');
    if (path == 'catalog.json') {
      return http.Response(jsonEncode(catalog ?? fixtureCatalog()), 200);
    }
    final file = File('${fixtures.path}/$path');
    if (!file.existsSync()) return http.Response('not found', 404);
    final bytes = file.readAsBytesSync();
    if (corrupt?.contains(path) ?? false) bytes[0] ^= 0xff;
    return http.Response.bytes(bytes, 200);
  });
}

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('mymanual');
    // Give up on the first dropped connection unless a test says otherwise.
    AppStore.retryDelays = const [];
  });
  tearDown(() => root.deleteSync(recursive: true));

  group('catalog', () {
    test('parses the pipeline output', () {
      final catalog = Catalog.fromJson(fixtureCatalog());
      final unit = catalog.units.single;
      expect(unit.name, 'TEST1-1');
      expect(unit.kind, 'Excavator');
      final file = unit.files.single;
      expect(file.key, 'TEST1/OMM_Test_Unit');
      expect(file.type, DocType.omm);
      expect(file.pages, 4);
      expect(file.updatedAt, isNotNull);
    });
  });

  group('machine folders', () {
    Unit unit(String id, [String kind = '']) => Unit(id: id, name: id, kind: kind, files: const []);

    test('model codes sort into excavator and bulldozer', () {
      for (final id in ['PC2000-11', 'PC1250-11', 'CAT395', 'PC500-10', 'PC210']) {
        expect(unit(id).machine, Machine.excavator, reason: id);
      }
      for (final id in ['D375', 'D155', 'D85']) {
        expect(unit(id).machine, Machine.bulldozer, reason: id);
      }
      expect(unit('GD825').machine, Machine.other);
    });

    test('kind from unit.json wins over the model code', () {
      expect(unit('CATD9', 'Bulldozer').machine, Machine.bulldozer);
      expect(unit('X1', 'Excavator').machine, Machine.excavator);
    });

    test('the kelompok folder of the source layout wins over both', () {
      final hd = Unit.fromJson({'id': 'HD785-7', 'section': 'wheel', 'kelompok': 'hd', 'files': const []});
      expect(hd.section, 'WHEEL');
      expect(hd.machine, const Machine('HD'));
      final old = Unit.fromJson({'id': 'PC210', 'files': const []});
      expect(old.section, defaultSection);
      expect(old.machine, Machine.excavator);
    });

    test('Home order: Excavator, Bulldozer, others A-Z, Lainnya last', () {
      Unit k(String id, String kelompok) => Unit(id: id, name: id, kind: '', files: const [], kelompok: kelompok);
      final units = [k('X', 'LAINNYA'), k('G', 'GRADER'), k('D85', ''), k('H', 'HD'), k('PC210', '')];
      expect(Machine.ordered(units).map((m) => m.label), ['EXCAVATOR', 'BULLDOZER', 'GRADER', 'HD', 'LAINNYA']);
    });
  });

  group('updates', () {
    final catalog = Catalog.fromJson(fixtureCatalog());
    final file = catalog.files.single;

    test('a file not seen before is new; once seen it is not', () {
      expect(computeUpdates(remote: catalog, local: {}, seenKeys: {}).single.kind, UpdateKind.added);
      expect(computeUpdates(remote: catalog, local: {}, seenKeys: {file.key}), isEmpty);
    });

    test('a downloaded file with a different hash has a new version', () {
      final old = ManualFile.fromJson(file.unitId, {
        ...file.toJson(),
        'pdf': {...file.pdf.toJson(), 'sha256': 'old'},
      });
      final updates = computeUpdates(
        remote: catalog,
        local: {file.key: LocalManual(file: old, unitName: 'TEST1-1')},
        seenKeys: {file.key},
      );
      expect(updates.single.kind, UpdateKind.newVersion);
    });

    test('a downloaded file missing from the server is withdrawn', () {
      final updates = computeUpdates(
        remote: Catalog.empty,
        local: {file.key: LocalManual(file: file, unitName: 'TEST1-1')},
        seenKeys: {},
      );
      expect(updates.single.kind, UpdateKind.withdrawn);
    });
  });

  group('search', () {
    final index = '${fixtures.path}/units/TEST1/OMM_Test_Unit.sqlite';

    test('builds an FTS query with a prefix on the last word', () {
      expect(toFtsQuery('hydraulic oil fil'), '"hydraulic" "oil" "fil"*');
      expect(toFtsQuery('  "  '), '');
      expect(toFtsQuery('hydrau oil', everyWordPrefix: true), '"hydrau"* "oil"*');
    });

    test('finds pages with their section and highlighted snippet', () {
      final result = searchIndexesSync({'k': index}, toFtsQuery('hydraulic oil filter'));
      expect(result.pageCounts['k'], 2);
      final best = result.hits.first;
      expect([2, 3], contains(best.page));
      expect(best.section, isNotNull);
      expect(best.snippet, contains(SearchHit.matchStart));
    });

    test('prefix search works while typing', () {
      final result = searchIndexesSync({'k': index}, toFtsQuery('track ten'));
      expect(result.hits.single.page, 4);
      expect(result.hits.single.section, 'Track tension');
    });

    test('the viewer finds every matching page of one manual, in page order', () {
      final found = searchPagesInIndexSync(index, toFtsQuery('hydraulic oil filter'), 'hydraulic oil filter');
      // Page 2 has the words twice, page 3 once.
      expect(found.pages, [(page: 2, count: 2), (page: 3, count: 1)]);
      expect(found.pattern!.pattern, queryPattern('hydraulic oil filter')!.pattern);
      expect(searchPagesInIndexSync(index, toFtsQuery('zzz'), 'zzz').pages, isEmpty);
    });

    test('only pages with the words together and in order count', () {
      // "the hydraulic" stands together on page 2; page 3 has both words apart.
      final together = searchPagesInIndexSync(index, toFtsQuery('the hydraulic'), 'the hydraulic');
      expect(together.pages, [(page: 2, count: 1)]);
      // "oil caution" is never together, so nothing is found.
      expect(searchPagesInIndexSync(index, toFtsQuery('oil caution'), 'oil caution').pages, isEmpty);
      // Words typed only partly still find the phrase.
      final partly = searchPagesInIndexSync(index, toFtsQuery('hydrau oil fil', everyWordPrefix: true), 'hydrau oil fil');
      expect(partly.pages, [(page: 2, count: 2), (page: 3, count: 1)]);
    });

    test('a phrase needs its words in order, but may sit inside longer words', () {
      final pattern = queryPattern('u frame')!;
      expect(pattern.hasMatch('U FRAME'), isTrue);
      expect(pattern.hasMatch('U-frame'), isTrue);
      expect(pattern.hasMatch('MENU FRAMES'), isTrue);
      expect(pattern.hasMatch('U ... BOLT FRAME'), isFalse);
      expect(pattern.hasMatch('FRAME U'), isFalse);
    });

    test('a part number matches across a dash, space or line break', () {
      final pattern = queryPattern('01010-81640')!;
      expect(pattern.hasMatch('BOLT 01010-81640 1'), isTrue);
      expect(pattern.hasMatch('01010 81640'), isTrue);
      expect(pattern.hasMatch('01010\u201081640'), isTrue);
      expect(pattern.hasMatch('01010-81660'), isFalse);
      expect(queryPattern('Clearance')!.allMatches('VALVE CLEARANCE, clearance').length, 2);
      expect(queryPattern(' - '), isNull);
    });

    test('reads the bookmarks', () {
      final toc = loadToc(index);
      expect(toc.map((e) => e.title), contains('Hydraulic oil filter clogging caution lamp'));
    });
  });

  group('store', () {
    test('refresh, download, search, delete, and reopen offline', () async {
      var store = await AppStore.open(root: root, client: fixtureServer());
      await store.setServerUrl('https://example.test');
      expect(store.online, isTrue);
      expect(store.units.single.name, 'TEST1-1');
      // First contact: existing manuals are not "new".
      expect(store.updates, isEmpty);

      final file = store.catalog.files.single;
      await store.download(file, unitName: 'TEST1-1');
      expect(store.isDownloaded(file.key), isTrue);
      expect(File(store.pdfPath(file)).existsSync(), isTrue);
      expect(store.searchableIndexes().keys, [file.key]);
      expect(store.searchableIndexes(models: {'TEST1'}).keys, [file.key]);
      expect(store.searchableIndexes(models: {'PC210'}), isEmpty);

      store.setLastRead(file.key, 3, section: 'Maintenance');
      store.toggleBookmark(file.key, 2);
      await Future<void>.delayed(const Duration(milliseconds: 600));

      // Reopen without network: everything downloaded is still there.
      store.dispose();
      store = await AppStore.open(
        root: root,
        client: MockClient((_) async => throw const SocketException('offline')),
      );
      await store.refresh();
      expect(store.online, isFalse);
      expect(store.units.single.files.single.key, file.key);
      expect(store.lastRead?.page, 3);
      expect(store.lastPages[file.key], 3);
      store.hideLastRead();
      expect(store.lastRead?.hidden, isTrue);
      // Reading again brings the card back.
      store.setLastRead(file.key, 4);
      expect(store.lastRead?.hidden, isFalse);
      expect(store.isBookmarked(file.key, 2), isTrue);

      await store.deleteManuals([file.key]);
      expect(store.isDownloaded(file.key), isFalse);
      expect(File(store.pdfPath(file)).existsSync(), isFalse);
      expect(store.lastRead, isNull);
      expect(store.lastPages, isEmpty);
      store.dispose();
    });

    test('an NRP with two sections picks one on Home; SEMUA shows in both', () async {
      Map<String, dynamic> unit(String id, String section, String kelompok) =>
          {'id': id, 'section': section, 'kelompok': kelompok, 'files': const []};
      final catalog = {
        'generated_at': '2026-10-29T00:00:00Z',
        'units': [unit('PC210', 'TRACK', 'EXCAVATOR'), unit('HD785', 'WHEEL', 'HD'), unit('MLU', 'SEMUA', 'UMUM')],
      };
      final store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
      expect(store.sections, ['TRACK', 'WHEEL']);
      expect(store.homeSection, 'TRACK');
      expect(store.homeUnits.map((u) => u.id), unorderedEquals(['PC210', 'MLU']));
      store.setHomeSection('WHEEL');
      expect(store.homeUnits.map((u) => u.id), unorderedEquals(['HD785', 'MLU']));
      store.dispose();
    });

    test('manuals of a section the NRP left are removed from the phone', () async {
      final catalog = fixtureCatalog();
      var store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
      final file = store.catalog.files.single;
      await store.download(file, unitName: 'TEST1-1');
      store.dispose();

      // The NRP moved to another section: the server hides TEST1.
      store = await AppStore.open(
        root: root,
        client: fixtureServer(catalog: {...catalog, 'units': const [], 'hidden_units': ['TEST1']}),
      );
      await store.refresh();
      expect(store.isDownloaded(file.key), isFalse);
      expect(File(store.pdfPath(file)).existsSync(), isFalse);
      expect(store.units, isEmpty);
      store.dispose();
    });

    test('an install saved with the old r2.dev address moves to the default', () async {
      File('${root.path}/state.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode({'server': 'https://pub-123.r2.dev'}));
      final store = await AppStore.open(root: root, client: fixtureServer());
      expect(store.serverUrl, defaultServerUrl);
      store.dispose();
    });

    test('a corrupted download is rejected and the bad file removed', () async {
      final store = await AppStore.open(
        root: root,
        client: fixtureServer(corrupt: {'units/TEST1/OMM_Test_Unit.pdf'}),
      );
      await store.setServerUrl('https://example.test');
      final file = store.catalog.files.single;
      await expectLater(store.download(file, unitName: 'TEST1-1'), throwsA(isA<FileSystemException>()));
      expect(store.isDownloaded(file.key), isFalse);
      expect(File('${store.pdfPath(file)}.part').existsSync(), isFalse);
      // The index arrived intact and is kept for the next try.
      expect(store.partialBytes(file), file.index.size);
      store.dispose();
    });

    test('an interrupted download continues where it stopped', () async {
      final pdfPath = 'units/TEST1/OMM_Test_Unit.pdf';
      final pdfBytes = File('${fixtures.path}/$pdfPath').readAsBytesSync();
      final ranges = <String?>[];
      var dropConnection = true;
      final client = MockClient.streaming((request, _) async {
        final path = request.url.path.replaceFirst(RegExp(r'^/'), '');
        if (path != pdfPath) {
          return fixtureServer().send(http.Request(request.method, request.url));
        }
        ranges.add(request.headers['Range']);
        if (dropConnection) {
          // Send half the PDF, then lose the connection.
          Stream<List<int>> body() async* {
            yield pdfBytes.sublist(0, pdfBytes.length ~/ 2);
            throw const SocketException('Network is unreachable');
          }
          return http.StreamedResponse(body(), 200);
        }
        final from = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(request.headers['Range']!)!.group(1)!);
        return http.StreamedResponse(Stream.value(pdfBytes.sublist(from)), 206);
      });
      final store = await AppStore.open(root: root, client: client);
      await store.setServerUrl('https://example.test');
      final file = store.catalog.files.single;

      await expectLater(store.download(file, unitName: 'TEST1-1'), throwsA(isA<DownloadInterrupted>()));
      expect(store.isDownloaded(file.key), isFalse);
      expect(store.partialBytes(file), greaterThanOrEqualTo(pdfBytes.length ~/ 2));

      dropConnection = false;
      await store.download(file, unitName: 'TEST1-1');
      expect(ranges.last, 'bytes=${pdfBytes.length ~/ 2}-');
      expect(store.isDownloaded(file.key), isTrue);
      expect(File(store.pdfPath(file)).readAsBytesSync(), pdfBytes);
      expect(store.partialBytes(file), 0);
      store.dispose();
    });

    test('a dropped connection is retried by itself from where it stopped', () async {
      AppStore.retryDelays = const [Duration.zero];
      final pdfPath = 'units/TEST1/OMM_Test_Unit.pdf';
      final pdfBytes = File('${fixtures.path}/$pdfPath').readAsBytesSync();
      final ranges = <String?>[];
      final client = MockClient.streaming((request, _) async {
        final path = request.url.path.replaceFirst(RegExp(r'^/'), '');
        if (path != pdfPath) {
          return fixtureServer().send(http.Request(request.method, request.url));
        }
        ranges.add(request.headers['Range']);
        if (ranges.length == 1) {
          Stream<List<int>> body() async* {
            yield pdfBytes.sublist(0, pdfBytes.length ~/ 2);
            throw const SocketException('Network is unreachable');
          }
          return http.StreamedResponse(body(), 200);
        }
        final from = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(request.headers['Range']!)!.group(1)!);
        return http.StreamedResponse(Stream.value(pdfBytes.sublist(from)), 206);
      });
      final store = await AppStore.open(root: root, client: client);
      await store.setServerUrl('https://example.test');
      final file = store.catalog.files.single;

      await store.download(file, unitName: 'TEST1-1');
      expect(ranges, [null, 'bytes=${pdfBytes.length ~/ 2}-']);
      expect(store.isDownloaded(file.key), isTrue);
      expect(File(store.pdfPath(file)).readAsBytesSync(), pdfBytes);
      store.dispose();
    });

    test('a paused download keeps what arrived and resumes from there', () async {
      final pdfPath = 'units/TEST1/OMM_Test_Unit.pdf';
      final pdfBytes = File('${fixtures.path}/$pdfPath').readAsBytesSync();
      final half = pdfBytes.length ~/ 2;
      final ranges = <String?>[];
      final gate = Completer<void>();
      var firstTry = true;
      final client = MockClient.streaming((request, _) async {
        final path = request.url.path.replaceFirst(RegExp(r'^/'), '');
        if (path != pdfPath) {
          return fixtureServer().send(http.Request(request.method, request.url));
        }
        ranges.add(request.headers['Range']);
        if (firstTry) {
          firstTry = false;
          Stream<List<int>> body() async* {
            yield pdfBytes.sublist(0, half);
            await gate.future;
            yield pdfBytes.sublist(half);
          }
          return http.StreamedResponse(body(), 200);
        }
        final from = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(request.headers['Range']!)!.group(1)!);
        return http.StreamedResponse(Stream.value(pdfBytes.sublist(from)), 206);
      });
      final store = await AppStore.open(root: root, client: client);
      await store.setServerUrl('https://example.test');
      final file = store.catalog.files.single;

      final first = store.download(file, unitName: 'TEST1-1');
      while ((store.downloads[file.key]?.received ?? 0) < file.index.size + half) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      store.pauseDownload(file.key);
      gate.complete();
      await first;
      expect(store.isDownloaded(file.key), isFalse);
      expect(store.downloads, isEmpty);
      expect(store.partialBytes(file), file.index.size + half);

      await store.download(file, unitName: 'TEST1-1');
      expect(ranges.last, 'bytes=$half-');
      expect(File(store.pdfPath(file)).readAsBytesSync(), pdfBytes);
      store.dispose();
    });

    test('a manual added on the server later lights the bell', () async {
      final catalog = fixtureCatalog();
      var store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
      store.dispose();

      final unit = (catalog['units'] as List).single as Map<String, dynamic>;
      final extra = {...(unit['files'] as List).single as Map<String, dynamic>, 'id': 'Shop_Manual_New'};
      unit['files'] = [...unit['files'] as List, extra];
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.refresh();
      expect(store.updates.single.kind, UpdateKind.added);
      store.markUpdatesSeen();
      expect(store.updates, isEmpty);
      store.dispose();
    });

    test('opening the update list clears the bell for every kind of change', () async {
      final catalog = fixtureCatalog();
      final unit = (catalog['units'] as List).single as Map<String, dynamic>;
      final file = (unit['files'] as List).single as Map<String, dynamic>;
      var store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
      await store.download(store.catalog.files.single, unitName: 'TEST1-1');
      store.dispose();

      // The manual is withdrawn from the server.
      unit['files'] = [];
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.refresh();
      expect(store.unseenUpdates.single.kind, UpdateKind.withdrawn);
      expect(store.listedUpdates, hasLength(1));
      store.markUpdatesSeen();
      expect(store.unseenUpdates, isEmpty);
      // Seen, but kept on the list until the bin clears it.
      expect(store.listedUpdates, hasLength(1));
      expect(store.isUnseen(store.listedUpdates.single), isFalse);
      expect(store.isDownloaded(store.local.keys.single), isTrue);
      store.dispose();

      // Seen state survives a restart.
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.refresh();
      expect(store.unseenUpdates, isEmpty);
      store.dispose();

      // It comes back as a new version: the bell lights once, then clears,
      // while the list still offers the update.
      unit['files'] = [
        {...file, 'pdf': {...file['pdf'] as Map<String, dynamic>, 'sha256': 'f' * 64}},
      ];
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.refresh();
      expect(store.unseenUpdates.single.kind, UpdateKind.newVersion);
      store.markUpdatesSeen();
      expect(store.unseenUpdates, isEmpty);
      expect(store.listedUpdates.map((u) => u.kind), [UpdateKind.newVersion, UpdateKind.withdrawn]);
      store.clearUpdates();
      expect(store.listedUpdates, isEmpty);
      store.dispose();
    });

    test('opening a unit clears its updates from the bell; the list keeps them', () async {
      final catalog = fixtureCatalog();
      var store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.setServerUrl('https://example.test');
      store.dispose();

      final unit = (catalog['units'] as List).single as Map<String, dynamic>;
      final extra = {...(unit['files'] as List).single as Map<String, dynamic>, 'id': 'Shop_Manual_New'};
      unit['files'] = [...unit['files'] as List, extra];
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.refresh();
      final update = store.unseenUpdates.single;
      store.markUnitUpdatesSeen(update.file.unitId);
      expect(store.unseenUpdates, isEmpty);
      expect(store.listedUpdates.single.seenKey, update.seenKey);
      store.dispose();

      // The list survives a restart.
      store = await AppStore.open(root: root, client: fixtureServer(catalog: catalog));
      await store.refresh();
      expect(store.listedUpdates.single.seenKey, update.seenKey);
      store.dispose();
    });
  });

  test('outlineFromToc nests deeper bookmark rows under the one before', () {
    final outline = outlineFromToc(const [
      (level: 1, title: 'Index', page: 2),
      (level: 1, title: 'Engine', page: 10),
      (level: 2, title: 'Removal', page: 11),
      (level: 3, title: 'Steps', page: 12),
      (level: 2, title: 'Installation', page: 14),
      (level: 1, title: 'Hydraulic', page: 20),
    ]);
    expect([for (final n in outline) n.title], ['Index', 'Engine', 'Hydraulic']);
    expect([for (final n in outline[1].children) n.title], ['Removal', 'Installation']);
    expect(outline[1].children.first.children.single.dest?.pageNumber, 12);
    expect(outline[2].children, isEmpty);
  });
}

/// A session as the server would give it, for tests.
Session testSession({bool admin = false, bool quizAdmin = false, String token = 't', String nrp = '21045678'}) => Session(
      token: token,
      nrp: nrp,
      name: admin ? 'Admin' : 'Budi',
      admin: admin,
      quizAdmin: quizAdmin,
      issuedAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(days: 30)),
    );
