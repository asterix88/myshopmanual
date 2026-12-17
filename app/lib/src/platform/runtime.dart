/// What differs between the Android app and the web version: where files
/// live, how search indexes are opened, and how heavy work runs off the
/// screen's thread (an isolate on Android; on the web, where isolates are
/// not available, in small steps on the page itself).
library;

export 'runtime_native.dart' if (dart.library.js_interop) 'runtime_web.dart';
