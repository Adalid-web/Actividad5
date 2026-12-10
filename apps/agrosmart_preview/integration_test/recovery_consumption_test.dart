import 'dart:io';

import 'package:agrosmart_preview/auth/recovery_code.dart';
import 'package:agrosmart_preview/auth/recovery_consumption.dart';
import 'package:agrosmart_preview/phase1/encrypted_probe_database.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

const account = '12345678-1234-4234-8234-123456789abc';
const revision = '22345678-1234-4234-8234-123456789abc';

// Only synthetic temporary files. This is not a production anchor backend.
class _SqlAnchor implements RecoveryAnchorStore {
  final sqlite.Database db;
  _SqlAnchor(this.db);

  @override
  Future<bool> consume(RecoveryBinding expected) async {
    db.execute(recoveryAnchorConsumeSql, [expected.accountId,
      expected.credentialRevision, expected.enrollmentId, expected.verifier]);
    return db.select('SELECT changes() AS n').single['n'] == 1;
  }
}

class _UnavailableAnchor implements RecoveryAnchorStore {
  @override
  Future<bool> consume(RecoveryBinding expected) async {
    throw StateError('Synthetic unavailable anchor');
  }
}

class _Fixture {
  final Directory directory;
  final String key;
  final RecoveryCodeIssue issued;
  final RecoveryBinding binding;
  _Fixture(this.directory, this.key, this.issued, this.binding);

  static Future<_Fixture> create() async {
    final issued = await RecoveryCodeMaterial.issue(
      accountId: account, credentialRevision: revision);
    final directory = await Directory.systemTemp.createTemp('agro_recovery_qa_');
    final fixture = _Fixture(directory, randomProbeKey(), issued,
      RecoveryBinding(accountId: account, credentialRevision: revision,
        enrollmentId: issued.enrollmentId, verifier: issued.verifier));
    return fixture;
  }

  sqlite.Database open() {
    final db = sqlite.sqlite3.open('${directory.path}/anchor.db');
    try {
      configureCipher(db, key);
      db.select('SELECT count(*) FROM sqlite_master');
      db.execute('PRAGMA journal_mode=DELETE');
      db.execute('PRAGMA synchronous=FULL');
      return db;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  void seed(sqlite.Database db) {
    db.execute(recoveryAnchorSchema);
    db.execute('INSERT INTO recovery_anchor '
      '(account_id, credential_revision, enrollment_id, verifier) VALUES (?, ?, ?, ?)',
      [binding.accountId, binding.credentialRevision,
        binding.enrollmentId, binding.verifier]);
  }

  Future<void> dispose() async {
    await directory.delete(recursive: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late _Fixture fixture;
  setUp(() async { fixture = await _Fixture.create(); });
  tearDown(() async { await fixture.dispose(); });

  testWidgets('Consumption survives close and reopen; stale identity binding denied', (tester) async {
    final first = fixture.open();
    try {
      fixture.seed(first);
      expect(await RecoveryConsumption(_SqlAnchor(first)).reserve(
        fixture.binding, fixture.issued.code), isTrue);
    } finally { first.close(); }
    final reopened = fixture.open();
    try {
      expect(await RecoveryConsumption(_SqlAnchor(reopened)).reserve(
        fixture.binding, fixture.issued.code), isFalse);
      expect(reopened.select('PRAGMA integrity_check').single.values.single, 'ok');
    } finally { reopened.close(); }
  });

  testWidgets('Wrong code does not consume valid enrollment', (tester) async {
    final db = fixture.open();
    try {
      fixture.seed(db);
      final service = RecoveryConsumption(_SqlAnchor(db));
      expect(await service.reserve(fixture.binding, 'invalid'), isFalse);
      expect(await service.reserve(fixture.binding, fixture.issued.code), isTrue);
    } finally { db.close(); }
  });

  testWidgets('Two concurrent requests can reserve only once', (tester) async {
    final first = fixture.open();
    try {
      fixture.seed(first);
      final second = fixture.open();
      try {
        final results = await Future.wait([
          RecoveryConsumption(_SqlAnchor(first)).reserve(fixture.binding, fixture.issued.code),
          RecoveryConsumption(_SqlAnchor(second)).reserve(fixture.binding, fixture.issued.code),
        ]);
        expect(results.where((result) => result).length, 1);
      } finally { second.close(); }
    } finally { first.close(); }
  });

  testWidgets('Stale revision or replaced enrollment is denied', (tester) async {
    final db = fixture.open();
    try {
      fixture.seed(db);
      db.execute('UPDATE recovery_anchor SET credential_revision = ?',
        ['42345678-1234-4234-8234-123456789abc']);
      final service = RecoveryConsumption(_SqlAnchor(db));
      expect(await service.reserve(fixture.binding, fixture.issued.code), isFalse);
      expect(db.select('SELECT spent FROM recovery_anchor').single['spent'], 0);
      db.execute('UPDATE recovery_anchor SET credential_revision = ?, enrollment_id = ?',
        [revision, '52345678-1234-4234-8234-123456789abc']);
      expect(await service.reserve(fixture.binding, fixture.issued.code), isFalse);
    } finally { db.close(); }
  });

  testWidgets('Missing anchor is not recreated; errors deny reservation', (tester) async {
    final db = fixture.open();
    try {
      db.execute(recoveryAnchorSchema);
      expect(await RecoveryConsumption(_SqlAnchor(db)).reserve(
        fixture.binding, fixture.issued.code), isFalse);
      expect(db.select('SELECT * FROM recovery_anchor'), isEmpty);
      expect(await RecoveryConsumption(_UnavailableAnchor()).reserve(
        fixture.binding, fixture.issued.code), isFalse);
    } finally { db.close(); }
  });

  testWidgets('Interrupted downstream update does not unspend reservation', (tester) async {
    final db = fixture.open();
    try {
      fixture.seed(db);
      expect(await RecoveryConsumption(_SqlAnchor(db)).reserve(
        fixture.binding, fixture.issued.code), isTrue);
      db.execute('BEGIN');
      db.execute('CREATE TABLE synthetic_downstream (id INTEGER)');
      db.execute('ROLLBACK');
    } finally { db.close(); }
    final reopened = fixture.open();
    try {
      expect(await RecoveryConsumption(_SqlAnchor(reopened)).reserve(
        fixture.binding, fixture.issued.code), isFalse);
    } finally { reopened.close(); }
  });
}
