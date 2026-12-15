/// `dart:io` on Android; on the web a stand-in that keeps files in the
/// browser (io_web.dart). Import this instead of `dart:io` in code the web
/// version also runs.
library;

export 'dart:io' if (dart.library.js_interop) 'io_web.dart';
