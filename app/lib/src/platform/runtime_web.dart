import 'dart:async';
import 'dart:js_interop';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:sqlite3/wasm.dart';
import 'package:web/web.dart' as web;

import '../pdf_ready.dart';
import 'io_web.dart';

late final WasmSqlite3 _sqlite;

/// Loads the saved files and SQLite (web/sqlite3.wasm).
Future<void> initPlatform() async {
  // SQLite downloads while the saved files load. From the site's root
  // (<base href>), whatever page address the browser opened.
  final sqlite = WasmSqlite3.loadFromUrl(Uri.parse(web.document.baseURI).resolve('sqlite3.wasm'));
  await WebFs.init();
  _sqlite = await sqlite;
  _sqlite.registerVirtualFileSystem(_WebFsVfs(), makeDefault: true);
}

/// The app's folder in the browser's storage.
Future<Directory> appDataDirectory() async => Directory('/mymanual');

/// Opens a search index; it must be in memory ([runInBackground] and
/// [runOverIndexes] load it).
CommonDatabase openIndex(String path) => _sqlite.open(path, mode: OpenMode.readOnly);

/// Runs [run] after loading the indexes it opens ([files]).
Future<R> runInBackground<R>(FutureOr<R> Function() run, {List<String> files = const []}) async {
  for (final f in files) {
    await WebFs.load(f, keep: true);
  }
  try {
    return await run();
  } finally {
    files.forEach(WebFs.unload);
  }
}

/// Indexes loaded at once: a browser tab has less memory than the phone has
/// storage, so a search over every manual goes in groups.
const _groupBytes = 96 * 1024 * 1024;

Future<R> runOverIndexes<R>(
  Map<String, String> indexes,
  R Function(Map<String, String> indexes) run,
  R Function(List<R> parts) merge,
) async {
  final results = <R>[];
  final entries = indexes.entries.toList();
  var i = 0;
  while (i < entries.length || results.isEmpty) {
    final group = <String, String>{};
    var bytes = 0;
    while (i < entries.length && (group.isEmpty || bytes + _size(entries[i].value) <= _groupBytes)) {
      bytes += _size(entries[i].value);
      group[entries[i].key] = entries[i].value;
      i++;
    }
    for (final path in group.values.toList()) {
      try {
        await WebFs.load(path, keep: true);
      } on FileSystemException {
        group.removeWhere((_, v) => v == path);
      }
    }
    try {
      results.add(run(group));
    } finally {
      group.values.forEach(WebFs.unload);
    }
    // Let the page draw between groups.
    await Future<void>.delayed(Duration.zero);
    if (entries.isEmpty) break;
  }
  return results.length == 1 ? results.single : merge(results);
}

int _size(String path) => WebFs.exists(path) ? WebFs.size(path) : 0;

/// SQLite's file access, reading the indexes held by [WebFs] (read only).
final class _WebFsVfs extends BaseVirtualFileSystem {
  _WebFsVfs() : super(name: 'mymanual-webfs');

  @override
  int xAccess(String path, int flags) => WebFs.peek(path) == null ? 0 : 1;

  @override
  void xDelete(String path, int syncDir) {}

  @override
  String xFullPathName(String path) => path;

  @override
  XOpenResult xOpen(Sqlite3Filename path, int flags) {
    final bytes = path.path == null ? null : WebFs.peek(path.path!);
    if (bytes == null) throw const VfsException(14); // SQLITE_CANTOPEN
    return (outFlags: 0, file: _ReadOnlyFile(bytes));
  }

  @override
  void xSleep(Duration duration) {}
}

class _ReadOnlyFile extends BaseVfsFile {
  _ReadOnlyFile(this._bytes);
  final Uint8List _bytes;

  @override
  int readInto(Uint8List buffer, int offset) {
    if (offset >= _bytes.length) return 0;
    final n = (_bytes.length - offset) < buffer.length ? _bytes.length - offset : buffer.length;
    buffer.setRange(0, n, _bytes, offset);
    return n;
  }

  @override
  int xCheckReservedLock() => 0;
  @override
  void xClose() {}
  @override
  int xFileSize() => _bytes.length;
  @override
  void xLock(int mode) {}
  @override
  void xSync(int flags) {}
  @override
  void xTruncate(int size) => throw const VfsException(8); // SQLITE_READONLY
  @override
  void xUnlock(int mode) {}
  @override
  void xWrite(Uint8List buffer, int fileOffset) => throw const VfsException(8);
}

/// A picture saved in the browser's files.
Image imageFile(
  File file, {
  BoxFit? fit,
  int? cacheWidth,
  int? cacheHeight,
  bool gaplessPlayback = false,
  ImageFrameBuilder? frameBuilder,
  ImageErrorWidgetBuilder? errorBuilder,
}) =>
    Image(
      image: ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, _WebFileImage(file.path, WebFs.modified(file.path))),
      fit: fit,
      gaplessPlayback: gaplessPlayback,
      frameBuilder: frameBuilder,
      errorBuilder: errorBuilder,
    );

@immutable
class _WebFileImage extends ImageProvider<_WebFileImage> {
  const _WebFileImage(this.path, this.modified);
  final String path;
  final DateTime modified;

  @override
  Future<_WebFileImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_WebFileImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await WebFs.load(path);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is _WebFileImage && other.path == path && other.modified == modified;

  @override
  int get hashCode => Object.hash(path, modified);
}

/// A PDF saved in the browser's files, for PdfViewer.
PdfDocumentRef localPdf(String path) =>
    PdfDocumentRefByLoader((_) => openLocalPdf(path), key: PdfDocumentRefKey(path));

/// Opens a PDF saved in the browser's files.
Future<PdfDocument> openLocalPdf(String path) async {
  await pdfReady;
  return PdfDocument.openData(await WebFs.load(path), sourceName: path);
}

/// The sha256 of a file, as hex, by the browser's own code (fast, and the
/// page keeps drawing meanwhile).
Future<String> fileSha256(String path) async {
  final bytes = await WebFs.load(path);
  final digest = await web.window.crypto.subtle.digest('SHA-256'.toJS, bytes.toJS).toDart;
  return [for (final b in (digest as JSArrayBuffer).toDart.asUint8List()) b.toRadixString(16).padLeft(2, '0')].join();
}
