import 'dart:math';

import 'admin_api.dart';
import 'models.dart';
import 'platform/picked_file.dart';

/// Kelola manual's requests (ai-worker/src/manage.ts): uploads go to the
/// server's inbox in parts, then a job asks the build (GitHub Actions,
/// tools/server_build.py) to put them in the app.
class ManageApi {
  ManageApi(this._api);

  final AdminApi _api;

  /// A request holds at most 100 MB, and R2 wants equal parts of 5 MB or
  /// more; 10 MB moves the progress bar often enough.
  static const partSize = 10 * 1024 * 1024;

  /// Uploads [file] into the inbox of [job] (a new job when null) and
  /// returns where it went. [cancelled] is asked between parts.
  Future<Upload> upload(
    PickedFile file, {
    String? job,
    void Function(double done)? onProgress,
    bool Function()? cancelled,
  }) async {
    final start = await _api.post('/admin/manual/upload/start', {'job': ?job, 'file': file.name});
    final key = start['key'] as String;
    final uploadId = start['upload_id'] as String;
    final parts = <Map<String, Object>>[];
    try {
      for (var at = 0, n = 1; at < file.size || n == 1; at += partSize, n++) {
        if (cancelled?.call() ?? false) throw UploadCancelled();
        final bytes = await file.read(at, min(at + partSize, file.size));
        final part = await _api.post(
          '/admin/manual/upload/part',
          bytes,
          query: {'key': key, 'upload_id': uploadId, 'n': '$n'},
          timeout: const Duration(minutes: 3),
        );
        parts.add({'n': n, 'etag': part['etag'] as String});
        onProgress?.call(min(1, (at + bytes.length) / max(1, file.size)));
      }
      await _api.post('/admin/manual/upload/done', {'key': key, 'upload_id': uploadId, 'parts': parts});
    } catch (_) {
      // Leaves nothing half-uploaded behind (inbox/ is also emptied after 7 days).
      await _api
          .post('/admin/manual/upload/abort', {'key': key, 'upload_id': uploadId})
          .catchError((_) => <String, dynamic>{});
      rethrow;
    }
    return Upload(start['job'] as String, key);
  }

  /// Asks the server to apply [actions] to [folder] and build it. False
  /// when the build could not be started now (the job waits for the next).
  Future<bool> createJob(String job, ServerFolder folder, List<JobAction> actions) async {
    final data = await _api.post('/admin/manual/job', {
      'job': job,
      'unit': folder.id,
      'section': folder.section,
      'kelompok': folder.kelompok,
      if (folder.apl) 'apl': true,
      'actions': [for (final a in actions) a.toJson()],
    });
    return data['started'] as bool? ?? false;
  }

  Future<void> retry(String job) => _api.post('/admin/manual/retry', {'job': job});

  /// The latest builds, newest first.
  Future<List<BuildStatus>> status() async {
    final data = await _api.post('/admin/manual/status', const <String, Object>{});
    return [for (final b in data['builds'] as List) BuildStatus.fromJson(b as Map<String, dynamic>)];
  }

  Future<List<TrashItem>> trash() async {
    final data = await _api.post('/admin/manual/trash', const <String, Object>{});
    return [for (final t in data['items'] as List) TrashItem.fromJson(t as Map<String, dynamic>)];
  }

  Future<void> restore(TrashItem item) => _api.post('/admin/manual/restore', {'key': item.key});

  /// The unit's spek-hapus.txt.
  Future<String> spekHapus(String unit) async =>
      (await _api.post('/admin/manual/settings', {'unit': unit}))['spek_hapus'] as String? ?? '';

  /// A job id that is new (an upload's job comes from the server).
  static String newJobId(DateTime now) {
    String two(int v) => v.toString().padLeft(2, '0');
    final u = now.toUtc();
    final stamp = '${u.year}${two(u.month)}${two(u.day)}${two(u.hour)}${two(u.minute)}${two(u.second)}';
    final rand = Random().nextInt(0x1000000).toRadixString(16).padLeft(6, '0');
    return '$stamp-$rand';
  }
}

class UploadCancelled implements Exception {}

/// A finished upload: the job it belongs to and its place in the inbox.
class Upload {
  const Upload(this.job, this.key);

  final String job;
  final String key;
}

/// A folder Kelola manual changes: a unit's manuals
/// (source/SECTION x/KELOMPOK/UNIT) or an APL model's Excel sheets
/// (source/SECTION x/APL/MODEL).
class ServerFolder {
  const ServerFolder(this.id, this.section, this.kelompok) : apl = false;

  ServerFolder.unit(Unit unit) : this(unit.id, unit.section, unit.kelompok);

  const ServerFolder.apl(this.section, this.id) : kelompok = '', apl = true;

  /// The unit (PC210-10M0) or the model (PC210).
  final String id;
  final String section;
  final String kelompok;
  final bool apl;

  /// Its part of the web address: PC210-10M0, apl/TRACK/PC210.
  String get address => apl ? 'apl/$section/$id' : id;

  /// The folder at [address] (any case) among [folders].
  static ServerFolder? at(String address, Iterable<ServerFolder> folders) =>
      folders.where((f) => f.address.toLowerCase() == address.toLowerCase()).firstOrNull;

  String get label => apl ? 'APL $id' : id;

  FileKind get kind => apl ? FileKind.sheet : FileKind.pdf;

  bool builtBy(BuildStatus build) => build.unit == id && build.apl == apl;

  @override
  bool operator ==(Object other) =>
      other is ServerFolder && other.apl == apl && other.id == id && other.section == section;

  @override
  int get hashCode => Object.hash(apl, id, section);
}

/// One change a job asks for, in the shape tools/server_build.py reads.
sealed class JobAction {
  const JobAction();

  Map<String, Object> toJson();
}

/// Puts an uploaded file at [path] in the folder (a new file, or one that
/// replaces the file there).
class PutFile extends JobAction {
  const PutFile(this.path, this.object, {this.password});

  final String path;
  final String object;

  /// Of a PDF locked by its author: the build opens it to make the search
  /// index, the app still asks for it (tools/server_build.py).
  final String? password;

  @override
  Map<String, Object> toJson() => {'op': 'put', 'path': path, 'object': object, 'password': ?password};
}

class DeleteFile extends JobAction {
  const DeleteFile(this.path);

  final String path;

  @override
  Map<String, Object> toJson() => {'op': 'delete', 'path': path};
}

/// Sembunyikan dari Standar (spek-hapus.txt).
class SaveSettings extends JobAction {
  const SaveSettings(this.spekHapus);

  final String spekHapus;

  @override
  Map<String, Object> toJson() => {'op': 'settings', 'spek_hapus': spekHapus};
}

/// The steps of a build, in order, as server_build.py names them.
enum BuildStep {
  queued('Upload ke server'),
  building('Membuat indeks, OCR dan spek'),
  verifying('Cek hasil'),
  publishing('Kirim ke aplikasi');

  const BuildStep(this._label);

  final String _label;

  /// What the step does for a unit's manuals, or for an APL model's sheets.
  String label({required bool apl}) => apl && this == building ? 'Membaca Excel' : _label;

  static BuildStep? of(String name) => values.where((s) => s.name == name).firstOrNull;
}

class BuildStatus {
  const BuildStatus({
    required this.job,
    required this.unit,
    this.apl = false,
    required this.by,
    required this.summary,
    required this.state,
    required this.step,
    required this.message,
    required this.updatedAt,
  });

  factory BuildStatus.fromJson(Map<String, dynamic> json) => BuildStatus(
    job: json['job'] as String,
    unit: json['unit'] as String? ?? '',
    apl: json['apl'] as bool? ?? false,
    by: json['by'] as String? ?? '',
    summary: json['summary'] as String? ?? '',
    state: json['state'] as String? ?? '',
    step: json['step'] as String? ?? '',
    message: json['message'] as String? ?? '',
    updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? '')?.toLocal(),
  );

  final String job;

  /// The unit, or the model of an [apl] job.
  final String unit;
  final bool apl;
  final String by;
  final String summary;

  /// queued, building, verifying, publishing, done or failed.
  final String state;

  /// For a failed build: the state it failed in.
  final String step;
  final String message;
  final DateTime? updatedAt;

  bool get done => state == 'done';
  bool get failed => state == 'failed';
  bool get running => !done && !failed;

  /// The step the build is at, or failed at; null once done.
  BuildStep? get current => done ? null : BuildStep.of(failed ? step : state) ?? BuildStep.queued;
}

/// A manual or APL sheet replaced or deleted, kept 30 days.
class TrashItem {
  const TrashItem({
    required this.key,
    required this.size,
    required this.date,
    required this.unit,
    required this.path,
    this.apl = false,
  });

  factory TrashItem.fromJson(Map<String, dynamic> json) => TrashItem(
    key: json['key'] as String,
    size: json['size'] as int? ?? 0,
    date: DateTime.tryParse(json['date'] as String? ?? ''),
    unit: json['unit'] as String? ?? '',
    path: json['path'] as String? ?? '',
    apl: json['apl'] as bool? ?? false,
  );

  static const keepDays = 30;

  final String key;
  final int size;

  /// The day it went in the trash (UTC).
  final DateTime? date;

  /// The unit, or the model of an [apl] sheet.
  final String unit;
  final bool apl;

  /// Where it was in the unit folder; empty when it cannot be put back.
  final String path;

  /// Where it goes back: "PC210-10M0", "APL PC210".
  String get place => apl ? 'APL $unit' : unit;

  String get name => (path.isEmpty ? key : path).split('/').last;

  /// Whole days left before the bucket deletes it.
  int daysLeft(DateTime now) => date == null ? keepDays : max(0, keepDays - now.toUtc().difference(date!).inDays);
}
