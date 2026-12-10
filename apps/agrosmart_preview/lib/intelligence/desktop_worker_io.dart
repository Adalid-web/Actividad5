import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart' show Sha256;
import '../build_capabilities.dart';

bool get desktopWorkerSupported =>
    desktopWorkerEnabled &&
    (Platform.isWindows || Platform.isLinux || Platform.isMacOS) &&
    RegExp(r'^[a-f0-9]{64}$').hasMatch(desktopWorkerManifestSha256);

/// Only a host-specific, reviewed onedir package next to the application executable.
/// No arbitrary command, argument, path, URL, shell or inherited environment.
class LocalComputeWorker {
  Process? _active;
  bool _busy = false;
  int _epoch = 0;
  void cancel() {
    _epoch++;
    _active?.kill(ProcessSignal.sigkill);
  }

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  Future<String> _hash(File f, bool Function() current) async {
    final sink = Sha256().newHashSink();
    await for (final bytes in f.openRead()) {
      if (!current()) throw StateError('Cancelled');
      sink.add(bytes);
    }
    sink.close();
    return _hex((await sink.hash()).bytes);
  }

  Future<Directory> _verify(bool Function() current) async {
    if (!desktopWorkerSupported || !current()) throw StateError('Unavailable');
    final base = File(Platform.resolvedExecutable).parent;
    final root = Directory(
      '${base.path}${Platform.pathSeparator}agrosmart_worker',
    );
    if (await FileSystemEntity.type(root.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw StateError('Worker unavailable');
    }
    final manifest = File(
      '${root.path}${Platform.pathSeparator}worker.manifest.json',
    );
    if (await FileSystemEntity.type(manifest.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await manifest.length() > 1024 * 1024 ||
        await _hash(manifest, current) != desktopWorkerManifestSha256) {
      throw StateError('Worker manifest');
    }
    final decoded = jsonDecode(await manifest.readAsString());
    if (decoded is! Map<String, dynamic> ||
        decoded.isEmpty ||
        decoded.length > 10000) {
      throw const FormatException();
    }
    final expected = <String>{};
    var total = 0;
    for (final e in decoded.entries) {
      final rel = e.key;
      if (!RegExp(r'^[A-Za-z0-9_. /()+-]+$').hasMatch(rel) ||
          rel.startsWith('/') ||
          rel.split('/').any((p) => p.isEmpty || p == '.' || p == '..') ||
          e.value is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(e.value as String)) {
        throw const FormatException();
      }
      if (!expected.add(rel)) throw const FormatException();
    }
    final prefix = '${root.path}${Platform.pathSeparator}';
    final actual = <String>{};
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (!current()) throw StateError('Cancelled');
      if (e is Link) throw StateError('Linked runtime');
      if (e is! File) continue;
      final rel = e.path
          .substring(prefix.length)
          .replaceAll(Platform.pathSeparator, '/');
      if (rel == 'worker.manifest.json') continue;
      if (!expected.contains(rel) || !actual.add(rel)) {
        throw StateError('Unlisted runtime file');
      }
      total += await e.length();
      if (total > 3 * 1024 * 1024 * 1024 ||
          await _hash(e, current) != decoded[rel]) {
        throw StateError('Runtime integrity');
      }
    }
    if (actual.length != expected.length) {
      throw StateError('Missing runtime file');
    }
    return root;
  }

  Future<Map<String, Object?>> predict(
    Map<String, Object?> request, {
    required bool Function() current,
  }) => _run(
    'predict',
    Uint8List.fromList(utf8.encode(jsonEncode(request))),
    current,
  );
  Future<Map<String, Object?>> mapTile(
    String path,
    int z,
    int x,
    int y, {
    required bool Function() current,
  }) => _run(
    'map-tile',
    Uint8List.fromList(
      utf8.encode(jsonEncode({'path': path, 'z': z, 'x': x, 'y': y})),
    ),
    current,
  );
  Future<Map<String, Object?>> replay(
    Map<String, Object?> request, {
    required bool Function() current,
  }) => _run(
    'replay',
    Uint8List.fromList(utf8.encode(jsonEncode(request))),
    current,
  );
  Future<bool> visionAvailable({required bool Function() current}) async {
    try {
      return (await _run(
            'vision-status',
            Uint8List.fromList(const [123, 125]),
            current,
          ))['status'] ==
          'reviewed_runtime_available';
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, Object?>> vision(
    Uint8List image, {
    required bool Function() current,
  }) => _run('vision', Uint8List.fromList(image), current);
  static const photoFormats = {
    'jpeg',
    'jpg',
    'png',
    'webp',
    'bmp',
    'tiff',
    'tif',
  };
  static const attachmentFormats = {
    'jpeg',
    'jpg',
    'png',
    'webp',
    'bmp',
    'tiff',
    'tif',
    'gif',
    'svg',
    'heic',
    'heif',
    'pdf',
    'docx',
    'txt',
    'csv',
    'xlsx',
    'json',
  };
  Future<Uint8List> _readLocal(
    String path,
    Set<String> formats,
    bool Function() current, {
    int max = 2 * 1024 * 1024,
  }) async {
    if (!desktopWorkerSupported ||
        !current() ||
        path.length > 1024 ||
        path.contains('\u0000') ||
        path.startsWith('\\\\') ||
        path.startsWith('//')) {
      throw const FormatException('File path');
    }
    final f = File(path);
    final extension = path.toLowerCase().split('.').last;
    if (!f.isAbsolute ||
        !formats.contains(extension) ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw const FormatException('File format');
    }
    final buffer = BytesBuilder(copy: true);
    try {
      await for (final chunk in f.openRead()) {
        if (!current() || buffer.length + chunk.length > max) {
          throw StateError('File size or cancellation');
        }
        buffer.add(chunk);
      }
      if (!current()) throw StateError('Cancelled');
      return buffer.takeBytes();
    } finally {
      final bytes = buffer.takeBytes();
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<Map<String, Object?>> previewAttachment(
    String path, {
    required bool Function() current,
    bool ocr = false,
    String profile = 'light',
  }) async {
    final ext = path.toLowerCase().split('.').last;
    if (ocr &&
        !const {
          'jpg',
          'jpeg',
          'png',
          'webp',
          'bmp',
          'tiff',
          'tif',
          'gif',
          'svg',
          'heic',
          'heif',
        }.contains(ext)) {
      throw const FormatException('OCR format');
    }
    if (!const {'light', 'balanced', 'advanced'}.contains(profile)) {
      throw const FormatException('Profile');
    }
    final large =
        !ocr &&
        profile != 'light' &&
        (photoFormats.contains(ext) ||
            const {'gif', 'heic', 'heif', 'pdf'}.contains(ext));
    final mode = ocr
        ? 'ocr-image-$ext'
        : large
        ? 'attachment-$profile-$ext'
        : 'attachment-$ext';
    final bytes = await _readLocal(
      path,
      attachmentFormats,
      current,
      max: _inputLimit(mode),
    );
    return _run(mode, bytes, current);
  }

  /// Reprocess the same immutable bytes before retention. The caller must
  /// match a previously approved preview SHA; no path is stored in SQLite.
  Future<(String, Uint8List)> verifiedAttachment(
    String path,
    String expected, {
    required bool Function() current,
  }) async {
    final ext = path.toLowerCase().split('.').last,
        raw = await _readLocal(path, attachmentFormats, current);
    try {
      if (_hex((await Sha256().hash(raw)).bytes) != expected || !current()) {
        throw StateError('Attachment changed');
      }
      final result = await _run(
        'attachment-$ext',
        Uint8List.fromList(raw),
        current,
      );
      final format = result['format'],
          normalized = switch (ext) {
            'jpg' => 'jpeg',
            'tif' => 'tiff',
            'heic' => 'heif',
            _ => ext,
          };
      if (!current() ||
          result['sha256'] != expected ||
          result['size'] != raw.length ||
          format != normalized ||
          !const {
            'sanitized',
            'preview',
            'extracted',
          }.contains(result['status'])) {
        throw const FormatException('Attachment validation');
      }
      return (normalized, raw);
    } catch (_) {
      raw.fillRange(0, raw.length, 0);
      rethrow;
    }
  }

  Future<Map<String, Object?>> previewVerifiedBytes(
    Uint8List bytes,
    String format, {
    required bool Function() current,
  }) async {
    if (!attachmentFormats.contains(format) || !current()) {
      throw const FormatException('Private attachment');
    }
    return _run('attachment-$format', Uint8List.fromList(bytes), current);
  }

  Future<Map<String, Object?>> selectVerifiedPdf(
    Uint8List bytes,
    int page,
    int index,
    String digest, {
    required bool Function() current,
  }) async {
    if (page < 1 ||
        page > 50 ||
        index < 0 ||
        index > 100 ||
        bytes.length > 2 * 1024 * 1024 ||
        _hex((await Sha256().hash(bytes)).bytes) != digest ||
        !current()) {
      throw const FormatException('PDF selection');
    }
    final payload = Uint8List(bytes.length + 8);
    ByteData.sublistView(payload)
      ..setUint32(0, page)
      ..setUint32(4, index);
    payload.setRange(8, payload.length, bytes);
    final result = await _run(
      index == 0 ? 'pdf-page' : 'pdf-image',
      payload,
      current,
    );
    if (result['sha256'] != digest ||
        result['page'] != page ||
        (index > 0 && result['index'] != index) ||
        !current()) {
      throw StateError('Selection changed');
    }
    return result;
  }

  Uint8List _jpeg(Map<String, Object?> result) {
    if (result['status'] != 'sanitized' ||
        result['jpeg'] is! String ||
        (result['jpeg'] as String).length > 1400000) {
      throw const FormatException('Image');
    }
    final data = base64Decode(result['jpeg'] as String);
    if (data.length < 4 ||
        data.length > 1024 * 1024 ||
        data[0] != 255 ||
        data[1] != 216) {
      data.fillRange(0, data.length, 0);
      throw const FormatException('Image');
    }
    return data;
  }

  Future<Uint8List> loadPlantFile(
    String path, {
    required bool Function() current,
  }) async {
    final ext = path.toLowerCase().split('.').last;
    final raw = await _readLocal(path, photoFormats, current);
    final result = await _run('attachment-$ext', raw, current);
    if (!current() || result['plant_candidate'] != true) {
      throw const FormatException('Not a photograph');
    }
    return _jpeg(result);
  }

  Future<Map<String, Object?>> selectPdf(
    String path,
    int page,
    int index,
    String digest, {
    required bool Function() current,
    String profile = 'light',
  }) async {
    if (page < 1 ||
        page > 50 ||
        index < 0 ||
        index > 100 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        !const {'light', 'balanced', 'advanced'}.contains(profile)) {
      throw const FormatException('PDF selection');
    }
    final base = index == 0 ? 'pdf-page' : 'pdf-image',
        mode = profile == 'light' ? base : '$base-$profile';
    final raw = await _readLocal(
      path,
      {'pdf'},
      current,
      max: _inputLimit(mode) - 8,
    );
    try {
      if (_hex((await Sha256().hash(raw)).bytes) != digest || !current()) {
        throw StateError('File changed');
      }
      final payload = Uint8List(raw.length + 8);
      ByteData.sublistView(payload)
        ..setUint32(0, page)
        ..setUint32(4, index);
      payload.setRange(8, payload.length, raw);
      final result = await _run(mode, payload, current);
      if (result['sha256'] != digest ||
          result['page'] != page ||
          (index > 0 && result['index'] != index) ||
          !current()) {
        throw StateError('Selection changed');
      }
      return result;
    } finally {
      raw.fillRange(0, raw.length, 0);
    }
  }

  Future<Uint8List> loadPdfPhoto(
    String path,
    int page,
    int index,
    String digest, {
    required bool Function() current,
  }) async {
    final result = await selectPdf(path, page, index, digest, current: current);
    if (result['plant_candidate'] != true) {
      throw const FormatException('Not a photograph');
    }
    return _jpeg(result);
  }

  Future<Map<String, Object?>> extractFile(
    String path, {
    required bool Function() current,
    bool ocr = false,
  }) async {
    // The explicit file path is entered by the authenticated user, never by AI.
    if (!desktopWorkerSupported ||
        !current() ||
        path.length > 1024 ||
        path.contains('\u0000') ||
        path.startsWith('\\\\') ||
        path.startsWith('//')) {
      throw const FormatException('File path');
    }
    final f = File(path);
    final extension = path.toLowerCase().split('.').last;
    if (!f.isAbsolute ||
        !const ['pdf', 'docx', 'txt'].contains(extension) ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw const FormatException('File format');
    }
    final buffer = BytesBuilder(copy: true);
    try {
      await for (final chunk in f.openRead()) {
        if (!current() || buffer.length + chunk.length > 2 * 1024 * 1024) {
          throw StateError('File size or cancellation');
        }
        buffer.add(chunk);
      }
      if (ocr && extension != 'pdf') {
        throw const FormatException('OCR requires PDF');
      }
      final result = await _run(
        ocr ? 'document-ocr' : 'document',
        buffer.takeBytes(),
        current,
      );
      if (result['status'] != 'extracted' ||
          result['format'] != extension ||
          result['text'] is! String ||
          (result['text'] as String).length > 20000) {
        throw const FormatException('Extraction');
      }
      return result;
    } finally {
      final bytes = buffer.takeBytes();
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<Map<String, Object?>> rag(
    Map<String, Object?> request, {
    required bool Function() current,
    required Future<void> Function(String) progress,
  }) => _run(
    'rag',
    Uint8List.fromList(utf8.encode(jsonEncode(request))),
    current,
    progress: progress,
  );
  Future<Map<String, Object?>> visualProbe(
    Map<String, Object?> request, {
    required bool Function() current,
  }) => _run(
    'visual-status',
    Uint8List.fromList(utf8.encode(jsonEncode(request))),
    current,
  );
  Future<Map<String, Object?>> visualChat(
    Map<String, Object?> request, {
    required bool Function() current,
    required Future<void> Function(String) progress,
  }) => _run(
    'visual-chat',
    Uint8List.fromList(utf8.encode(jsonEncode(request))),
    current,
    progress: progress,
  );
  static int _inputLimit(String mode) {
    if (mode == 'pdf-image' || mode == 'pdf-page') return 2 * 1024 * 1024 + 8;
    if (mode.startsWith('pdf-image-') || mode.startsWith('pdf-page-')) {
      return (mode.endsWith('-balanced') ? 4 : 8) * 1024 * 1024 + 8;
    }
    if (mode.startsWith('attachment-balanced-')) {
      return (mode.endsWith('-pdf') ? 4 : 6) * 1024 * 1024;
    }
    if (mode.startsWith('attachment-advanced-')) {
      return (mode.endsWith('-pdf') ? 8 : 10) * 1024 * 1024;
    }
    return mode == 'predict' || mode == 'rag'
        ? 131072
        : mode == 'replay'
        ? 524288
        : 2 * 1024 * 1024;
  }

  Future<Map<String, Object?>> _run(
    String mode,
    Uint8List raw,
    bool Function() current, {
    Future<void> Function(String)? progress,
  }) async {
    if (_busy ||
        !desktopWorkerSupported ||
        !current() ||
        raw.isEmpty ||
        raw.length > _inputLimit(mode)) {
      raw.fillRange(0, raw.length, 0);
      throw StateError('Worker unavailable');
    }
    _busy = true;
    final epoch = ++_epoch;
    bool valid() => current() && epoch == _epoch;
    final clock = Stopwatch()..start();
    Timer? timer;
    Process? process;
    try {
      final root = await _verify(
        () => valid() && clock.elapsed < const Duration(seconds: 60),
      );
      if (!valid()) throw StateError('Cancelled');
      final exe =
          '${root.path}${Platform.pathSeparator}agrosmart_worker${Platform.isWindows ? '.exe' : ''}';
      final env = <String, String>{
        'OMP_NUM_THREADS': '1',
        'OPENBLAS_NUM_THREADS': '1',
        'MKL_NUM_THREADS': '1',
        'PYTHONDONTWRITEBYTECODE': '1',
        if (Platform.isWindows && Platform.environment['SystemRoot'] != null)
          'SystemRoot': Platform.environment['SystemRoot']!,
      };
      process = await Process.start(
        exe,
        [mode],
        workingDirectory: root.path,
        environment: env,
        includeParentEnvironment: false,
        runInShell: false,
      );
      _active = process;
      final p = process;
      timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!valid() || clock.elapsed > const Duration(seconds: 150)) {
          p.kill(ProcessSignal.sigkill);
        }
      });
      Future<List<int>> collect(Stream<List<int>> stream, int limit) async {
        final out = <int>[];
        await for (final chunk in stream) {
          if (!valid() || out.length + chunk.length > limit) {
            p.kill(ProcessSignal.sigkill);
            throw StateError('Worker output');
          }
          out.addAll(chunk);
        }
        return out;
      }

      // Attach output drains before writing. No output is logged or persisted.
      Future<Map<String, Object?>> readResult() async {
        if (mode != 'rag' && mode != 'visual-chat') {
          final answer = jsonDecode(
            utf8.decode(
              await collect(
                p.stdout,
                (mode == 'image-sanitize' ||
                        mode.startsWith('pdf-image') ||
                        mode.startsWith('attachment-'))
                    ? 1500000
                    : mode == 'predict'
                    ? 262144
                    : 131072,
              ),
            ),
          );
          if (answer is! Map<String, dynamic>) throw const FormatException();
          return Map<String, Object?>.from(answer);
        }
        var size = 0;
        String text = '';
        Map<String, Object?>? finalAnswer;
        final bounded = p.stdout.map((chunk) {
          size += chunk.length;
          if (size > 131072 || !valid()) throw StateError('Worker output');
          return chunk;
        });
        await for (final line
            in bounded
                .transform(utf8.decoder)
                .transform(const LineSplitter())) {
          if (!valid() || finalAnswer != null) {
            throw const FormatException('Stream');
          }
          final row = jsonDecode(line);
          if (row is! Map<String, dynamic>) {
            throw const FormatException('Stream');
          }
          if (row.length == 1 && row['delta'] is String) {
            text += row['delta'] as String;
            if (text.length > 6000) throw const FormatException('Stream');
            await progress!(text);
          } else {
            if (row['status'] !=
                    (mode == 'rag' ? 'synthesized' : 'visual_answer') ||
                row['text'] != text) {
              throw const FormatException('Incomplete');
            }
            finalAnswer = Map<String, Object?>.from(row);
          }
        }
        if (finalAnswer == null) throw const FormatException('Missing result');
        return finalAnswer;
      }

      final stdout = readResult(), stderr = collect(p.stderr, 65536);
      p.stdin.add(raw);
      await p.stdin.close();
      final results = await Future.wait<Object>([
        stdout,
        stderr,
        p.exitCode,
      ], eagerError: true).timeout(const Duration(seconds: 95));
      if (!valid() || results[2] != 0) throw StateError('Worker failed');
      return results[0] as Map<String, Object?>;
    } finally {
      timer?.cancel();
      process?.kill(ProcessSignal.sigkill);
      _active = null;
      _busy = false;
      raw.fillRange(0, raw.length, 0);
    }
  }
}
