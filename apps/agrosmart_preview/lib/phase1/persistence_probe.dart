import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'encrypted_probe_database.dart';
import 'probe_key_store.dart';
import '../build_capabilities.dart' show modelRegistryEnabled;

const _sqliteForeignKeyConstraintCode = 787;

// Synthetic-only verification. No user data, identity or production database.
class ProbeFailure implements Exception {
  ProbeFailure(List<String> completed, this.detail)
    : passed = List.unmodifiable(completed);
  final List<String> passed;
  final String detail;
  int get completed => passed.length;
}

class PersistenceProbe {
  bool _running = false;
  static const _org = '11111111-1111-4111-8111-111111111111';
  static const _rollbackOrg = '22222222-2222-4222-8222-222222222222';

  static bool get nativeQaAvailable =>
      modelRegistryEnabled &&
      (Platform.isWindows ||
          Platform.isLinux ||
          Platform.isMacOS ||
          Platform.isIOS);
  Future<List<String>> run({bool nativeQa = false}) async {
    if (_running || (nativeQa ? !nativeQaAvailable : !Platform.isAndroid)) {
      throw StateError('Probe unavailable');
    }
    _running = true;
    final passed = <String>[];
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File(
        '${dir.path}/${nativeQa ? 'agrosmart_native_qa_synthetic_v1.db' : 'agrosmart_phase1_synthetic_v1.db'}',
      );
      final keyStore = ProbeKeyStore();
      final key = await keyStore.getOrCreate(file, nativeQa: nativeQa);
      passed.add('Clave protegida recuperable');
      // Reject a pre-existing plaintext file rather than rekey or reset it.
      if (await file.exists() && await file.length() > 0) {
        await _requireEncryptedHeader(file);
      }
      final db = EncryptedProbeDatabase(file, key);
      try {
        final tables = await db
            .customSelect(
              "SELECT count(*) AS n FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
            )
            .getSingle();
        if (tables.read<int>('n') != 19) throw StateError('Unexpected schema');
        final version = await db
            .customSelect('PRAGMA user_version')
            .getSingle();
        if (version.data.values.single != 1) throw StateError('Schema version');
        passed.add('Esquema v1 instalado con Drift');
        final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
        if (fk.data.values.single != 1) throw StateError('Foreign keys');
        passed.add('Claves foráneas activas');
        await db.customStatement(
          'INSERT INTO organizations(id,name,kind,created_at) VALUES(?,?,?,?) ON CONFLICT(id) DO NOTHING',
          [
            _org,
            'Prueba sintética',
            'local',
            DateTime.now().toUtc().toIso8601String(),
          ],
        );
        var rejected = false;
        try {
          await db.customStatement(
            'INSERT INTO organization_members(id,organization_id,user_id,status) VALUES(?,?,?,?)',
            [
              '33333333-3333-4333-8333-333333333333',
              _org,
              '44444444-4444-4444-8444-444444444444',
              'active',
            ],
          );
        } catch (error) {
          final cause = error is DriftRemoteException
              ? error.remoteCause
              : error;
          if (cause is! sqlite.SqliteException ||
              cause.extendedResultCode != _sqliteForeignKeyConstraintCode) {
            rethrow;
          }
          rejected = true;
        }
        final invalid = await db
            .customSelect(
              'SELECT count(*) AS n FROM organization_members WHERE id=?',
              variables: [
                const Variable<String>('33333333-3333-4333-8333-333333333333'),
              ],
            )
            .getSingle();
        if (!rejected || invalid.read<int>('n') != 0) {
          throw StateError('FK rejection failed');
        }
        passed.add('Relación inválida rechazada');
        final abort = StateError('Synthetic rollback');
        try {
          await db.transaction(() async {
            await db.customStatement(
              'INSERT INTO organizations(id,name,kind,created_at) VALUES(?,?,?,?)',
              [
                _rollbackOrg,
                'Rollback sintético',
                'local',
                DateTime.now().toUtc().toIso8601String(),
              ],
            );
            throw abort;
          });
        } catch (error) {
          if (!identical(error, abort)) {
            rethrow;
          }
        }
        final undone = await db
            .customSelect(
              'SELECT count(*) AS n FROM organizations WHERE id=?',
              variables: [const Variable<String>(_rollbackOrg)],
            )
            .getSingle();
        if (undone.read<int>('n') != 0) throw StateError('Rollback failed');
        passed.add('Transacción revertida');
        final integrity = await db.customSelect('PRAGMA integrity_check').get();
        final violations = await db
            .customSelect('PRAGMA foreign_key_check')
            .get();
        if (integrity.length != 1 ||
            integrity.single.data.values.single != 'ok' ||
            violations.isNotEmpty) {
          throw StateError('Integrity failure');
        }
        passed.add('Integridad de datos correcta');
      } finally {
        await db.close();
      }
      await _requireEncryptedHeader(file);
      passed.add('Archivo sin cabecera SQLite en claro');
      final stored = await keyStore.getOrCreate(file, nativeQa: nativeQa);
      if (stored != key) throw StateError('Key changed');
      final reopened = EncryptedProbeDatabase(file, stored);
      try {
        final org = await reopened
            .customSelect(
              'SELECT name FROM organizations WHERE id=?',
              variables: [const Variable<String>(_org)],
            )
            .getSingle();
        if (org.read<String>('name') != 'Prueba sintética') {
          throw StateError('Persistence failure');
        }
        passed.add('Reapertura con clave correcta');
      } finally {
        await reopened.close();
      }
      final path = file.path;
      var wrong = randomProbeKey();
      while (wrong == key) {
        wrong = randomProbeKey();
      }
      final wrongKey = wrong;
      final report = await _runReadOnlyChecks(path, stored, wrongKey);
      final before = report.$1;
      final noKey = report.$2;
      final badKey = report.$3;
      final after = report.$4;
      if (!before.$1 || !after.$1) {
        throw ProbeFailure(
          passed,
          'Control de lectura: antes ${before.$2}; después ${after.$2}. '
          'Sin clave: ${noKey.$2}; clave incorrecta: ${badKey.$2}.',
        );
      }
      if (noKey.$1) passed.add('Lectura sin clave rechazada');
      if (badKey.$1) passed.add('Lectura con clave incorrecta rechazada');
      if (!noKey.$1 || !badKey.$1) {
        throw ProbeFailure(
          passed,
          'Sin clave: ${noKey.$2}; clave incorrecta: ${badKey.$2}.',
        );
      }
      return List.unmodifiable(passed);
    } on ProbeFailure {
      rethrow;
    } on sqlite.SqliteException catch (error) {
      // Only numeric codes; SQL text and exception details may contain secrets.
      throw ProbeFailure(passed, 'SQLite: código ${error.extendedResultCode}.');
    } catch (error) {
      throw ProbeFailure(
        passed,
        'Comprobación interrumpida (${error.runtimeType}).',
      );
    } finally {
      _running = false;
    }
  }
}

Future<void> _requireEncryptedHeader(File file) async {
  final input = await file.open();
  try {
    final header = await input.read(16);
    if (header.length != 16 ||
        String.fromCharCodes(header) == 'SQLite format 3\u0000') {
      throw StateError('Plaintext or invalid database');
    }
  } finally {
    await input.close();
  }
}

// Keep the isolate closure outside the probe instance and its database scope.
// Only strings are captured and only simple records leave the isolate.
typedef _ReadResult = (bool, String);
typedef _ReadReport = (_ReadResult, _ReadResult, _ReadResult, _ReadResult);

Future<_ReadReport> _runReadOnlyChecks(
  String path,
  String key,
  String wrongKey,
) {
  return Isolate.run(() => _checkReadOnly(path, key, wrongKey));
}

_ReadReport _checkReadOnly(String path, String key, String wrongKey) {
  // Fresh, sequential, read-only connections. No rekey, deletes or fallback.
  final before = _readAttempt(path, key, expectDenial: false);
  final noKey = _readAttempt(path, null, expectDenial: true);
  final badKey = _readAttempt(path, wrongKey, expectDenial: true);
  final after = _readAttempt(path, key, expectDenial: false);
  return (before, noKey, badKey, after);
}

_ReadResult _readAttempt(
  String path,
  String? key, {
  required bool expectDenial,
}) {
  sqlite.Database? raw;
  var stage = 'apertura';
  try {
    // Opening itself may throw SQLITE_NOTADB. Include it in the catch.
    raw = sqlite.sqlite3.open(path, mode: sqlite.OpenMode.readOnly);
    if (key != null) {
      stage = 'configuración de cifrado';
      configureCipher(raw, key);
    }
    stage = 'lectura';
    final rows = raw.select('SELECT name FROM organizations WHERE id=?', [
      '11111111-1111-4111-8111-111111111111',
    ]);
    if (expectDenial) return (false, 'FALLO: consulta aceptada');
    final matches =
        rows.length == 1 && rows.first['name'] == 'Prueba sintética';
    return (matches, matches ? 'correcto' : 'contenido inesperado');
  } on sqlite.SqliteException catch (error) {
    final code = error.extendedResultCode;
    final primary = code & 0xff;
    // NOTADB or CORRUPT, only with successful positive controls before/after.
    final denied = expectDenial && (primary == 26 || primary == 11);
    return (
      denied,
      '${denied ? 'rechazada' : 'sin confirmar'} ($stage; SQLite $code)',
    );
  } catch (error) {
    return (false, '$stage: ${error.runtimeType}');
  } finally {
    raw?.close();
  }
}
