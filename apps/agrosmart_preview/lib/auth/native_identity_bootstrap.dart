import 'dart:convert';
import 'package:cryptography/cryptography.dart' show Sha256;

/// Exact protected-store journal for first database creation only. Never
/// creates a replacement for a previously usable database. Caller owns the
/// exclusive database lock; read/write are the existing native secure store.
class NativeIdentityBootstrap {
  final Future<String?> Function(String) read;
  final Future<void> Function(String, String) write;
  final String keyName;
  NativeIdentityBootstrap(this.read, this.write, this.keyName);
  String get journalName => '$keyName.bootstrap.v1';
  static bool validKey(String? key) =>
      key != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(key);
  static String pending(String key) =>
      jsonEncode({'version': 1, 'pending': key});
  static Future<String> ready(String key) async => jsonEncode({
    'version': 1,
    'ready': (await Sha256().hash(
      utf8.encode('AgroSmart.native.identity.bootstrap.v1\n$key'),
    )).bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join(),
  });
  Future<void> _replace(String name, String? expected, String value) async {
    if (await read(name) != expected) {
      throw StateError('Protected state changed');
    }
    await write(name, value);
    if (await read(name) != value) {
      throw StateError('Protected state unavailable');
    }
  }

  Future<String> prepare({
    required bool exists,
    required bool otherArtifacts,
    required String Function() generate,
  }) async {
    final journal = await read(journalName);
    var key = await read(keyName);
    if (key != null && !validKey(key)) throw StateError('Key unavailable');
    if (journal == null) {
      // Existing legacy candidate: no missing-file recovery without a journal.
      if (key != null) {
        if (!exists) throw StateError('Identity file missing');
        return key;
      }
      if (exists || otherArtifacts) {
        throw StateError('Identity artifacts without key');
      }
      key = generate();
      if (!validKey(key)) throw StateError('Key unavailable');
      await _replace(journalName, null, pending(key));
      await _replace(keyName, null, key);
      return key;
    }
    if (key != null && journal == (await ready(key))) {
      if (!exists) throw StateError('Completed identity file missing');
      return key;
    }
    final raw = jsonDecode(journal);
    final proposed = raw is Map ? raw['pending'] : null;
    if (proposed is! String ||
        !validKey(proposed) ||
        journal != pending(proposed)) {
      throw StateError('Identity journal invalid');
    }
    if ((key != null && key != proposed) ||
        (key == null && (exists || otherArtifacts)) ||
        (!exists && otherArtifacts)) {
      throw StateError('Identity artifacts inconsistent');
    }
    if (key == null) await _replace(keyName, null, proposed);
    return proposed;
  }

  /// Invoke only after successful cipher/schema verification and checkpoint,
  /// before any service receives the opened DB or can create an account.
  Future<void> complete(String key) async {
    if (!validKey(key) || await read(keyName) != key) {
      throw StateError('Key unavailable');
    }
    final journal = await read(journalName), done = await ready(key);
    if (journal == done) return;
    if (journal != null && journal != pending(key)) {
      throw StateError('Identity journal mismatch');
    }
    await _replace(journalName, journal, done);
  }
}
