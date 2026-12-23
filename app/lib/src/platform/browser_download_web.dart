import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'io_web.dart';

/// Fetches [url] with [headers] (the session) and hands it to the browser as
/// a download named [fileName]. The pieces stay on the browser's side, so a
/// large manual never passes through the app's memory. [onProgress] gets
/// the bytes received so far.
Future<void> saveToBrowser(
  Uri url, {
  required Map<String, String> headers,
  required String fileName,
  void Function(int received)? onProgress,
}) async {
  final requestHeaders = web.Headers();
  for (final MapEntry(:key, :value) in headers.entries) {
    requestHeaders.set(key, value);
  }
  final response = await web.window.fetch(url.toString().toJS, web.RequestInit(headers: requestHeaders)).toDart;
  if (!response.ok) throw HttpException('HTTP ${response.status}');

  final reader = response.body!.getReader() as web.ReadableStreamDefaultReader;
  final pieces = <JSAny>[];
  var received = 0;
  while (true) {
    final read = await reader.read().toDart;
    if (read.done) break;
    final piece = read.value!;
    pieces.add(piece);
    received += (piece as JSObject).getProperty<JSNumber>('length'.toJS).toDartInt;
    onProgress?.call(received);
  }

  final blob = web.Blob(pieces.toJS, web.BlobPropertyBag(type: 'application/pdf'));
  final link = web.URL.createObjectURL(blob);
  (web.HTMLAnchorElement()
        ..href = link
        ..download = fileName)
      .click();
  // The browser has started saving by then; the copy can go.
  Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(link));
}
