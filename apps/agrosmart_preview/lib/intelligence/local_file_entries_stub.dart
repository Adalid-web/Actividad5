class LocalFileEntry {
  final String name, path;
  final bool directory;
  const LocalFileEntry(this.name, this.path, this.directory);
}

Future<String> localFileRoot() async =>
    throw UnsupportedError('Files unavailable');
Future<List<LocalFileEntry>> localFileEntries(
  String root,
  String path,
  Set<String> extensions,
  bool Function() current,
) async => throw UnsupportedError('Files unavailable');
