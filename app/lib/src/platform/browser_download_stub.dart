/// Phones save manuals with PublicDownloads instead.
Future<void> saveToBrowser(
  Uri url, {
  required Map<String, String> headers,
  required String fileName,
  void Function(int received)? onProgress,
}) => throw UnsupportedError('Only in the web version');
