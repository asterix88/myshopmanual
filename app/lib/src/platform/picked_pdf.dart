import 'dart:typed_data';

/// A PDF chosen on the computer, read a part at a time so a 300 MB Shop
/// Manual never sits whole in the browser's memory.
abstract class PickedPdf {
  String get name;
  int get size;

  /// Bytes [start] up to [end] (not included).
  Future<Uint8List> read(int start, int end);
}

/// A PDF already in memory (tests).
class MemoryPdf implements PickedPdf {
  MemoryPdf(this.name, this.bytes);

  @override
  final String name;
  final Uint8List bytes;

  @override
  int get size => bytes.length;

  @override
  Future<Uint8List> read(int start, int end) async => Uint8List.sublistView(bytes, start, end);
}
