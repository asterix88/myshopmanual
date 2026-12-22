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
