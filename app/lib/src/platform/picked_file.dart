import 'dart:typed_data';

/// A file chosen on the computer (a manual PDF or an APL sheet), read a
/// part at a time so a 300 MB Shop Manual never sits whole in the
/// browser's memory.
abstract class PickedFile {
  String get name;
  int get size;

  /// Bytes [start] up to [end] (not included).
  Future<Uint8List> read(int start, int end);
}

/// Whether [file] is a PDF locked with a password: its trailer names an
/// /Encrypt dictionary. The trailer sits at the end, or near the start in a
/// PDF saved for fast web view, so only those two parts are read.
Future<bool> isLockedPdf(PickedFile file) async {
  const part = 64 * 1024;
  final end = await file.read(file.size > part ? file.size - part : 0, file.size);
  final start = file.size > part ? await file.read(0, part) : Uint8List(0);
  return _contains(end, _encrypt) || _contains(start, _encrypt);
}

final _encrypt = '/Encrypt'.codeUnits;

bool _contains(Uint8List bytes, List<int> word) {
  outer:
  for (var i = 0; i + word.length <= bytes.length; i++) {
    for (var j = 0; j < word.length; j++) {
      if (bytes[i + j] != word[j]) continue outer;
    }
    return true;
  }
  return false;
}

/// The kinds of file Kelola manual takes.
enum FileKind {
  pdf('.pdf', '.pdf,application/pdf'),
  sheet('.xlsx', '.xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');

  const FileKind(this.extension, this.accept);

  final String extension;

  /// For the browser's file dialog.
  final String accept;

  /// The kind of [name], if Kelola manual takes it.
  static FileKind? of(String name) => values.where((k) => name.toLowerCase().endsWith(k.extension)).firstOrNull;
}

/// A file already in memory (tests).
class MemoryFile implements PickedFile {
  MemoryFile(this.name, this.bytes);

  @override
  final String name;
  final Uint8List bytes;

  @override
  int get size => bytes.length;

  @override
  Future<Uint8List> read(int start, int end) async => Uint8List.sublistView(bytes, start, end);
}
