import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/store.dart';

import 'store_test.dart' show fixtureCatalog, fixtureServer, fixtures;

Map<String, dynamic> catalogWithThumb() {
  final catalog = fixtureCatalog();
  final jpg = File('${fixtures.path}/units/TEST1/OMM_Test_Unit.jpg');
  final unit = (catalog['units'] as List).first as Map<String, dynamic>;
  final file = (unit['files'] as List).first as Map<String, dynamic>;
  file['thumb'] = {
    'path': 'units/TEST1/OMM_Test_Unit.jpg',
    'size': jpg.lengthSync(),
    'sha256': sha256.convert(jpg.readAsBytesSync()).toString(),
  };
  return catalog;
}

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('mymanual');
    AppStore.retryDelays = const [];
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('fetches first-page previews and deletes old ones', () async {
    final store = await AppStore.open(root: root, client: fixtureServer(catalog: catalogWithThumb()));
    await store.setServerUrl('https://example.test');
    final file = store.catalog.files.single;
    expect(file.thumb, isNotNull);
    expect(store.readyThumbPath(file), isNull);

    final stale = File('${root.path}/thumbs/000000000000.jpg')..createSync(recursive: true);
    await store.fetchThumbs();
    expect(store.readyThumbPath(file), isNotNull);
    expect(File(store.readyThumbPath(file)!).lengthSync(), file.thumb!.size);
    expect(stale.existsSync(), isFalse);
  });

  test('a catalog without previews keeps the icon', () async {
    final store = await AppStore.open(root: root, client: fixtureServer());
    await store.setServerUrl('https://example.test');
    final file = store.catalog.files.single;
    expect(file.thumb, isNull);
    expect(store.readyThumbPath(file), isNull);
    expect(file.toJson().containsKey('thumb'), isFalse);
  });
}
