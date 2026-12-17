part of '../store.dart';

/// APL part lists from the server, kept on the phone so they open offline.
extension AppStoreApl on AppStore {
  /// Where an APL's sheet data is kept; the version is in the name.
  String aplPath(AplEntry entry) => p.join(_root.path, 'apl', '${entry.json!.sha256.substring(0, 12)}.json');

  bool aplReady(AplEntry entry) => entry.json != null && File(aplPath(entry)).existsSync();

  /// The APL's JSON text, downloaded first when it is not on the phone yet.
  Future<String> readApl(AplEntry entry) async {
    if (!aplReady(entry)) await _fetchApl(entry);
    return File(aplPath(entry)).readAsString();
  }

  Future<void> _fetchApl(AplEntry entry) async {
    final target = aplPath(entry);
    await _fetch(entry.json!, target, DownloadProgress(entry.json!.size));
    await File('$target.part').rename(target);
    await _deleteIfExists(File('$target.part.sha'));
  }

  /// Fetches every missing APL (tens of KB each) after the catalog is
  /// refreshed and deletes old versions. Stops at the first failure
  /// (offline) and tries again on the next refresh.
  Future<void> fetchApls() async {
    if (_fetchingApls) return;
    _fetchingApls = true;
    try {
      for (final entry in catalog.apl) {
        if (entry.json == null || aplReady(entry)) continue;
        try {
          await _fetchApl(entry);
        } on Exception catch (e) {
          debugPrint('apl ${entry.id} failed: $e');
          return;
        }
        _changed();
      }
      final keep = {
        for (final e in catalog.apl)
          if (e.json != null) aplPath(e),
      };
      final dir = Directory(p.join(_root.path, 'apl'));
      if (await dir.exists()) {
        await for (final entry in dir.list()) {
          if (entry is File && entry.path.endsWith('.json') && !keep.contains(entry.path)) await entry.delete();
        }
      }
    } finally {
      _fetchingApls = false;
      onAplsChanged?.call();
    }
  }
}
