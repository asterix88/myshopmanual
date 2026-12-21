import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'platform/io.dart';
import 'platform/runtime.dart';

/// The commit this app was built from (set by the APK workflow as
/// branch@commit), so a report says which test build it came from. Only
/// the commit is shown; the branch name means nothing to the reader.
const buildId = String.fromEnvironment('BUILD_ID');
final buildCommit = buildId.split('@').last;

/// The version (major.minor from pubspec.yaml, then the APK workflow's run
/// number, e.g. "1.1.215") and that run number, both set by the workflow;
/// empty in local builds.
const appVersion = String.fromEnvironment('APP_VERSION');
const buildNumber = String.fromEnvironment('BUILD_NUMBER');

/// The version as people see it: "1.1.215". Older builds kept the run
/// number apart ("1.0.0 (57)").
String get appVersionText => appVersion.isEmpty
    ? ''
    : buildNumber.isEmpty || appVersion.endsWith('.$buildNumber')
        ? appVersion
        : '$appVersion ($buildNumber)';

/// "Versi 1.1.215", shown under the login screen.
String get versionLabel => appVersion.isEmpty ? 'Versi lokal' : 'Versi $appVersionText';

/// A small log of what the app was doing, kept on the phone so a force close
/// can be explained afterwards (menu ⋮ > Laporan masalah). Each line is
/// written straight to disk, so the last steps before a crash survive it.
class Diagnostics {
  Diagnostics._();

  static File? _file;

  /// Also told about every error the app did not handle (the automatic
  /// error reports listen here).
  static void Function(String message, String stack)? onError;
  static const _channel = MethodChannel('mymanual/diagnostics');
  static const _maxBytes = 64 * 1024;

  /// Starts the log and catches errors the app did not handle.
  static Future<void> start({Directory? dir}) async {
    dir ??= await appDataDirectory();
    final file = File('${dir.path}/diagnostics.log');
    try {
      // Keep the newest half when the log grows too big.
      if (file.existsSync() && file.lengthSync() > _maxBytes) {
        final text = file.readAsStringSync();
        file.writeAsStringSync(text.substring(text.length - _maxBytes ~/ 2));
      }
    } on FileSystemException {
      // A log that can't be trimmed is still worth appending to.
    }
    _file = file;
    log('app started');
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      log('ERROR ${details.exceptionAsString()}\n${details.stack ?? ''}');
      onError?.call(details.exceptionAsString(), '${details.stack ?? ''}');
      previous?.call(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      log('ERROR $error\n$stack');
      onError?.call('$error', '$stack');
      return false;
    };
  }

  /// Adds one line, with the time, to the log.
  static void log(String message) {
    final file = _file;
    if (file == null) return;
    final now = DateTime.now().toIso8601String().substring(0, 19);
    try {
      file.writeAsStringSync('$now $message\n', mode: FileMode.append, flush: true);
    } on FileSystemException {
      // Logging must never break the app.
    }
  }

  /// Why Android closed the app the last few times, newest first (Android
  /// 11 and newer; empty elsewhere): time, reason, description.
  static Future<List<Map<Object?, Object?>>> exits() async {
    try {
      return (await _channel.invokeListMethod<Map<Object?, Object?>>('exits')) ?? const [];
    } on Object {
      return const [];
    }
  }

  /// The last [count] lines of the log, the steps before a problem.
  static String tail([int count = 40]) {
    try {
      final lines = _file?.readAsLinesSync() ?? const <String>[];
      return lines.skip(lines.length > count ? lines.length - count : 0).join('\n');
    } on FileSystemException {
      return '';
    }
  }

  /// The phone's RAM and why Android last closed the app.
  static Future<String> _phoneInfo() async {
    final out = StringBuffer();
    try {
      final memory = (await _channel.invokeMapMethod<String, Object?>('memory')) ?? const {};
      out.writeln('RAM HP: ${memory['totalMb']} MB, tersedia ${memory['availMb']} MB, '
          'batas aplikasi ${memory['memoryClassMb']} MB');
      final exits = (await _channel.invokeListMethod<Map<Object?, Object?>>('exits')) ?? const [];
      out.writeln('\nBerhenti terakhir (terbaru dulu):');
      for (final e in exits) {
        final time = DateTime.fromMillisecondsSinceEpoch(e['time'] as int).toIso8601String().substring(0, 19);
        final pssMb = ((e['pssKb'] as int? ?? 0) / 1024).round();
        out.writeln('- $time ${e['reason']} (memori $pssMb MB) ${e['description'] ?? ''}');
      }
      if (exits.isEmpty) out.writeln('- (tidak tersedia di Android ini)');
    } on Object catch (e) {
      out.writeln('Info sistem tidak tersedia: $e');
    }
    return out.toString();
  }

  /// Everything known about recent problems, as text to copy and send.
  static Future<String> report() async {
    final out = StringBuffer();
    out.writeln('Versi: ${appVersion.isEmpty ? 'lokal' : appVersionText}${buildCommit.isEmpty ? '' : ' ($buildCommit)'}');
    // RAM and Android's exit reasons come from the phone; a browser has neither.
    out.write(kIsWeb ? 'Perangkat: browser (versi web)\n' : await _phoneInfo());
    out.writeln('\nCatatan aplikasi:');
    try {
      final lines = (_file?.readAsLinesSync() ?? const <String>[]);
      out.write(lines.skip(lines.length > 120 ? lines.length - 120 : 0).join('\n'));
    } on FileSystemException {
      out.write('(kosong)');
    }
    return out.toString();
  }

  @visibleForTesting
  static void reset() => _file = null;
}
