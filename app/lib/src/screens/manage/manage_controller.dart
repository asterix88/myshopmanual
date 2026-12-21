import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth.dart';
import '../../manage_api.dart';
import '../../models.dart';
import '../../platform/picked_pdf.dart';
import '../../store.dart';

/// A PDF on its way to the server, shown as a card with a progress bar.
class UploadTask {
  UploadTask(this.file, this.path);

  final PickedPdf file;

  /// Where it goes in the unit folder.
  final String path;
  double progress = 0;
  bool cancelled = false;
  String? error;
}

/// What Kelola manual shows and does: the unit picked in the tree, its
/// uploads, the server's builds and the trash. Changes become jobs
/// ([ManageApi.createJob]); the build runs on GitHub, so the builds are
/// asked again every few seconds while one runs.
class ManageController extends ChangeNotifier {
  ManageController(this.store, this.api, {this.now = DateTime.now});

  final AppStore store;
  final ManageApi api;
  final DateTime Function() now;

  /// Notices for the page to show (a failed request, a started build).
  void Function(String message)? onMessage;

  Unit? unit;
  bool showTrash = false;
  List<BuildStatus> builds = const [];
  List<TrashItem> trash = const [];
  final List<UploadTask> uploads = [];

  /// The unit's spek-hapus.txt; null while it loads.
  String? spekHapus;

  /// Units made with "Unit baru" that have no manual on the server yet.
  final List<Unit> _newUnits = [];
  Timer? _poll;
  bool _disposed = false;

  static const pollEvery = Duration(seconds: 5);

  /// The server's units and the new ones, A-Z.
  List<Unit> get units {
    final known = {for (final u in store.catalog.units) u.id.toLowerCase()};
    return [
      ...store.catalog.units,
      for (final u in _newUnits)
        if (!known.contains(u.id.toLowerCase())) u,
    ]..sort((a, b) => a.id.toLowerCase().compareTo(b.id.toLowerCase()));
  }

  /// The latest build of [unitId], if any of the server's last builds is.
  BuildStatus? latestOf(String unitId) => builds.where((b) => b.unit == unitId).firstOrNull;

  List<BuildStatus> historyOf(String unitId) => builds.where((b) => b.unit == unitId).toList();

  /// The files of the picked unit as the app has them now.
  List<ManualFile> get files {
    final current = store.catalog.units.where((u) => u.id == unit?.id).firstOrNull;
    return [...?current?.files]..sort((a, b) => a.sourcePath.toLowerCase().compareTo(b.sourcePath.toLowerCase()));
  }

  /// Told when the page shows another unit or the trash, so the web
  /// address can follow (/admin/kelola-manual/PC210-10M0, .../sampah).
  void Function(String? unitId, {required bool trash})? onPlaceChanged;

  /// Opens on [unitId] (any case) or the trash, as a web address asked;
  /// otherwise on the first unit.
  Future<void> start({String? unitId, bool trash = false}) async {
    final wanted = unitId?.toLowerCase();
    unit = units.where((u) => u.id.toLowerCase() == wanted).firstOrNull ?? units.firstOrNull;
    showTrash = trash;
    await Future.wait([_loadBuilds(), _loadTrash(), _loadSpekHapus()]);
  }

  void select(Unit u) {
    unit = u;
    showTrash = false;
    spekHapus = null;
    notifyListeners();
    onPlaceChanged?.call(u.id, trash: false);
    _loadSpekHapus();
  }

  void openTrash() {
    showTrash = true;
    notifyListeners();
    onPlaceChanged?.call(null, trash: true);
    _loadTrash();
  }

  /// Adds a unit that exists only here until its first upload is built.
  /// Returns a message when the name cannot be used.
  String? addUnit(String name, String section, String kelompok) {
    final id = name.trim();
    if (!RegExp(r'^[\w .&()+-]{1,60}$').hasMatch(id)) return 'Nama hanya huruf, angka, spasi dan . - & ( ) +';
    if (units.any((u) => u.id.toLowerCase() == id.toLowerCase())) return 'Unit $id sudah ada';
    final created = Unit(id: id, name: id, kind: '', files: const [], section: section, kelompok: kelompok);
    _newUnits.add(created);
    select(created);
    return null;
  }

  // --- changes -----------------------------------------------------------------

  /// New PDFs for the picked unit, into the unit folder under their names
  /// (a file with the same name is replaced).
  Future<void> addFiles(List<PickedPdf> picked) =>
      _uploadAndBuild([for (final f in picked) UploadTask(f, f.name)]);

  /// Ganti: [file] puts a new version in place of [old].
  Future<void> replace(ManualFile old, PickedPdf file) => _uploadAndBuild([UploadTask(file, old.sourcePath)]);

  Future<void> delete(ManualFile file) =>
      _run([DeleteFile(file.sourcePath)], '${file.sourcePath.split('/').last} masuk tempat sampah');

  Future<void> saveSpekHapus(String text) async {
    await _run([SaveSettings(text)], 'Pengaturan disimpan, unit dibangun ulang');
    spekHapus = text;
  }

  Future<void> rebuild() => _run(const [], 'Unit dibangun ulang');

  Future<void> retry() async {
    final failed = latestOf(unit!.id);
    if (failed == null) return;
    await _guard(() async {
      await api.retry(failed.job);
      await _loadBuilds();
    });
  }

  Future<void> restore(TrashItem item) => _guard(() async {
        await api.restore(item);
        onMessage?.call('${item.name} dipulihkan ke ${item.unit}');
        await Future.wait([_loadBuilds(), _loadTrash()]);
      });

  void cancel(UploadTask task) {
    task.cancelled = true;
    uploads.remove(task);
    notifyListeners();
  }

  void dismiss(UploadTask task) {
    uploads.remove(task);
    notifyListeners();
  }

  /// Uploads [tasks] one after another into one job, then builds the unit
  /// with the files that arrived.
  Future<void> _uploadAndBuild(List<UploadTask> tasks) async {
    final target = unit;
    if (target == null || tasks.isEmpty) return;
    uploads.addAll(tasks);
    notifyListeners();
    String? job;
    final puts = <JobAction>[];
    for (final task in tasks) {
      try {
        final done = await api.upload(
          task.file,
          job: job,
          cancelled: () => task.cancelled || _disposed,
          onProgress: (p) {
            task.progress = p;
            notifyListeners();
          },
        );
        job = done.job;
        puts.add(PutFile(task.path, done.key));
        uploads.remove(task);
      } on UploadCancelled {
        continue;
      } on AuthException catch (e) {
        task.error = e.message;
      }
      notifyListeners();
    }
    if (job != null && puts.isNotEmpty) {
      final count = puts.length == 1 ? (puts.single as PutFile).path.split('/').last : '${puts.length} file';
      await _run(puts, '$count terupload, unit sedang diproses', unitOf: target, job: job);
    }
  }

  /// Sends [actions] for [unitOf] (the picked unit) as one job.
  Future<void> _run(List<JobAction> actions, String done, {Unit? unitOf, String? job}) {
    final target = unitOf ?? unit!;
    return _guard(() async {
      final started = await api.createJob(
        job ?? ManageApi.newJobId(now()),
        UnitPlace(target.id, target.section, target.kelompok),
        actions,
      );
      onMessage?.call(started ? done : 'Tersimpan. Proses dimulai saat server siap');
      await _loadBuilds();
    });
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on AuthException catch (e) {
      onMessage?.call(e.message);
    }
  }

  // --- reading the server -----------------------------------------------------

  Future<void> _loadBuilds() async {
    final before = {for (final b in builds) b.job: b};
    try {
      builds = await api.status();
    } on AuthException {
      return; // the last list stays; the next poll tries again
    }
    // A build that has just finished changed the catalog: show its files.
    final finished = builds.where((b) => b.done && (before[b.job]?.running ?? false));
    if (finished.isNotEmpty) await store.refresh();
    _schedule();
    if (!_disposed) notifyListeners();
  }

  void _schedule() {
    _poll?.cancel();
    if (!_disposed && builds.any((b) => b.running)) _poll = Timer(pollEvery, _loadBuilds);
  }

  Future<void> _loadTrash() async {
    try {
      trash = await api.trash();
    } on AuthException catch (e) {
      onMessage?.call(e.message);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _loadSpekHapus() async {
    final asked = unit;
    if (asked == null) return;
    try {
      final text = await api.spekHapus(asked.id);
      if (unit == asked) spekHapus = text;
    } on AuthException {
      if (unit == asked) spekHapus = '';
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    super.dispose();
  }
}
