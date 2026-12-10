import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import '../phase1/encrypted_probe_database.dart' show configureCipher;
import '../phase1/schema_v1.dart';
import '../phase1/probe_key_store.dart' show randomProbeKey, ProbeKeyStore;
import '../phase1/persistence_probe.dart';
import 'schema_v2.dart';
import 'schema_v3.dart';
import 'schema_v4.dart';
import 'schema_v5.dart';
import 'schema_v6.dart';
import 'schema_v8.dart';
import 'schema_v9.dart';
import 'schema_v10.dart';
import 'schema_v11.dart';
import 'schema_v12.dart';
import 'schema_v13.dart';
import 'schema_v14.dart';
import 'private_asset_cipher.dart';
import '../build_capabilities.dart';
import 'qa_rotation_schema.dart';
import 'audit_integrity.dart';
import 'identity_snapshots.dart';
import 'native_identity_bootstrap.dart';

class IdentityDatabase extends GeneratedDatabase {
  final RandomAccessFile? nativeLock;
  final PrivateAssetCipher privateAssetCipher;
  Future<void>? _closing;
  IdentityDatabase(File file, String key, {this.nativeLock})
    : privateAssetCipher = PrivateAssetCipher(key),
      super(
        NativeDatabase.createInBackground(
          file,
          readPool: 0,
          setup: (raw) {
            configureCipher(raw, key);
            registerAuditMac(raw, key);
            raw.select('SELECT count(*) FROM sqlite_master');
            raw.execute('PRAGMA foreign_keys=ON');
            raw.execute('PRAGMA temp_store=MEMORY');
            raw.execute('PRAGMA journal_mode=DELETE');
            raw.execute('PRAGMA synchronous=FULL');
            if (raw.select('PRAGMA foreign_keys').first.values.first != 1) {
              throw StateError('FK unavailable');
            }
          },
        ),
      );
  @override
  Future<void> close() => _closing ??= _closeOwned();
  Future<void> _closeOwned() async {
    try {
      await super.close();
    } finally {
      final lock = nativeLock;
      if (lock != null) {
        try {
          await lock.unlock();
        } finally {
          try {
            await lock.close();
          } finally {
            _nativeIdentityOpen = false;
          }
        }
      }
    }
  }

  @override
  int get schemaVersion => identitySchemaVersion;
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  Iterable<DatabaseSchemaEntity> get allSchemaEntities => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => transaction(() async {
      for (final sql in [
        ...schemaV1,
        ...schemaV2,
        ...schemaV3,
        ...schemaV4,
        ...schemaV5,
        if (agricultureEnabled) ...schemaV6,
        if (credentialEnabled) qaRotationDdl,
        if (servicesEnabled) ...schemaV8,
        if (insightsEnabled) ...schemaV9,
        if (conversationsEnabled) ...schemaV10,
        if (libraryEnabled) ...schemaV11,
        if (modelRegistryEnabled) ...schemaV12,
        if (modelRegistryEnabled) ...schemaV13,
        if (modelRegistryEnabled) ...schemaV14,
      ]) {
        await customStatement(sql);
      }
      await _verifyAudit(this);
    }),
    onUpgrade: (_, from, to) async {
      if (from < 1 ||
          from >= identitySchemaVersion ||
          to != identitySchemaVersion) {
        throw StateError('Unsupported migration');
      }
      await transaction(() async {
        for (final sql in [
          if (from == 1) ...schemaV2,
          if (from < 3) ...schemaV3,
          if (from < 4) ...schemaV4,
          if (from < 5) ...schemaV5,
          if (from < 6 && agricultureEnabled) ...schemaV6,
          if (from < 7 && credentialEnabled) qaRotationDdl,
          if (from < 8 && servicesEnabled) ...schemaV8,
          if (from < 9 && insightsEnabled) ...schemaV9,
          if (from < 10 && conversationsEnabled) ...schemaV10,
          if (from < 11 && libraryEnabled) ...schemaV11,
          if (from < 12 && modelRegistryEnabled) ...schemaV12,
          if (from < 13 && modelRegistryEnabled) ...schemaV13,
          if (from < 14 && modelRegistryEnabled) ...schemaV14,
        ]) {
          await customStatement(sql);
        }
        await _verifyAudit(this);
      });
    },
  );
}

Future<void> _verifyAudit(IdentityDatabase db) async {
  final definitions = await db.customSelect(auditDefinitionsSql).get();
  if (!auditDefinitionsMatch(
        definitions.map((row) => row.readNullable<String>('sql')),
      ) ||
      (await db.customSelect(auditVerifySql.replaceAll('?1', 'NULL')).get())
          .isNotEmpty) {
    throw StateError('Audit integrity failed');
  }
}

Future<void> _verify(IdentityDatabase db) async {
  final version = await db.customSelect('PRAGMA user_version').getSingle();
  final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
  final integrity = await db.customSelect('PRAGMA integrity_check').get();
  if (version.data.values.single != identitySchemaVersion ||
      fk.data.values.single != 1 ||
      integrity.length != 1 ||
      integrity.single.data.values.single != 'ok' ||
      (await db.customSelect('PRAGMA foreign_key_check').get()).isNotEmpty) {
    throw StateError('Identity database integrity failed');
  }
  final auditGuards = await db
      .customSelect(
        "SELECT count(*) AS n FROM sqlite_master WHERE type='trigger' AND name IN ('audit_events_no_update','audit_events_no_delete','audit_events_no_replace')",
      )
      .getSingle();
  if (auditGuards.read<int>('n') != 3) throw StateError('Missing audit guards');
  final scopeSchema = await db
      .customSelect(
        "SELECT count(*) AS n FROM sqlite_master WHERE name IN ('resource_assignments','resource_assignment_audit','idx_resource_assignments_producer','idx_resource_assignments_plot','resource_assignments_no_update','resource_assignment_audit_no_update','resource_assignment_audit_no_delete','resource_assignment_audit_no_replace','resource_assignment_audit_org','resource_assignment_member_revoke','resource_assignment_user_disable','resource_assignment_producer_archive','resource_assignment_plot_archive','resource_assignment_permission_revoke','resource_catalog_v4','resource_assignment_valid')",
      )
      .getSingle();
  if (scopeSchema.read<int>('n') != 16) {
    throw StateError('Missing resource schema');
  }
  await _verifyAudit(db);
  if (agricultureEnabled) {
    final harvestDefinitions = await db
        .customSelect(harvestDefinitionsSql)
        .get();
    if (!harvestDefinitionsMatch(
          harvestDefinitions.map((row) => row.readNullable<String>('sql')),
        ) ||
        (await db.customSelect(harvestColumnsSql).getSingle()).read<int>('n') !=
            2 ||
        (await db.customSelect(harvestIntegritySql).get()).isNotEmpty) {
      throw StateError('Harvest schema integrity failed');
    }
  }
  if (credentialEnabled) {
    final rotation = await db
        .customSelect(
          "SELECT sql FROM sqlite_master WHERE type='table' AND name='qa_credential_rotation'",
        )
        .get();
    if (rotation.length != 1 ||
        rotation.single.read<String>('sql') != qaRotationDdl) {
      throw StateError('Credential journal integrity failed');
    }
  }
  if (servicesEnabled &&
      !serviceDefinitionsMatch(
        (await db.customSelect(serviceDefinitionsSql).get()).map(
          (r) => r.readNullable<String>('sql'),
        ),
      )) {
    throw StateError('Services schema integrity failed');
  }
  if (insightsEnabled &&
      !insightDefinitionsMatch(
        (await db.customSelect(insightDefinitionsSql).get()).map(
          (r) => r.readNullable<String>('sql'),
        ),
      )) {
    throw StateError('Insights schema integrity failed');
  }
  if (conversationsEnabled &&
      !conversationDefinitionsMatch(
        (await db.customSelect(conversationDefinitionsSql).get()).map(
          (r) => r.readNullable<String>('sql'),
        ),
      )) {
    throw StateError('Conversation schema integrity failed');
  }
  if (libraryEnabled &&
      !libraryDefinitionsMatch(
        (await db.customSelect(libraryDefinitionsSql).get()).map(
          (r) => r.readNullable<String>('sql'),
        ),
      )) {
    throw StateError('Library schema integrity failed');
  }
  if (modelRegistryEnabled &&
      !mlDefinitionsMatch(
        (await db.customSelect(mlDefinitionsSql).get()).map(
          (r) => r.readNullable<String>('sql'),
        ),
      )) {
    throw StateError('Model evaluation schema integrity failed');
  }
  if (modelRegistryEnabled &&
      !activeModelDefinitionsMatch(
        (await db.customSelect(activeModelDefinitionsSql).get()).map(
          (r) => r.readNullable<String>('sql'),
        ),
      )) {
    throw StateError('Active model schema integrity failed');
  }
  if (modelRegistryEnabled) {
    if (!privateAssetDefinitionsMatch(
      (await db.customSelect(privateAssetDefinitionsSql).get()).map(
        (r) => r.readNullable<String>('sql'),
      ),
    )) {
      throw StateError('Private asset schema integrity failed');
    }
    final ids = await db
        .customSelect(
          'SELECT organization_id,user_id,id FROM private_ai_assets',
        )
        .get();
    for (final id in ids) {
      final row = await db
          .customSelect(
            'SELECT * FROM private_ai_assets WHERE organization_id=? AND user_id=? AND id=?',
            variables: [
              for (final k in ['organization_id', 'user_id', 'id'])
                Variable<String>(id.read<String>(k)),
            ],
          )
          .getSingle();
      await db.privateAssetCipher.verifyRow(row.data);
    }
  }
  final guard = await db
      .customSelect('SELECT id FROM local_auth_guard')
      .getSingle();
  if (guard.read<int>('id') != 1) {
    throw StateError('Missing authentication guard');
  }
}

Future<void> _encryptedHeader(File file) async {
  final handle = await file.open();
  try {
    final bytes = await handle.read(16);
    if (bytes.length != 16 ||
        String.fromCharCodes(bytes) == 'SQLite format 3\u0000') {
      throw StateError('Unprotected database');
    }
  } finally {
    await handle.close();
  }
}

bool _nativeIdentityOpen = false;
// Only one service instance calls this. No recovery/reset or migration of probe data.
Future<IdentityDatabase> openIdentityDatabase() async {
  final native = !Platform.isAndroid;
  if (native &&
      (!nativeIdentityEnabled || !PersistenceProbe.nativeQaAvailable)) {
    throw StateError('Platform not verified');
  }
  if (native && _nativeIdentityOpen) throw StateError('Identity already open');
  if (native) _nativeIdentityOpen = true;
  RandomAccessFile? lock;
  bool transferred = false;
  try {
    // Fail closed if the known synthetic encryption probe no longer passes.
    final support = await getApplicationSupportDirectory();
    final dir = native
        ? Directory('${support.path}/agrosmart_native_candidate')
        : support;
    if (native) {
      await dir.create(recursive: true);
      lock = await File(
        '${dir.path}/identity.lock',
      ).open(mode: FileMode.append);
      await lock.lock(FileLock.exclusive);
    }
    if ((await PersistenceProbe().run(nativeQa: native)).length != 10) {
      throw StateError('Encryption probe failed');
    }
    final file = File('${dir.path}/agrosmart_identity_v2.db');
    final name = native
        ? 'agrosmart.native.candidate.identity.key.v1'
        : 'agrosmart.identity.key.v1';
    const storage = FlutterSecureStorage(
      aOptions: AndroidOptions(
        resetOnError: false,
        migrateOnAlgorithmChange: false,
      ),
    );
    final bootstrap = native
        ? NativeIdentityBootstrap(
            (key) => storage.read(key: key),
            (key, value) => storage.write(key: key, value: value),
            name,
          )
        : null;
    var key = await storage.read(key: name);
    final exists = await file.exists();
    final backups = Directory('${dir.path}/identity_checkpoints');
    if (bootstrap != null) {
      var other = await backups.exists();
      for (final suffix in ['-journal', '-wal', '-shm']) {
        if (await File('${file.path}$suffix').exists()) other = true;
      }
      key = await bootstrap.prepare(
        exists: exists,
        otherArtifacts: other,
        generate: randomProbeKey,
      );
    } else {
      if (key != null && !exists) {
        throw StateError('Identity file missing; do not create a replacement');
      }
      if (key == null) {
        if (await backups.exists()) {
          throw StateError('Existing checkpoints without key');
        }
        for (final suffix in ['', '-journal', '-wal', '-shm']) {
          if (await File('${file.path}$suffix').exists()) {
            throw StateError('Existing database has no key');
          }
        }
        key = randomProbeKey();
        await storage.write(key: name, value: key);
      }
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(key) ||
        await storage.read(key: name) != key) {
      throw StateError('Key unavailable');
    }
    if (exists) {
      final version = await IdentitySnapshots.verifyClosed(file, key);
      if (version < identitySchemaVersion) {
        await IdentitySnapshots.checkpoint(
          file,
          Directory('${backups.path}/before_v$identitySchemaVersion'),
          key,
        );
      }
    }
    final first = IdentityDatabase(file, key);
    try {
      await _verify(first);
    } finally {
      await first.close();
    }
    await _encryptedHeader(file);
    await IdentitySnapshots.checkpoint(
      file,
      Directory('${backups.path}/current'),
      key,
    );
    if (bootstrap != null) await bootstrap.complete(key);
    final reopened = IdentityDatabase(file, key, nativeLock: lock);
    transferred = true;
    try {
      await _verify(reopened);
      return reopened;
    } catch (_) {
      await reopened.close();
      rethrow;
    }
  } finally {
    if (!transferred && native) {
      try {
        if (lock != null) {
          try {
            await lock.unlock();
          } catch (_) {
          } finally {
            await lock.close();
          }
        }
      } finally {
        _nativeIdentityOpen = false;
      }
    }
  }
}

// A dedicated, synthetic native QA fixture; NEVER authorizes actual identity.
// This runs the identical candidate cipher, schema and snapshot logic on the target.
// No data from the Android installation, accounts or documents is opened.
Future<Map<String, Object?>> verifyNativeEncryptedFixture() async {
  if (!PersistenceProbe.nativeQaAvailable || identitySchemaVersion != 14) {
    throw StateError('Native QA fixture unavailable');
  }
  final checks = await PersistenceProbe().run(nativeQa: true);
  if (checks.length != 10) {
    throw StateError('Synthetic encryption checks incomplete');
  }
  final dir = await getApplicationSupportDirectory();
  final file = File(
    '${dir.path}/agrosmart_native_qa_synthetic_identity_v13.db',
  );
  final store = ProbeKeyStore();
  final key = await store.getOrCreate(
    file,
    nativeQa: true,
    identityFixture: true,
  );
  if (await file.exists()) await IdentitySnapshots.verifyClosed(file, key);
  final db = IdentityDatabase(file, key);
  var fts5 = false;
  try {
    await _verify(db);
    // An actual temporary virtual table, not just a compile option. Absence
    // of FTS5 never changes the application BM25 or persistence behavior.
    try {
      await db.customStatement(
        'CREATE VIRTUAL TABLE temp.agrosmart_fts5_probe USING fts5(content)',
      );
      await db.customStatement(
        "INSERT INTO temp.agrosmart_fts5_probe(content) VALUES('synthetic agriculture')",
      );
      final result = await db
          .customSelect(
            "SELECT count(*) AS n FROM temp.agrosmart_fts5_probe WHERE agrosmart_fts5_probe MATCH 'agriculture'",
          )
          .getSingle();
      fts5 = result.read<int>('n') == 1;
      await db.customStatement('DROP TABLE temp.agrosmart_fts5_probe');
    } catch (_) {
      fts5 = false;
    }
  } finally {
    await db.close();
  }
  await _encryptedHeader(file);
  if (await IdentitySnapshots.verifyClosed(file, key) != 14) {
    throw StateError('Synthetic schema verification failed');
  }
  // Refuse to overwrite even a synthetic backup; each explicit QA run has its own copy.
  final snapshot = await IdentitySnapshots.checkpoint(
    file,
    Directory('${dir.path}/agrosmart_native_qa_synthetic_snapshots'),
    key,
  );
  if (await IdentitySnapshots.verifyClosed(snapshot, key) != 14) {
    throw StateError('Synthetic snapshot verification failed');
  }
  return {
    'schema': 14,
    'cipherProbeChecks': checks.length,
    'integrity': true,
    'snapshot': true,
    'fts5': fts5,
  };
}
