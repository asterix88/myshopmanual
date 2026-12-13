part of '../store.dart';

/// First-page previews of the manuals, shown on the unit page.
extension AppStoreThumbs on AppStore {
  /// Where a file's preview is kept; the version is in the name.
  String thumbPath(RemoteFile thumb) => p.join(_root.path, 'thumbs', '${thumb.sha256.substring(0, 12)}.jpg');

  /// The file's preview if it is on the phone.
  String? readyThumbPath(ManualFile file) {
    final thumb = file.thumb;
    if (thumb == null) return null;
    final path = thumbPath(thumb);
    return File(path).existsSync() ? path : null;
  }

  /// Fetches every missing preview (about 10 KB each) and deletes old ones.
  /// Stops at the first failure (offline) and tries again on the next refresh.
  Future<void> fetchThumbs() async {
    if (_fetchingThumbs) return;
    _fetchingThumbs = true;
    try {
      for (final file in catalog.files) {
        final thumb = file.thumb;
        if (thumb == null || readyThumbPath(file) != null) continue;
        final target = thumbPath(thumb);
        try {
          await _fetch(thumb, target, DownloadProgress(thumb.size));
        } on Exception catch (e) {
          debugPrint('thumb ${file.key} failed: $e');
          return;
        }
        await File('$target.part').rename(target);
        await _deleteIfExists(File('$target.part.sha'));
        _changed();
      }
      final keep = {
        for (final f in catalog.files)
          if (f.thumb case final t?) thumbPath(t),
      };
      final dir = Directory(p.join(_root.path, 'thumbs'));
      if (await dir.exists()) {
        await for (final entry in dir.list()) {
          if (entry is File && entry.path.endsWith('.jpg') && !keep.contains(entry.path)) await entry.delete();
        }
      }
    } finally {
      _fetchingThumbs = false;
    }
  }
}
