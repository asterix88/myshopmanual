/// Saving a server file to the browser's Downloads folder (web only).
library;

export 'browser_download_stub.dart' if (dart.library.js_interop) 'browser_download_web.dart';
