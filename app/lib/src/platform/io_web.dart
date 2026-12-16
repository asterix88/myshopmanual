/// The parts of `dart:io` the app uses, for the web version (see
/// `../io.dart`). A browser has no file system, so "files" live in
/// memory and are copied to the browser's IndexedDB, where they survive a
/// reload. Small files (settings, chat, catalog) stay in memory; large ones
/// (search indexes) are read back from IndexedDB when needed
/// ([WebFs.load]).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Files above this size are dropped from memory once saved.
const _keepInMemory = 512 * 1024;

class _Meta {
  _Meta(this.size, this.modified);
  int size;
  DateTime modified;
}

/// The store behind [File] and [Directory] on the web.
class WebFs {
  WebFs._();

  static final _meta = <String, _Meta>{};
  static final _data = <String, Uint8List>{};
  static final _dirs = <String>{'/'};
  static web.IDBDatabase? _db;
  static final _pending = <String, Timer>{};

  static String _norm(String path) {
    var s = path.replaceAll(RegExp('/+'), '/');
    if (s.length > 1 && s.endsWith('/')) s = s.substring(0, s.length - 1);
    return s;
  }

  /// Opens IndexedDB and loads the list of saved files and the small ones.
  /// Without IndexedDB (private window) files only last until the tab closes.
  static Future<void> init() async {
    try {
      final request = web.window.indexedDB.open('mymanual-fs', 1);
      request.onupgradeneeded = ((web.Event _) {
        final db = request.result! as web.IDBDatabase;
        if (!db.objectStoreNames.contains('meta')) db.createObjectStore('meta');
        if (!db.objectStoreNames.contains('data')) db.createObjectStore('data');
      }).toJS;
      final db = _db = await _done<web.IDBDatabase>(request);
      final tx = db.transaction(['meta', 'data'].map((s) => s.toJS).toList().toJS, 'readonly');
      final metaStore = tx.objectStore('meta');
      final keys = (await _done<JSArray<JSAny?>>(metaStore.getAllKeys())).toDart;
      final values = (await _done<JSArray<JSAny?>>(metaStore.getAll())).toDart;
      for (var i = 0; i < keys.length; i++) {
        final path = (keys[i]! as JSString).toDart;
        final m = jsonDecode((values[i]! as JSString).toDart) as Map<String, dynamic>;
        _meta[path] = _Meta(m['size'] as int, DateTime.fromMillisecondsSinceEpoch(m['mtime'] as int));
      }
      final dataStore = db.transaction('data'.toJS, 'readonly').objectStore('data');
      for (final e in _meta.entries.toList()) {
        if (e.value.size > _keepInMemory) continue;
        final v = await _done<JSAny?>(dataStore.get(e.key.toJS));
        if (v == null) {
          _meta.remove(e.key);
        } else {
          _data[e.key] = (v as JSUint8Array).toDart;
        }
      }
    } on Object {
      _db = null;
    }
  }

  static Future<T> _done<T extends JSAny?>(web.IDBRequest request) {
    final c = Completer<T>();
    request.onsuccess = ((web.Event _) => c.complete(request.result as T)).toJS;
    request.onerror = ((web.Event _) => c.completeError(FileSystemException('IndexedDB: ${request.error?.message}'))).toJS;
    return c.future;
  }

  static bool exists(String path) => _meta.containsKey(_norm(path));

  static bool dirExists(String path) {
    final dir = _norm(path);
    if (_dirs.contains(dir)) return true;
    final prefix = '$dir/';
    return _meta.keys.any((k) => k.startsWith(prefix));
  }

  static void mkdir(String path) {
    var dir = _norm(path);
    while (dir.isNotEmpty && dir != '/' && _dirs.add(dir)) {
      dir = dir.substring(0, dir.lastIndexOf('/'));
      if (dir.isEmpty) dir = '/';
    }
  }

  static int size(String path) => _meta[_norm(path)]?.size ?? (throw FileSystemException('Tidak ada', path));

  /// The bytes if they are in memory (small files, or loaded with [load]).
  static Uint8List? peek(String path) => _data[_norm(path)];

  static Uint8List readSync(String path) {
    final key = _norm(path);
    final data = _data[key];
    if (data != null) return data;
    if (!_meta.containsKey(key)) throw FileSystemException('Tidak ada', path);
    throw FileSystemException('Belum dimuat', path);
  }

  /// The bytes of [path], read back from IndexedDB if needed. With [keep]
  /// they stay in memory until [unload].
  static Future<Uint8List> load(String path, {bool keep = false}) async {
    final key = _norm(path);
    final data = _data[key];
    if (data != null) return data;
    if (!_meta.containsKey(key) || _db == null) throw FileSystemException('Tidak ada', path);
    final v = await _done<JSAny?>(_db!.transaction('data'.toJS, 'readonly').objectStore('data').get(key.toJS));
    if (v == null) throw FileSystemException('Tidak ada', path);
    final bytes = (v as JSUint8Array).toDart;
    if (keep) _data[key] = bytes;
    return bytes;
  }

  /// Lets a large file loaded with [load] leave memory again.
  static void unload(String path) {
    final key = _norm(path);
    final m = _meta[key];
    if (m != null && m.size > _keepInMemory && !_pending.containsKey(key)) _data.remove(key);
  }

  static void write(String path, Uint8List bytes) {
    final key = _norm(path);
    final parent = key.substring(0, key.lastIndexOf('/'));
    if (parent.isNotEmpty) mkdir(parent);
    _data[key] = bytes;
    _meta[key] = _Meta(bytes.length, DateTime.now());
    _schedule(key);
  }

  static void append(String path, List<int> bytes) {
    final old = _data[_norm(path)];
    if (old == null || old.isEmpty) {
      write(path, bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
      return;
    }
    write(path, (BytesBuilder(copy: false)..add(old)..add(bytes)).takeBytes());
  }

  static void delete(String path) {
    final key = _norm(path);
    _data.remove(key);
    if (_meta.remove(key) == null) return;
    _pending.remove(key)?.cancel();
    final db = _db;
    if (db == null) return;
    final tx = db.transaction(['meta', 'data'].map((s) => s.toJS).toList().toJS, 'readwrite');
    tx.objectStore('meta').delete(key.toJS);
    tx.objectStore('data').delete(key.toJS);
  }

  static void deleteDir(String path) {
    final dir = _norm(path);
    final prefix = '$dir/';
    for (final k in _meta.keys.where((k) => k.startsWith(prefix)).toList()) {
      delete(k);
    }
    _dirs.removeWhere((d) => d == dir || d.startsWith(prefix));
  }

  static Future<void> rename(String from, String to) async {
    final bytes = await load(from);
    final modified = _meta[_norm(from)]!.modified;
    delete(from);
    write(to, bytes);
    _meta[_norm(to)]!.modified = modified;
  }

  static DateTime modified(String path) => _meta[_norm(path)]?.modified ?? DateTime.fromMillisecondsSinceEpoch(0);

  /// Files and folders directly in [dir] (or all below it).
  static List<String> children(String dir, {required bool recursive, required bool dirs}) {
    final base = _norm(dir);
    final prefix = base == '/' ? '/' : '$base/';
    final out = <String>{};
    for (final k in [..._meta.keys, if (dirs) ..._dirs]) {
      if (!k.startsWith(prefix) || k == base) continue;
      final rest = k.substring(prefix.length);
      final slash = rest.indexOf('/');
      if (recursive || slash < 0) {
        out.add(k);
      } else if (dirs) {
        out.add(prefix + rest.substring(0, slash));
      }
    }
    return out.toList();
  }

  /// Saves [key] to IndexedDB a moment later, so a burst of writes (a log
  /// growing line by line) is one save.
  static void _schedule(String key) {
    _pending[key]?.cancel();
    _pending[key] = Timer(const Duration(milliseconds: 300), () => _persist(key));
  }

  static Future<void> _persist(String key) async {
    _pending.remove(key);
    final db = _db;
    final data = _data[key];
    final meta = _meta[key];
    if (db == null || data == null || meta == null) return;
    try {
      final tx = db.transaction(['meta', 'data'].map((s) => s.toJS).toList().toJS, 'readwrite');
      tx.objectStore('data').put(data.toJS, key.toJS);
      tx.objectStore('meta').put(
            jsonEncode({'size': meta.size, 'mtime': meta.modified.millisecondsSinceEpoch}).toJS,
            key.toJS,
          );
      final c = Completer<void>();
      tx.oncomplete = ((web.Event _) => c.complete()).toJS;
      tx.onerror = ((web.Event _) => c.complete()).toJS;
      tx.onabort = ((web.Event _) => c.complete()).toJS;
      await c.future;
      if (meta.size > _keepInMemory && !_pending.containsKey(key)) _data.remove(key);
    } on Object {
      // Full storage: the file still works until the tab closes.
    }
  }

  /// Empties everything (logging out).
  static void clear() {
    for (final k in _meta.keys.toList()) {
      delete(k);
    }
    _dirs
      ..clear()
      ..add('/');
  }
}

class FileSystemException implements Exception {
  const FileSystemException([this.message = '', this.path = '', this.osError]);
  final String message;
  final String? path;
  final Object? osError;
  @override
  String toString() => 'FileSystemException: $message${path == null || path!.isEmpty ? '' : ', path = $path'}';
}

class HttpException implements Exception {
  const HttpException(this.message, {this.uri});
  final String message;
  final Uri? uri;
  @override
  String toString() => 'HttpException: $message';
}

class HandshakeException implements Exception {
  const HandshakeException([this.message = '']);
  final String message;
  @override
  String toString() => 'HandshakeException: $message';
}

class SocketException implements Exception {
  const SocketException(this.message);
  final String message;
  @override
  String toString() => 'SocketException: $message';
}

enum FileMode { read, write, append, writeOnly, writeOnlyAppend }

abstract final class Platform {
  static const isAndroid = false;
  static const isIOS = false;
  static const isLinux = false;
  static const isMacOS = false;
  static const isWindows = false;
  static const isFuchsia = false;
  static const operatingSystem = 'web';
  static String get localeName => web.window.navigator.language;
  static const environment = <String, String>{};
}

class FileStat {
  FileStat._(this.size, this.modified);
  final int size;
  final DateTime modified;
}

sealed class FileSystemEntity {
  FileSystemEntity(String path) : path = WebFs._norm(path);
  final String path;

  Directory get parent {
    final i = path.lastIndexOf('/');
    return Directory(i <= 0 ? '/' : path.substring(0, i));
  }

  Future<bool> exists();
  bool existsSync();
  Future<FileSystemEntity> delete({bool recursive = false});
  void deleteSync({bool recursive = false});
  Future<FileStat> stat();

  Uri get uri => Uri.file(path);

  @override
  String toString() => "${runtimeType.toString()}: '$path'";
}

class File extends FileSystemEntity {
  File(super.path);

  File get absolute => this;

  @override
  Future<bool> exists() async => existsSync();
  @override
  bool existsSync() => WebFs.exists(path);

  @override
  Future<File> delete({bool recursive = false}) async {
    deleteSync();
    return this;
  }

  @override
  void deleteSync({bool recursive = false}) {
    if (!WebFs.exists(path)) throw FileSystemException('Tidak ada', path);
    WebFs.delete(path);
  }

  @override
  Future<FileStat> stat() async => FileStat._(WebFs.exists(path) ? WebFs.size(path) : -1, WebFs.modified(path));

  Future<File> create({bool recursive = false, bool exclusive = false}) async {
    createSync(recursive: recursive);
    return this;
  }

  void createSync({bool recursive = false, bool exclusive = false}) {
    if (!WebFs.exists(path)) WebFs.write(path, Uint8List(0));
  }

  Future<int> length() async => WebFs.size(path);
  int lengthSync() => WebFs.size(path);
  Future<DateTime> lastModified() async => WebFs.modified(path);

  Future<Uint8List> readAsBytes() => WebFs.load(path);
  Uint8List readAsBytesSync() => WebFs.readSync(path);
  Future<String> readAsString({Encoding encoding = utf8}) async => encoding.decode(await readAsBytes());
  String readAsStringSync({Encoding encoding = utf8}) => encoding.decode(readAsBytesSync());
  List<String> readAsLinesSync({Encoding encoding = utf8}) => const LineSplitter().convert(readAsStringSync());
  Future<List<String>> readAsLines({Encoding encoding = utf8}) async => const LineSplitter().convert(await readAsString());

  Future<File> writeAsBytes(List<int> bytes, {FileMode mode = FileMode.write, bool flush = false}) async {
    writeAsBytesSync(bytes, mode: mode);
    return this;
  }

  void writeAsBytesSync(List<int> bytes, {FileMode mode = FileMode.write, bool flush = false}) {
    if (mode == FileMode.append || mode == FileMode.writeOnlyAppend) {
      WebFs.append(path, bytes);
    } else {
      WebFs.write(path, Uint8List.fromList(bytes));
    }
  }

  Future<File> writeAsString(String contents, {FileMode mode = FileMode.write, Encoding encoding = utf8, bool flush = false}) =>
      writeAsBytes(encoding.encode(contents), mode: mode);

  void writeAsStringSync(String contents, {FileMode mode = FileMode.write, Encoding encoding = utf8, bool flush = false}) =>
      writeAsBytesSync(encoding.encode(contents), mode: mode);

  Future<File> rename(String newPath) async {
    await WebFs.rename(path, newPath);
    return File(newPath);
  }

  File renameSync(String newPath) {
    final bytes = WebFs.readSync(path);
    WebFs.delete(path);
    WebFs.write(newPath, bytes);
    return File(newPath);
  }

  Future<File> copy(String newPath) async {
    WebFs.write(newPath, Uint8List.fromList(await readAsBytes()));
    return File(newPath);
  }

  IOSink openWrite({FileMode mode = FileMode.write, Encoding encoding = utf8}) {
    if (mode == FileMode.write || mode == FileMode.writeOnly) WebFs.write(path, Uint8List(0));
    return IOSink._(this, encoding);
  }

  Stream<List<int>> openRead([int? start, int? end]) async* {
    final bytes = await readAsBytes();
    yield bytes.sublist(start ?? 0, end ?? bytes.length);
  }
}

class Directory extends FileSystemEntity {
  Directory(super.path);

  Directory get absolute => this;

  static Directory get systemTemp => Directory('/tmp');

  @override
  Future<bool> exists() async => existsSync();
  @override
  bool existsSync() => WebFs.dirExists(path);

  Future<Directory> create({bool recursive = false}) async {
    createSync(recursive: recursive);
    return this;
  }

  void createSync({bool recursive = false}) => WebFs.mkdir(path);

  @override
  Future<Directory> delete({bool recursive = false}) async {
    deleteSync(recursive: recursive);
    return this;
  }

  @override
  void deleteSync({bool recursive = false}) => WebFs.deleteDir(path);

  @override
  Future<FileStat> stat() async => FileStat._(0, DateTime.now());

  Future<Directory> createTemp([String? prefix]) async {
    final dir = Directory('$path/${prefix ?? 'tmp'}${DateTime.now().microsecondsSinceEpoch}');
    dir.createSync();
    return dir;
  }

  Stream<FileSystemEntity> list({bool recursive = false, bool followLinks = true}) =>
      Stream.fromIterable(listSync(recursive: recursive));

  List<FileSystemEntity> listSync({bool recursive = false, bool followLinks = true}) => [
        for (final c in WebFs.children(path, recursive: recursive, dirs: true))
          if (WebFs.exists(c)) File(c) else Directory(c),
      ];
}

/// What [File.openWrite] returns: bytes are added to the file as they come.
class IOSink {
  IOSink._(this._file, this.encoding);
  final File _file;
  Encoding encoding;
  final _buffer = BytesBuilder(copy: false);

  void add(List<int> data) => _buffer.add(data);
  void write(Object? object) => add(encoding.encode('$object'));
  void writeln([Object? object = '']) => write('$object\n');

  Future<void> flush() async {
    if (_buffer.isEmpty) return;
    WebFs.append(_file.path, _buffer.takeBytes());
  }

  Future<void> close() => flush();
  Future<void> get done => Future.value();
}
