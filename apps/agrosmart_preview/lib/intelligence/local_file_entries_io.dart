import 'dart:io';

class LocalFileEntry {
  final String name, path;
  final bool directory;
  const LocalFileEntry(this.name, this.path, this.directory);
}

Future<String> localFileRoot() async {
  if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    throw UnsupportedError('Files unavailable');
  }
  final home =
      Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
  if (home == null ||
      home.isEmpty ||
      home.startsWith('\\\\') ||
      home.startsWith('//')) {
    throw StateError('Home unavailable');
  }
  return Directory(home).resolveSymbolicLinks();
}

Future<List<LocalFileEntry>> localFileEntries(
  String root,
  String path,
  Set<String> extensions,
  bool Function() current,
) async {
  final sep = Platform.pathSeparator,
      canonical = await Directory(path).resolveSymbolicLinks();
  if (!current() ||
      canonical != path ||
      !(path == root || path.startsWith('$root$sep'))) {
    throw StateError('Directory unavailable');
  }
  final result = <LocalFileEntry>[];
  var scanned = 0;
  await for (final entity in Directory(path).list(followLinks: false)) {
    if (!current() || ++scanned > 5000) throw StateError('Directory too large');
    final name = entity.path.split(sep).last;
    if (name.startsWith('.') || entity is Link) continue;
    if (entity is Directory) {
      result.add(LocalFileEntry(name, entity.path, true));
    } else if (entity is File &&
        extensions.contains(name.toLowerCase().split('.').last)) {
      result.add(LocalFileEntry(name, entity.path, false));
    }
  }
  result.sort(
    (a, b) => a.directory != b.directory
        ? (a.directory ? -1 : 1)
        : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
  );
  if (!current()) throw StateError('Session ended');
  return result;
}
