// Integration QA only. Never copied to the principal Android package.
import 'dart:io';
import 'dart:convert';
import 'credential_rotation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import '../phase1/encrypted_probe_database.dart';
import '../phase1/probe_key_store.dart';
import 'credential_recovery_protocol.dart';
import '../build_capabilities.dart';
import 'recovery_consumption.dart';

const bridge = MethodChannel('com.agrosmart.securitylab/v1');

class QaRecoveryStore implements RotationRecoveryRegistry {
  final sqlite.Database db;
  QaRecoveryStore._(this.db);
  static const _ddl =
      'CREATE TABLE registry(account_id TEXT PRIMARY KEY,revision TEXT NOT NULL,enrollment TEXT UNIQUE NOT NULL,verifier TEXT NOT NULL,tag TEXT NOT NULL,issued_at_ms INTEGER NOT NULL,mac TEXT NOT NULL,spent INTEGER NOT NULL CHECK(spent IN(0,1))) STRICT';
  static const _keyName = 'agrosmart.integrationqa.recovery.key.v1';
  static Future<QaRecoveryStore> open() async {
    if (!credentialEnabled || !Platform.isAndroid) {
      throw StateError('Credential recovery unavailable');
    }
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/qa_recovery_registry.db');
    const storage = FlutterSecureStorage(
      aOptions: AndroidOptions(
        resetOnError: false,
        migrateOnAlgorithmChange: false,
      ),
    );
    var key = await storage.read(key: _keyName);
    final exists = await file.exists();
    if (key == null && exists || key != null && !exists) {
      throw StateError('Registry state unavailable');
    }
    if (key == null) {
      for (final suffix in ['-journal', '-wal', '-shm']) {
        if (await File('${file.path}$suffix').exists()) {
          throw StateError('Orphan registry journal');
        }
      }
      key = randomProbeKey();
      await storage.write(key: _keyName, value: key);
    }
    if (await storage.read(key: _keyName) != key) {
      throw StateError('Registry key unavailable');
    }
    return openFile(file, key, create: !exists);
  }

  // Explicit file/key only for disposable integration test fixtures.
  static QaRecoveryStore openFile(
    File file,
    String key, {
    required bool create,
  }) {
    if (!credentialEnabled) throw StateError('Credential recovery unavailable');
    if (file.existsSync() == create) {
      throw StateError('Unexpected registry existence');
    }
    final raw = sqlite.sqlite3.open(file.path);
    try {
      configureCipher(raw, key);
      raw.select('SELECT count(*) FROM sqlite_master');
      raw.execute('PRAGMA journal_mode=DELETE');
      raw.execute('PRAGMA synchronous=FULL');
      raw.execute('PRAGMA temp_store=MEMORY');
      if (create) raw.execute(_ddl);
      final definition = raw.select(
        "SELECT sql FROM sqlite_master WHERE type='table' AND name='registry'",
      );
      if (definition.length != 1 ||
          definition.single['sql'] != _ddl ||
          raw.select('PRAGMA integrity_check').single.values.first != 'ok') {
        throw StateError('Registry integrity failed');
      }
      final handle = file.openSync();
      try {
        if (String.fromCharCodes(handle.readSync(16)) ==
            'SQLite format 3\u0000') {
          throw StateError('Unencrypted registry');
        }
      } finally {
        handle.closeSync();
      }
      return QaRecoveryStore._(raw);
    } catch (_) {
      raw.close();
      rethrow;
    }
  }

  void close() => db.close();
  Map<String, Object?>? row(String account) {
    final rows = db.select('SELECT * FROM registry WHERE account_id=?', [
      account,
    ]);
    return rows.isEmpty ? null : Map<String, Object?>.from(rows.single);
  }

  RecoveryBinding binding(Map<String, Object?> r) => RecoveryBinding(
    accountId: r['account_id'] as String,
    credentialRevision: r['revision'] as String,
    enrollmentId: r['enrollment'] as String,
    verifier: r['verifier'] as String,
  );
  String payload(Map<String, Object?> r) => jsonEncode([
    'AgroSmartLab.anchor.v1',
    r['account_id'],
    r['revision'],
    r['enrollment'],
    r['verifier'],
    r['tag'],
    r['issued_at_ms'],
  ]);
  Map<String, Object?> args(Map<String, Object?> r) => {
    'id': r['enrollment'],
    'payload': payload(r),
    'mac': r['mac'],
  };
  bool same(RecoveryBinding a, RecoveryBinding b) =>
      a.accountId == b.accountId &&
      a.credentialRevision == b.credentialRevision &&
      a.enrollmentId == b.enrollmentId &&
      a.verifier == b.verifier;
  @override
  Future<RecoveryEnrollment?> read(String accountId) async {
    final r = row(accountId);
    return r == null
        ? null
        : RecoveryEnrollment(
            binding(r),
            r['tag'] as String,
            r['issued_at_ms'] as int,
          );
  }

  @override
  Future<bool> replace(
    RecoveryEnrollment? previous,
    RecoveryEnrollment next,
  ) async {
    final b = next.binding;
    final old = row(b.accountId);
    if ((old == null) != (previous == null) ||
        (old != null && !same(binding(old), previous!.binding))) {
      return false;
    }
    if (old != null) {
      // If still usable, irreversibly retire the previous alias first. If it
      // is already absent, the prior binding cannot be used; never recreate it.
      final current = await bridge.invokeMethod<bool>('anchorCheck', args(old));
      if (current == true) {
        if (await bridge.invokeMethod<bool>('anchorConsume', args(old)) !=
            true) {
          return false;
        }
      } else if (await bridge.invokeMethod<bool>('anchorAbsent', args(old)) !=
          true) {
        return false; // existing key but changed metadata: fail closed
      }
    }
    final r = <String, Object?>{
      'account_id': b.accountId,
      'revision': b.credentialRevision,
      'enrollment': b.enrollmentId,
      'verifier': b.verifier,
      'tag': next.credentialTag,
      'issued_at_ms': next.issuedAtMs,
      'spent': 0,
    };
    final mac = await bridge.invokeMethod<String>('anchorCreate', {
      'id': b.enrollmentId,
      'payload': payload(r),
    });
    if (mac == null) return false;
    r['mac'] = mac;
    try {
      if (old == null) {
        db.execute(
          'INSERT INTO registry VALUES(?,?,?,?,?,?,?,0) ON CONFLICT(account_id) DO NOTHING',
          [
            b.accountId,
            b.credentialRevision,
            b.enrollmentId,
            b.verifier,
            next.credentialTag,
            next.issuedAtMs,
            mac,
          ],
        );
      } else {
        db.execute(
          'UPDATE registry SET revision=?,enrollment=?,verifier=?,tag=?,issued_at_ms=?,mac=?,spent=0 WHERE account_id=? AND enrollment=?',
          [
            b.credentialRevision,
            b.enrollmentId,
            b.verifier,
            next.credentialTag,
            next.issuedAtMs,
            mac,
            b.accountId,
            old['enrollment'],
          ],
        );
      }
      if (db.select('SELECT changes() AS n').single['n'] == 1) return true;
    } catch (_) {
      await bridge.invokeMethod<bool>('anchorConsume', args(r));
      rethrow;
    }
    await bridge.invokeMethod<bool>('anchorConsume', args(r));
    return false;
  }

  @override
  RecoveryRotationProof? rotationProof(RecoveryBinding expected) {
    final r = row(expected.accountId);
    if (r == null || r['spent'] != 0 || !same(binding(r), expected)) {
      return null;
    }
    return RecoveryRotationProof(
      expected.enrollmentId,
      payload(r),
      r['mac'] as String,
    );
  }

  @override
  Future<bool> markSpentAfterRotation(RecoveryBinding expected) async {
    final r = row(expected.accountId);
    if (r == null ||
        !same(binding(r), expected) ||
        await bridge.invokeMethod<bool>('anchorAbsent', args(r)) != true) {
      return false;
    }
    db.execute(
      'UPDATE registry SET spent=1 WHERE account_id=? AND enrollment=?',
      [expected.accountId, expected.enrollmentId],
    );
    return db.select('SELECT changes() AS n').single['n'] == 1;
  }

  @override
  Future<bool> consume(RecoveryBinding expected) async {
    final r = row(expected.accountId);
    if (r == null || r['spent'] != 0 || !same(binding(r), expected)) {
      return false;
    }
    // Delete and confirm absence BEFORE changing either database. If the
    // process stops after this point, the old code stays unusable.
    if (await bridge.invokeMethod<bool>('anchorConsume', args(r)) != true) {
      return false;
    }
    db.execute(
      'UPDATE registry SET spent=1 WHERE account_id=? AND enrollment=? AND spent=0',
      [expected.accountId, expected.enrollmentId],
    );
    return db.select('SELECT changes() AS n').single['n'] == 1;
  }
}
