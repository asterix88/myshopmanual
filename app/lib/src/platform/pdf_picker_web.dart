import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'picked_pdf.dart';

export 'picked_pdf.dart';

class _WebPdf implements PickedPdf {
  _WebPdf(this._file);

  final web.File _file;

  @override
  String get name => _file.name;

  @override
  int get size => _file.size;

  @override
  Future<Uint8List> read(int start, int end) async =>
      (await _file.slice(start, end).arrayBuffer().toDart).toDart.asUint8List();
}

bool _isPdf(web.File f) => f.name.toLowerCase().endsWith('.pdf');

List<PickedPdf> _pdfs(web.FileList? list) => [
      for (var i = 0; i < (list?.length ?? 0); i++)
        if (_isPdf(list!.item(i)!)) _WebPdf(list.item(i)!),
    ];

/// The browser's file dialog; empty when it is closed without a choice.
Future<List<PickedPdf>> pickPdfs({bool multiple = true}) {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.pdf,application/pdf'
    ..multiple = multiple;
  final picked = Completer<List<PickedPdf>>();
  input.onchange = ((web.Event _) => picked.complete(_pdfs(input.files))).toJS;
  input.oncancel = ((web.Event _) => picked.complete(const [])).toJS;
  input.click();
  return picked.future;
}

/// Files dragged onto the page: [onDragging] while they are over it,
/// [onDrop] with the PDFs among them. Returns the function that stops
/// watching.
VoidCallback watchPdfDrops({
  required ValueChanged<bool> onDragging,
  required ValueChanged<List<PickedPdf>> onDrop,
}) {
  // dragenter/dragleave fire for every element crossed; count them.
  var depth = 0;
  final enter = ((web.DragEvent e) {
    e.preventDefault();
    if (depth++ == 0) onDragging(true);
  }).toJS;
  final leave = ((web.DragEvent e) {
    if (--depth == 0) onDragging(false);
  }).toJS;
  // Without preventDefault on dragover the browser opens the PDF instead.
  final over = ((web.DragEvent e) => e.preventDefault()).toJS;
  final drop = ((web.DragEvent e) {
    e.preventDefault();
    depth = 0;
    onDragging(false);
    final files = _pdfs(e.dataTransfer?.files);
    if (files.isNotEmpty) onDrop(files);
  }).toJS;
  final events = {'dragenter': enter, 'dragleave': leave, 'dragover': over, 'drop': drop};
  events.forEach((type, listener) => web.window.addEventListener(type, listener));
  return () => events.forEach((type, listener) => web.window.removeEventListener(type, listener));
}
