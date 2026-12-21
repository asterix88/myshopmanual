/// Picking PDFs from the computer for Kelola manual: a file dialog and
/// files dragged onto the page. Only the web page has it; the phone app
/// does not upload manuals.
library;

export 'pdf_picker_native.dart' if (dart.library.js_interop) 'pdf_picker_web.dart';
