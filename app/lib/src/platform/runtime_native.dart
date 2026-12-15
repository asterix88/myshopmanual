import 'dart:async';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart' as native;

import 'io.dart';

/// Nothing to prepare on Android.
Future<void> initPlatform() async {}

/// The app's private folder.
Future<Directory> appDataDirectory() => getApplicationSupportDirectory();

/// Opens a manual's search index (.sqlite) for reading.
CommonDatabase openIndex(String path) => native.sqlite3.open(path, mode: OpenMode.readOnly);

/// Runs [run] on another isolate so the screen stays smooth. [files] are
/// the indexes it opens (only the web version needs to know them).
Future<R> runInBackground<R>(FutureOr<R> Function() run, {List<String> files = const []}) => Isolate.run(run);

/// Runs [run] over the search indexes {fileKey: path} on another isolate.
/// On the web the indexes may be split into groups, each run on its own,
/// and [merge] joins the groups' results.
Future<R> runOverIndexes<R>(
  Map<String, String> indexes,
  R Function(Map<String, String> indexes) run,
  R Function(List<R> parts) merge,
) =>
    Isolate.run(() => run(indexes));

/// A picture saved in the app's files (Image.file on Android).
Image imageFile(
  File file, {
  BoxFit? fit,
  int? cacheWidth,
  int? cacheHeight,
  bool gaplessPlayback = false,
  ImageFrameBuilder? frameBuilder,
  ImageErrorWidgetBuilder? errorBuilder,
}) =>
    Image.file(
      file,
      fit: fit,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      gaplessPlayback: gaplessPlayback,
      frameBuilder: frameBuilder,
      errorBuilder: errorBuilder,
    );

/// A PDF saved in the app's files, for PdfViewer.
PdfDocumentRef localPdf(String path) => PdfDocumentRefFile(path);

/// Opens a PDF saved in the app's files.
Future<PdfDocument> openLocalPdf(String path) => PdfDocument.openFile(path);

/// The sha256 of a file, as hex, worked out on another isolate.
Future<String> fileSha256(String path) =>
    Isolate.run(() async => (await sha256.bind(File(path).openRead()).first).toString());
