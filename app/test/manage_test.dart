import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mymanual/src/admin_api.dart';
import 'package:mymanual/src/manage_api.dart';
import 'package:mymanual/src/models.dart';
import 'package:mymanual/src/platform/picked_file.dart';
import 'package:mymanual/src/screens/manage/manage_controller.dart';
import 'package:mymanual/src/screens/manage/manage_screen.dart';
import 'package:mymanual/src/screens/shell.dart';
import 'package:mymanual/src/store.dart';
import 'package:mymanual/src/theme.dart';

import 'store_test.dart' show fixtureServer, testSession;

/// The Kelola manual endpoints of ai-worker/src/manage.ts, in memory.
class FakeManageServer {
  final parts = <String, Map<int, int>>{}; // key -> part number -> bytes
  final jobs = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> builds = [];
  final trash = <Map<String, dynamic>>[];
  final restored = <String>[];
  String spekHapus = 'Removal of cab*';
  bool partsFail = false;

  late final client = MockClient((request) async {
    final body = request.headers['content-type'] == 'application/json' && request.body.isNotEmpty
        ? jsonDecode(request.body) as Map<String, dynamic>
        : <String, dynamic>{};
    Map<String, dynamic> answer;
    switch (request.url.path) {
      case '/admin/manual/upload/start':
        final job = body['job'] as String? ?? '20261221090000-abcdef';
        final name = body['file'] as String;
        final key = 'inbox/$job/${parts.length}${name.substring(name.lastIndexOf('.'))}';
        parts[key] = {};
        answer = {'job': job, 'key': key, 'upload_id': 'u-$key'};
      case '/admin/manual/upload/part' when partsFail:
        return http.Response(jsonEncode({'error': 'server', 'message': 'Upload terputus'}), 500);
      case '/admin/manual/upload/part':
        final q = request.url.queryParameters;
        parts[q['key']]![int.parse(q['n']!)] = request.bodyBytes.length;
        answer = {'etag': 'e${q['n']}'};
      case '/admin/manual/upload/done' || '/admin/manual/upload/abort':
        answer = {'ok': true};
      case '/admin/manual/job':
        jobs.add(body);
        answer = {'job': body['job'], 'started': true};
      case '/admin/manual/status':
        answer = {'builds': builds};
      case '/admin/manual/trash':
        answer = {'items': trash};
      case '/admin/manual/restore':
        restored.add(body['key'] as String);
        answer = {'job': 'x', 'started': true};
      case '/admin/manual/settings':
        answer = {'spek_hapus': spekHapus};
      case '/admin/manual/retry':
        jobs.add({'retry': body['job']});
        answer = {'job': body['job'], 'started': true};
      default:
        return http.Response('{}', 404);
    }
    return http.Response(jsonEncode(answer), 200);
  });
}

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('manage');
    AppStore.retryDelays = const [];
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<AppStore> openStore() async {
    final store = await AppStore.open(root: root, client: fixtureServer());
    await store.setServerUrl('https://example.test');
    await store.signIn(testSession(admin: true), refreshNow: false);
    return store;
  }

  test('catalogs without source_path: the folder and the title', () {
    ManualFile file(Map<String, dynamic> extra) => ManualFile.fromJson('PC1250', {
      'id': 'sm',
      'title': 'SM PC1250',
      'pages': 1,
      'pdf': {'path': 'a', 'size': 1, 'sha256': ''},
      'index': {'path': 'b', 'size': 1, 'sha256': ''},
      ...extra,
    });
    expect(file({}).sourcePath, 'SM PC1250.pdf');
    expect(file({'group': 'Diagram / Wiring'}).sourcePath, 'Diagram/Wiring/SM PC1250.pdf');
    expect(file({'source_path': 'Shop/sm.pdf'}).sourcePath, 'Shop/sm.pdf');
  });

  test('build steps: where a build is, and where it failed', () {
    BuildStatus status(String state, [String step = '']) =>
        BuildStatus.fromJson({'job': 'j', 'state': state, 'step': step});
    expect(status('queued').current, BuildStep.queued);
    expect(status('verifying').current, BuildStep.verifying);
    expect(status('failed', 'building').current, BuildStep.building);
    expect(status('done').current, isNull);
    final item = TrashItem.fromJson({'key': 'trash/2026-12-01/units/PC210/sm.pdf', 'date': '2026-12-01'});
    expect(item.daysLeft(DateTime.utc(2026, 12, 21)), 10);
    expect(item.name, 'sm.pdf');
  });

  test('a big PDF goes up in equal parts, then one job puts it in the unit', () async {
    final server = FakeManageServer();
    final store = await openStore();
    final api = ManageApi(AdminApi(store, server.client, base: Uri.parse('https://ai.test')));
    final c = ManageController(store, api);
    await c.start();
    expect(c.folder!.id, 'TEST1');
    expect(c.spekHapus, 'Removal of cab*');

    final size = ManageApi.partSize * 2 + 5;
    await c.addFiles([MemoryFile('SM PC1250.pdf', Uint8List(size))]);
    expect(server.parts.values.single, {1: ManageApi.partSize, 2: ManageApi.partSize, 3: 5});
    final job = server.jobs.single;
    expect(job['unit'], 'TEST1');
    expect(job['actions'], [
      {'op': 'put', 'path': 'SM PC1250.pdf', 'object': server.parts.keys.single},
    ]);
    expect(c.uploads, isEmpty);

    // The last file of a unit stays: the build would refuse an empty unit.
    final messages = <String>[];
    c.onMessage = messages.add;
    await c.delete(c.files.single);
    expect(server.jobs, hasLength(1));
    expect(messages.single, startsWith('File terakhir'));
    c.dispose();
    store.dispose();
  });

  test('a failed upload stays on its own unit with the reason, and builds nothing', () async {
    final server = FakeManageServer()..partsFail = true;
    final store = await openStore();
    final api = ManageApi(AdminApi(store, server.client, base: Uri.parse('https://ai.test')));
    final c = ManageController(store, api);
    await c.start();
    await c.addFiles([MemoryFile('SM.pdf', Uint8List(10))]);
    expect(c.folderUploads.single.error, 'Upload terputus');
    expect(server.jobs, isEmpty);
    expect(c.addUnit('..', 'TRACK', 'EXCAVATOR'), isNotNull);
    expect(c.addUnit('PC300-8', 'TRACK', 'EXCAVATOR'), isNull);
    expect(c.folderUploads, isEmpty); // the new unit's page has no upload cards
    c.dispose();
    store.dispose();
  });

  test('a locked PDF waits for its password, which goes with the job', () async {
    final server = FakeManageServer();
    final store = await openStore();
    final api = ManageApi(AdminApi(store, server.client, base: Uri.parse('https://ai.test')));
    final c = ManageController(store, api);
    await c.start();
    final locked = Uint8List.fromList('%PDF-1.7 ... trailer << /Root 1 0 R /Encrypt 9 0 R >>'.codeUnits);
    await c.addFiles([MemoryFile('Training.pdf', locked), MemoryFile('OMM.pdf', Uint8List(4))]);
    // The open one is sent at once; the locked one waits on its card.
    expect(server.jobs.single['actions'], [
      {'op': 'put', 'path': 'OMM.pdf', 'object': server.parts.keys.single},
    ]);
    final waiting = c.folderUploads.single;
    expect((waiting.file.name, waiting.waitsForPassword), ('Training.pdf', true));

    await c.unlock(waiting, 'trainer');
    expect(server.jobs.last['actions'], [
      {'op': 'put', 'path': 'Training.pdf', 'object': server.parts.keys.last, 'password': 'trainer'},
    ]);
    expect(c.uploads, isEmpty);
    c.dispose();
    store.dispose();
  });

  test('a web address opens a unit or the trash, and follows the page', () async {
    final server = FakeManageServer();
    final store = await openStore();
    final api = ManageApi(AdminApi(store, server.client, base: Uri.parse('https://ai.test')));
    final places = <String>[];
    final c = ManageController(store, api)
      ..onPlaceChanged = (id, {required trash}) => places.add(trash ? 'sampah' : id!);
    await c.start(place: 'test1');
    expect(c.folder!.id, 'TEST1');
    c.openTrash();
    c.select(ServerFolder.unit(c.units.single));
    expect(places, ['sampah', 'TEST1']);
    final opened = ManageController(store, api);
    await opened.start(trash: true);
    expect(opened.showTrash, isTrue);
    c.dispose();
    opened.dispose();
    store.dispose();
  });

  test('APL: sheets go to a model folder, a unit takes only PDFs, into a subfolder', () async {
    final server = FakeManageServer();
    final store = await openStore();
    final api = ManageApi(AdminApi(store, server.client, base: Uri.parse('https://ai.test')));
    final messages = <String>[];
    final c = ManageController(store, api)..onMessage = messages.add;
    await c.start();

    // A unit: the sheet is left out, the PDF goes into the subfolder picked.
    expect(c.addSubfolder('Wiring Diagram'), isNull);
    expect(c.subfolders, ['Wiring Diagram']);
    await c.addFiles([MemoryFile('E5138 APL PC210.xlsx', Uint8List(3)), MemoryFile('Wiring.pdf', Uint8List(3))]);
    expect(messages.first, 'Unit hanya menerima file PDF');
    expect(server.jobs.last['actions'], [
      {'op': 'put', 'path': 'Wiring Diagram/Wiring.pdf', 'object': server.parts.keys.single},
    ]);

    // A new APL model in a new section: sheets only, an APL job.
    expect(c.addAplModel('pc210', 'support'), isNull);
    expect(c.folder!.address, 'apl/SUPPORT/PC210');
    expect(c.sections, contains('SUPPORT'));
    await c.addFiles([MemoryFile('E5138 APL PC210.xlsx', Uint8List(3))]);
    final job = server.jobs.last;
    expect([job['unit'], job['section'], job['apl']], ['PC210', 'SUPPORT', true]);
    expect(server.parts.keys.last, endsWith('.xlsx'));
    expect(job['actions'], [
      {'op': 'put', 'path': 'E5138 APL PC210.xlsx', 'object': server.parts.keys.last},
    ]);

    // Its build shows on the model, not on a unit of the same name.
    c.builds = [
      BuildStatus.fromJson({'job': 'j', 'unit': 'PC210', 'apl': true, 'state': 'building'}),
    ];
    expect(c.latestOf(c.folder!)?.job, 'j');
    expect(c.latestOf(const ServerFolder('PC210', 'SUPPORT', 'EXCAVATOR')), isNull);
    expect(BuildStep.building.label(apl: true), 'Membaca Excel');

    // A unit in a new section and kelompok (Folder baru).
    expect(c.addUnit('GS-500', 'support', 'genset'), isNull);
    expect([c.folder!.section, c.folder!.kelompok], ['SUPPORT', 'GENSET']);
    c.dispose();
    store.dispose();
  });

  testWidgets('the page: tree, files, a failed build and the trash', (tester) async {
    final server = FakeManageServer()
      ..builds = [
        {
          'job': '20261221090000-abcdef',
          'unit': 'TEST1',
          'by': 'Anas',
          'summary': 'Upload SM PC1250.pdf',
          'state': 'failed',
          'step': 'verifying',
          'message': 'SM PC1250.pdf rusak atau bukan PDF',
          'updated_at': '2026-12-21T02:00:00Z',
        },
      ]
      ..trash.add({
        'key': 'trash/2026-12-20/units/TEST1/old.pdf',
        'size': 2000000,
        'date': '2026-12-20',
        'unit': 'TEST1',
        'path': 'old.pdf',
      });
    late AppStore store;
    await tester.runAsync(() async => store = await openStore());
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ManageApi(AdminApi(store, server.client, base: Uri.parse('https://ai.test')));
    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(dark: false),
          home: ManageScreen(api: api),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
    }

    await settle();
    expect(find.text('SUSUNAN SERVER'), findsOneWidget);
    expect(find.text('OMM Test Unit.pdf'), findsOneWidget);
    expect(find.text('Gagal'), findsOneWidget);
    expect(find.text('SM PC1250.pdf rusak atau bukan PDF'), findsOneWidget);
    expect(find.text('Tempat sampah (1)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('manage-retry')));
    await settle();
    expect(server.jobs.single, {'retry': '20261221090000-abcdef'});

    await tester.tap(find.byKey(const Key('manage-delete-OMM_Test_Unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('manage-delete-ok')));
    await settle();
    expect(server.jobs, hasLength(1)); // only the retry: the last file stays
    expect(find.textContaining('File terakhir'), findsOneWidget);

    await tester.tap(find.byKey(const Key('manage-trash')));
    await settle();
    expect(find.text('old.pdf'), findsOneWidget);
    await tester.tap(find.text('Pulihkan'));
    await settle();
    expect(server.restored, ['trash/2026-12-20/units/TEST1/old.pdf']);

    await tester.tap(find.byKey(const Key('manage-new-unit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('manage-new-name')), 'PC300-8');
    await tester.tap(find.byKey(const Key('manage-new-create')));
    await settle();
    expect(find.text('PC300-8'), findsWidgets);
    expect(find.text('Belum ada file'), findsOneWidget);

    // APL baru names the model Cari will be limited to.
    await tester.ensureVisible(find.byKey(const Key('manage-new-apl')));
    await tester.tap(find.byKey(const Key('manage-new-apl')));
    await tester.pumpAndSettle();
    expect(find.text('Cari PN dari APL ini hanya di manual model ini'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('manage-new-model')), 'D85E-SS-2A');
    await tester.pump();
    expect(find.text('Cari PN dari APL ini hanya di manual D85'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async => store.dispose());
  });
}
