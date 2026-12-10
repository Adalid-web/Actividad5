import 'dart:typed_data';

bool get desktopWorkerSupported => false;

class LocalComputeWorker {
  Future<Map<String, Object?>> predict(
    Map<String, Object?> request, {
    required bool Function() current,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Map<String, Object?>> mapTile(
    String path,
    int z,
    int x,
    int y, {
    required bool Function() current,
  }) async => throw UnsupportedError('Local map unavailable');
  Future<Map<String, Object?>> replay(
    Map<String, Object?> request, {
    required bool Function() current,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<bool> visionAvailable({required bool Function() current}) async =>
      false;
  Future<Map<String, Object?>> vision(
    Uint8List image, {
    required bool Function() current,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<(String, Uint8List)> verifiedAttachment(
    String path,
    String expected, {
    required bool Function() current,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Map<String, Object?>> previewVerifiedBytes(
    Uint8List bytes,
    String format, {
    required bool Function() current,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Map<String, Object?>> selectVerifiedPdf(
    Uint8List bytes,
    int page,
    int index,
    String digest, {
    required bool Function() current,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Map<String, Object?>> previewAttachment(
    String path, {
    required bool Function() current,
    bool ocr = false,
    String profile = 'light',
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Map<String, Object?>> visualProbe(
    Map<String, Object?> request, {
    required bool Function() current,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Map<String, Object?>> visualChat(
    Map<String, Object?> request, {
    required bool Function() current,
    required Future<void> Function(String) progress,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Map<String, Object?>> selectPdf(
    String path,
    int page,
    int index,
    String digest, {
    required bool Function() current,
    String profile = 'light',
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Uint8List> loadPdfPhoto(
    String path,
    int page,
    int index,
    String digest, {
    required bool Function() current,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Uint8List> loadPlantFile(
    String path, {
    required bool Function() current,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Map<String, Object?>> extractFile(
    String path, {
    required bool Function() current,
    bool ocr = false,
  }) async => throw UnsupportedError('Local worker unavailable');
  Future<Map<String, Object?>> rag(
    Map<String, Object?> request, {
    required bool Function() current,
    required Future<void> Function(String) progress,
  }) async => throw UnsupportedError('Local worker unavailable');
  void cancel() {}
}
