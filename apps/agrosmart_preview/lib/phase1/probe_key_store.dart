import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

String randomProbeKey() {
  final random = Random.secure();
  return List.generate(
    32,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class ProbeKeyStore {
  static const _name = 'agrosmart.phase1.synthetic.key.v1';
  static const _nativeName = 'agrosmart.native.qa.synthetic.key.v1';
  static const _nativeIdentityName =
      'agrosmart.native.qa.synthetic.identity.key.v1';
  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: false,
    ),
  );

  Future<String> getOrCreate(
    File file, {
    bool nativeQa = false,
    bool identityFixture = false,
  }) async {
    if (identityFixture && !nativeQa) {
      throw StateError('Invalid synthetic namespace');
    }
    final name = nativeQa
        ? (identityFixture ? _nativeIdentityName : _nativeName)
        : _name;
    var key = await _storage.read(key: name);
    if (nativeQa && key != null && !await file.exists()) {
      throw StateError('Synthetic file missing; no implicit replacement');
    }
    if (key == null) {
      for (final path in [
        file.path,
        '${file.path}-journal',
        '${file.path}-wal',
        '${file.path}-shm',
      ]) {
        if (await File(path).exists()) {
          throw StateError('Key missing for existing database');
        }
      }
      key = randomProbeKey();
      await _storage.write(key: name, value: key);
    }
    final stored = await _storage.read(key: name);
    if (stored != key || !RegExp(r'^[0-9a-f]{64}$').hasMatch(key)) {
      throw StateError('Secure key unavailable');
    }
    return key;
  }
}
