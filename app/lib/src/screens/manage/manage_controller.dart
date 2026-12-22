import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth.dart';
import '../../manage_api.dart';
import '../../models.dart';
import '../../platform/picked_file.dart';
import '../../store.dart';

/// A file on its way to the server, shown as a card with a progress bar.
class UploadTask {
  UploadTask(this.folder, this.file, this.path);

  /// Where it goes: its card shows only on that folder's page.
  final ServerFolder folder;
  final PickedFile file;

  /// Where it goes in the folder.
  final String path;
  double progress = 0;
  bool cancelled = false;
  String? error;

  /// A PDF locked with a password waits for it (typed on its card) before
  /// it is sent; the server opens it with [password] to build the index.
  bool locked = false;
  String? password;

  bool get waitsForPassword => locked && password == null;
}

/// A row of the file table: a unit's manual or an APL model's sheet.
class FolderFile {
  const FolderFile({
    required this.id,
    required this.path,
    required this.detail,
    required this.size,
    this.updatedAt,
    this.locked = false,
  });

  FolderFile.manual(ManualFile f)
    : this(
        id: f.id,
        path: f.sourcePath,
        detail: '${f.locked ? 'Password · ' : ''}${f.pages} halaman',
        size: f.pdf.size,
        updatedAt: f.updatedAt,
        locked: f.locked,
      );

  FolderFile.sheet(AplEntry e)
    : this(
        id: e.id,
        path: e.file.isEmpty ? '${e.title}.xlsx' : e.file,
        detail: '${e.parts} part number',
        size: e.size,
        updatedAt: e.updatedAt,
      );

  final String id;

  /// Where it is in the folder ("Diagram/Wiring.pdf").
  final String path;

  /// Pages of a manual, part numbers of a sheet.
  final String detail;

  /// 0 when not known (sheets listed before sizes were).
  final int size;
  final DateTime? updatedAt;

  /// A manual locked with a password (ManualFile.locked).
  final bool locked;

  String get name => path.split('/').last;

  /// The subfolder it is in, '' at the top.
  String get subfolder => path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
}

/// What Kelola manual shows and does: the folder picked in the tree (a
/// unit or an APL model), its uploads, the server's builds and the trash.
/// Changes become jobs ([ManageApi.createJob]); the build runs on GitHub,
/// so the builds are asked again every few seconds while one runs.
class ManageController extends ChangeNotifier {
  ManageController(this.store, this.api, {this.now = DateTime.now});

  final AppStore store;
  final ManageApi api;
  final DateTime Function() now;

  /// Notices for the page to show (a failed request, a started build).
  void Function(String message)? onMessage;

  ServerFolder? folder;
  bool showTrash = false;
  List<BuildStatus> builds = const [];
  List<TrashItem> trash = const [];
  final List<UploadTask> uploads = [];

  /// Where new uploads of the picked unit go: '' for the unit folder
  /// itself, or a subfolder ("Wiring Diagram").
  String subfolder = '';

  /// The unit's spek-hapus.txt; null while it loads.
  String? spekHapus;

  /// Units and APL models made here that have no file on the server yet.
  final List<Unit> _newUnits = [];
  final List<ServerFolder> _newModels = [];

  /// Subfolders made here that have no file yet, by unit.
  final Map<String, Set<String>> _newSubfolders = {};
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

  /// The APL model folders on the server and the new ones, A-Z.
  List<ServerFolder> get aplModels =>
      {for (final e in store.catalog.apl) ServerFolder.apl(e.section, e.model), ..._newModels}.toList()
        ..sort((a, b) => a.id.compareTo(b.id));

  /// Every folder the tree shows.
  Iterable<ServerFolder> get folders => [...units.map(ServerFolder.unit), ...aplModels];

  /// The sections that have a folder, A-Z.
  List<String> get sections => {for (final f in folders) f.section}.toList()..sort();

  /// The latest build of [f], if any of the server's last builds is.
  BuildStatus? latestOf(ServerFolder f) => builds.where(f.builtBy).firstOrNull;

  List<BuildStatus> historyOf(ServerFolder f) => builds.where(f.builtBy).toList();

  /// The files of the picked folder as the app has them now.
  List<FolderFile> get files {
    final f = folder;
    if (f == null) return const [];
    final list = f.apl
        ? [
            for (final e in store.catalog.apl)
              if (e.section == f.section && e.model == f.id) FolderFile.sheet(e),
          ]
        : [...?store.catalog.units.where((u) => u.id == f.id).firstOrNull?.files.map(FolderFile.manual)];
    return list..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
  }

  /// The subfolders of the picked unit, A-Z ('' not included).
  List<String> get subfolders {
    final f = folder;
    if (f == null || f.apl) return const [];
    return {
      for (final file in files)
        if (file.subfolder.isNotEmpty) file.subfolder,
      ...?_newSubfolders[f.id],
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  /// Told when the page shows another folder or the trash, so the web
  /// address can follow (/admin/kelola-manual/PC210-10M0, .../apl/TRACK/PC210,
  /// .../sampah); [place] is [ServerFolder.address].
  void Function(String? place, {required bool trash})? onPlaceChanged;

  /// Opens on the folder at [place] (see [ServerFolder.address]) or the
  /// trash, as a web address asked; otherwise on the first unit.
  Future<void> start({String? place, bool trash = false}) async {
    folder = (place == null ? null : ServerFolder.at(place, folders)) ?? folders.firstOrNull;
    showTrash = trash;
    await Future.wait([_loadBuilds(), _loadTrash(), _loadSpekHapus()]);
  }

  void select(ServerFolder f) {
    folder = f;
    subfolder = '';
    showTrash = false;
    spekHapus = null;
    _changed();
    onPlaceChanged?.call(f.address, trash: false);
    _loadSpekHapus();
  }

  void openTrash() {
    showTrash = true;
    _changed();
    onPlaceChanged?.call(null, trash: true);
    _loadTrash();
  }

  /// Same rule as the server (ai-worker/src/manage-rules.ts UNIT_NAME).
  static final _name = RegExp(r'^[A-Za-z0-9][\w .&()+-]{0,59}$');
  static const _nameRule = 'Gunakan huruf, angka, spasi, atau . - & ( ) +';

  /// Adds a unit that exists only here until its first upload is built,
  /// in [section] / [kelompok] (new ones too). Returns a message when a
  /// name cannot be used.
  String? addUnit(String name, String section, String kelompok) {
    final id = name.trim();
    final (sec, kel) = (section.trim().toUpperCase(), kelompok.trim().toUpperCase());
    if (!_name.hasMatch(id) || !_name.hasMatch(sec) || !_name.hasMatch(kel)) return _nameRule;
    if (units.any((u) => u.id.toLowerCase() == id.toLowerCase())) return 'Unit $id sudah ada';
    final created = Unit(id: id, name: id, kind: '', files: const [], section: sec, kelompok: kel);
    _newUnits.add(created);
    select(ServerFolder.unit(created));
    return null;
  }

  /// Adds an APL model folder (PC210) in [section], kept here until its
  /// first sheet is built.
  String? addAplModel(String name, String section) {
    final model = ServerFolder.apl(section.trim().toUpperCase(), name.trim().toUpperCase());
    if (!_name.hasMatch(model.id) || !_name.hasMatch(model.section)) return _nameRule;
    if (aplModels.contains(model)) return 'APL ${model.id} sudah ada';
    _newModels.add(model);
    select(model);
    return null;
  }

  /// Adds a subfolder to the picked unit and sends the next uploads there.
  String? addSubfolder(String name) {
    final path = name.trim().replaceAll('\\', '/');
    final parts = path.split('/');
    if (parts.any((p) => !_name.hasMatch(p.trim()))) return _nameRule;
    _newSubfolders.putIfAbsent(folder!.id, () => {}).add(path);
    subfolder = path;
    _changed();
    return null;
  }

  void pickSubfolder(String path) {
    subfolder = path;
    _changed();
  }

  // --- changes -----------------------------------------------------------------

  /// New files for the picked folder, under their names (a file with the
  /// same name is replaced): PDFs into the unit's [subfolder], sheets into
  /// the APL model. Files of the other kind are left out, with a notice.
  Future<void> addFiles(List<PickedFile> picked) {
    final target = folder!;
    final taken = picked.where((f) => FileKind.of(f.name) == target.kind).toList();
    if (taken.length < picked.length) {
      onMessage?.call(target.apl ? 'APL hanya menerima file Excel (.xlsx)' : 'Unit hanya menerima file PDF');
    }
    final into = target.apl || subfolder.isEmpty ? '' : '$subfolder/';
    return _start([for (final f in taken) UploadTask(target, f, '$into${f.name}')]);
  }

  /// Ganti: [file] puts a new version in place of [old].
  Future<void> replace(FolderFile old, PickedFile file) => _start([UploadTask(folder!, file, old.path)]);

  /// Sends the picked files; a locked PDF waits on its card for [unlock].
  Future<void> _start(List<UploadTask> tasks) async {
    for (final task in tasks) {
      task.locked = FileKind.of(task.file.name) == FileKind.pdf && await isLockedPdf(task.file);
    }
    uploads.addAll(tasks.where((t) => t.locked));
    _changed();
    await _uploadAndBuild(tasks.where((t) => !t.locked).toList());
  }

  /// The password of a locked PDF was typed: it is sent now.
  Future<void> unlock(UploadTask task, String password) {
    task.password = password;
    return _uploadAndBuild([task]);
  }

  /// The uploads of the picked folder.
  List<UploadTask> get folderUploads => [
    for (final t in uploads)
      if (t.folder == folder) t,
  ];

  /// True while a change is being sent: the page's buttons wait.
  bool sending = false;

  Future<void> delete(FolderFile file) async {
    // The build refuses a unit left without manuals (server_build.py).
    if (!folder!.apl && files.length == 1) {
      onMessage?.call('File terakhir tidak bisa dihapus, gunakan Ganti');
      return;
    }
    await _run([DeleteFile(file.path)], '${file.name} dipindah ke Tempat sampah');
  }

  Future<void> saveSpekHapus(String text) async {
    if (await _run([SaveSettings(text)], 'Pengaturan disimpan')) {
      spekHapus = text;
      _changed();
    }
  }

  Future<void> rebuild() => _run(const [], 'Bangun ulang dimulai');

  Future<void> retry() async {
    final failed = latestOf(folder!);
    if (failed == null) return;
    await _guard(() async {
      await api.retry(failed.job);
      await _loadBuilds();
    });
  }

  Future<void> restore(TrashItem item) => _guard(() async {
    await api.restore(item);
    onMessage?.call('${item.name} dipulihkan ke ${item.place}');
    await Future.wait([_loadBuilds(), _loadTrash()]);
  });

  void cancel(UploadTask task) {
    task.cancelled = true;
    uploads.remove(task);
    _changed();
  }

  void dismiss(UploadTask task) {
    uploads.remove(task);
    _changed();
  }

  /// Uploads [tasks] (all for one folder) one after another into one job,
  /// then builds the folder with the files that arrived.
  Future<void> _uploadAndBuild(List<UploadTask> tasks) async {
    if (tasks.isEmpty) return;
    uploads.addAll(tasks.where((t) => !uploads.contains(t)));
    _changed();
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
            _changed();
          },
        );
        job = done.job;
        puts.add(PutFile(task.path, done.key, password: task.password));
        uploads.remove(task);
      } on UploadCancelled {
        continue;
      } on AuthException catch (e) {
        task.error = e.message;
      } catch (_) {
        // The browser could not read the file (moved or deleted meanwhile).
        task.error = 'File tidak terbaca';
      }
      _changed();
    }
    if (job != null && puts.isNotEmpty) {
      final count = puts.length == 1 ? (puts.single as PutFile).path.split('/').last : '${puts.length} file';
      await _run(puts, '$count terupload', into: tasks.first.folder, job: job);
    }
  }

  /// Sends [actions] for [into] (the picked folder) as one job; false
  /// when the server did not take it.
  Future<bool> _run(List<JobAction> actions, String done, {ServerFolder? into, String? job}) {
    final target = into ?? folder!;
    return _guard(() async {
      final started = await api.createJob(job ?? ManageApi.newJobId(now()), target, actions);
      onMessage?.call(started ? done : 'Build tertunda');
      await _loadBuilds();
    });
  }

  /// Runs [action] with [sending] on; false when the server refused it
  /// (the message is shown).
  Future<bool> _guard(Future<void> Function() action) async {
    sending = true;
    _changed();
    try {
      await action();
      return true;
    } on AuthException catch (e) {
      onMessage?.call(e.message);
      return false;
    } finally {
      sending = false;
      _changed();
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // --- reading the server -----------------------------------------------------

  Future<void> _loadBuilds() async {
    final before = {for (final b in builds) b.job: b};
    try {
      builds = await api.status();
    } on AuthException {
      _schedule(); // the last list stays; the next poll tries again
      return;
    }
    // A build that has just finished changed the catalog: show its files.
    final finished = builds.where((b) => b.done && (before[b.job]?.running ?? false));
    if (finished.isNotEmpty) await store.refresh();
    _schedule();
    _changed();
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
    _changed();
  }

  Future<void> _loadSpekHapus() async {
    final asked = folder;
    if (asked == null || asked.apl) return;
    try {
      final text = await api.spekHapus(asked.id);
      if (folder == asked) spekHapus = text;
    } on AuthException {
      if (folder == asked) spekHapus = '';
    }
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    super.dispose();
  }
}
