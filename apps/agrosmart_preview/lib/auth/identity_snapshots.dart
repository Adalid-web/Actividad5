import 'dart:io';
import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../phase1/encrypted_probe_database.dart' show configureCipher;
import 'passwords.dart' show newId;
import 'audit_integrity.dart';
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

// Internal, device-bound snapshots. The caller must own the sole connection
// lifecycle and close it before calling this service. No UI supplies paths/keys.
class IdentitySnapshots {
  static const maxBytes = 64 * 1024 * 1024;
  static const _sidecars = ['-journal', '-wal', '-shm'];

  static Future<void> requireAbsent(File file) async {
    for (final suffix in ['', ..._sidecars]) {
      if (await File('${file.path}$suffix').exists()) {
        throw StateError('Destination already exists');
      }
    }
  }

  static Future<void> _requireClosed(File file) async {
    for (final suffix in _sidecars) {
      if (await File('${file.path}$suffix').exists()) {
        throw StateError('Database sidecar present; copy refused');
      }
    }
    final size = await file.length();
    if (size < 16 || size > maxBytes) {
      throw StateError('Snapshot size outside verified bounds');
    }
    final input = await file.open();
    try {
      final header = await input.read(16);
      if (header.length != 16 ||
          String.fromCharCodes(header) == 'SQLite format 3\u0000') {
        throw StateError('Invalid encrypted file');
      }
    } finally {
      await input.close();
    }
  }

  static Future<int> verifyClosed(File file, String key) async {
    await _requireClosed(file);
    final version = await _verifyInBackground(file.path, key);
    await _requireClosed(file);
    return version;
  }

  static Future<void> _sameBytes(File source, File target) async {
    final a = await source.open();
    try {
      final b = await target.open();
      try {
        if (await a.length() != await b.length()) {
          throw StateError('Incomplete copy');
        }
        while (true) {
          final left = await a.read(65536);
          final right = await b.read(65536);
          if (left.length != right.length) throw StateError('Incomplete copy');
          if (left.isEmpty) break;
          for (var i = 0; i < left.length; i++) {
            if (left[i] != right[i]) throw StateError('Copy mismatch');
          }
        }
      } finally {
        await b.close();
      }
    } finally {
      await a.close();
    }
  }

  // Restores only to a NEW file. No replacement of an active identity database,
  // no rollback of authorization state, and no key generation or export.
  static Future<void> restoreToNewFile(
    File snapshot,
    File destination,
    String key,
  ) async {
    await requireAbsent(destination);
    final version = await verifyClosed(snapshot, key);
    final stage = File('${destination.path}.${newId()}.partial');
    try {
      await snapshot.copy(stage.path);
      final output = await stage.open(mode: FileMode.append);
      try {
        await output.flush();
      } finally {
        await output.close();
      }
      await _sameBytes(snapshot, stage);
      if (await verifyClosed(stage, key) != version) {
        throw StateError('Snapshot version mismatch');
      }
      await _requireClosed(snapshot);
      await requireAbsent(destination);
      // Same filesystem; only publish a completely verified file.
      await stage.rename(destination.path);
    } finally {
      if (await stage.exists()) await stage.delete();
    }
  }

  static Future<File> checkpoint(
    File source,
    Directory directory,
    String key,
  ) async {
    await directory.create(recursive: true);
    final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    final destination = File('${directory.path}/$stamp-${newId()}.db');
    await restoreToNewFile(source, destination, key);
    // Keep three verified generations per directory; never prune before publish.
    final files = await directory
        .list(followLinks: false)
        .where(
          (item) =>
              item is File &&
              RegExp(
                r'^\d+-[0-9a-f-]{36}\.db$',
              ).hasMatch(item.uri.pathSegments.last),
        )
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    final keep = <String>{destination.path};
    for (final file in files) {
      if (keep.length < 3) keep.add(file.path);
    }
    for (final file in files) {
      if (!keep.contains(file.path)) await file.delete();
    }
    return destination;
  }
}

Future<int> _verifyInBackground(String path, String key) =>
    Isolate.run(() => _verifyReadOnly(path, key));

Future<int> _verifyReadOnly(String path, String key) async {
  final db = sqlite.sqlite3.open(path, mode: sqlite.OpenMode.readOnly);
  try {
    configureCipher(db, key);
    final version =
        db.select('PRAGMA user_version').single.values.single as int;
    if (version < 1 || version > identitySchemaVersion) {
      throw StateError('Unsupported schema');
    }
    final integrity = db.select('PRAGMA integrity_check');
    if (integrity.length != 1 ||
        integrity.single.values.single != 'ok' ||
        db.select('PRAGMA foreign_key_check').isNotEmpty) {
      throw StateError('Snapshot integrity failed');
    }
    final tables = db
        .select(
          "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
        )
        .map((r) => r['name'])
        .toSet();
    if (tables.length !=
            (version == 1
                ? 19
                : (version >= 7
                      ? (version == 14
                            ? 42
                            : version == 13
                            ? 40
                            : version == 12
                            ? 39
                            : version == 11
                            ? 38
                            : version == 10
                            ? 34
                            : version == 9
                            ? 32
                            : version == 8
                            ? 30
                            : 27)
                      : (version >= 5 ? 26 : (version == 4 ? 23 : 21)))) ||
        !tables.containsAll([
          'users',
          'local_credentials',
          'organizations',
          'organization_members',
          'member_roles',
          'audit_events',
        ])) {
      throw StateError('Snapshot schema mismatch');
    }
    if (version >= 2 &&
        (!tables.containsAll(['local_auth_guard', 'local_account_guard']) ||
            db.select('SELECT id FROM local_auth_guard').single['id'] != 1)) {
      throw StateError('Missing authentication guard');
    }
    if (version >= 3 &&
        db
                .select(
                  "SELECT name FROM sqlite_master WHERE type='trigger' AND name IN ('audit_events_no_update','audit_events_no_delete','audit_events_no_replace')",
                )
                .length !=
            3) {
      throw StateError('Missing audit guards');
    }
    if (version >= 4 &&
        db
                .select(
                  "SELECT count(*) AS n FROM sqlite_master WHERE name IN ('resource_assignments','resource_assignment_audit','idx_resource_assignments_producer','idx_resource_assignments_plot','resource_assignments_no_update','resource_assignment_audit_no_update','resource_assignment_audit_no_delete','resource_assignment_audit_no_replace','resource_assignment_audit_org','resource_assignment_member_revoke','resource_assignment_user_disable','resource_assignment_producer_archive','resource_assignment_plot_archive','resource_assignment_permission_revoke','resource_catalog_v4','resource_assignment_valid')",
                )
                .single['n'] !=
            16) {
      throw StateError('Missing resource schema');
    }
    if (version >= 5) {
      registerAuditMac(db, key, readOnly: true);
      if (!auditDefinitionsMatch(
            db.select(auditDefinitionsSql).map((row) => row['sql'] as String?),
          ) ||
          db.select(auditVerifySql, [null]).isNotEmpty) {
        throw StateError('Snapshot audit integrity failed');
      }
    }
    if (version >= 6 &&
        (!harvestDefinitionsMatch(
              db.select(harvestDefinitionsSql).map((r) => r['sql'] as String?),
            ) ||
            db.select(harvestColumnsSql).single['n'] != 2 ||
            db.select(harvestIntegritySql).isNotEmpty)) {
      throw StateError('Harvest snapshot integrity failed');
    }
    if (version >= 7) {
      final rotation = db.select(
        "SELECT sql FROM sqlite_master WHERE type='table' AND name='qa_credential_rotation'",
      );
      if (rotation.length != 1 || rotation.single['sql'] != qaRotationDdl) {
        throw StateError('Credential journal integrity failed');
      }
    }
    if (version >= 8 &&
        !serviceDefinitionsMatch(
          db.select(serviceDefinitionsSql).map((r) => r['sql'] as String?),
        )) {
      throw StateError('Services schema integrity failed');
    }
    if (version >= 9 &&
        !insightDefinitionsMatch(
          db.select(insightDefinitionsSql).map((r) => r['sql'] as String?),
        )) {
      throw StateError('Insights schema integrity failed');
    }
    if (version >= 10 &&
        !conversationDefinitionsMatch(
          db.select(conversationDefinitionsSql).map((r) => r['sql'] as String?),
        )) {
      throw StateError('Conversation schema integrity failed');
    }
    if (version >= 11 &&
        !libraryDefinitionsMatch(
          db.select(libraryDefinitionsSql).map((r) => r['sql'] as String?),
        )) {
      throw StateError('Library schema integrity failed');
    }
    if (version >= 12 &&
        !mlDefinitionsMatch(
          db.select(mlDefinitionsSql).map((r) => r['sql'] as String?),
        )) {
      throw StateError('Model evaluation schema integrity failed');
    }
    if (version >= 13 &&
        !activeModelDefinitionsMatch(
          db.select(activeModelDefinitionsSql).map((r) => r['sql'] as String?),
        )) {
      throw StateError('Active model schema integrity failed');
    }
    if (version >= 14) {
      if (!privateAssetDefinitionsMatch(
        db.select(privateAssetDefinitionsSql).map((r) => r['sql'] as String?),
      )) {
        throw StateError('Private asset schema integrity failed');
      }
      final cipher = PrivateAssetCipher(key);
      for (final id in db.select(
        'SELECT organization_id,user_id,id FROM private_ai_assets',
      )) {
        final row = db.select(
          'SELECT * FROM private_ai_assets WHERE organization_id=? AND user_id=? AND id=?',
          [id['organization_id'], id['user_id'], id['id']],
        ).single;
        await cipher.verifyRow(Map<String, Object?>.from(row));
      }
    }
    return version;
  } finally {
    db.close();
  }
}
