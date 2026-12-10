import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'schema_v1.dart';

// SQL is the canonical schema. No unscoped generic CRUD is exposed to UI.
class EncryptedProbeDatabase extends GeneratedDatabase {
  EncryptedProbeDatabase(File file, String key) : super(_open(file, key));

  static QueryExecutor _open(File file, String key) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(key)) {
      throw StateError('Invalid database key');
    }
    return NativeDatabase.createInBackground(
      file,
      readPool: 0,
      setup: (raw) {
        configureCipher(raw, key);
        // Read before any migration or write; wrong keys must fail here.
        raw.select('SELECT count(*) FROM sqlite_master');
        raw.execute('PRAGMA foreign_keys = ON');
        raw.execute('PRAGMA temp_store = MEMORY');
        raw.execute('PRAGMA journal_mode = DELETE');
        raw.execute('PRAGMA synchronous = FULL');
        if (raw.select('PRAGMA foreign_keys').first.values.first != 1) {
          throw StateError('Foreign keys unavailable');
        }
      },
    );
  }

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  Iterable<DatabaseSchemaEntity> get allSchemaEntities => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await transaction(() async {
        for (final statement in schemaV1) {
          await customStatement(statement);
        }
      });
    },
    onUpgrade: (_, from, to) async {
      // No destructive reset or implicit migration.
      throw StateError('Unsupported schema migration');
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

void configureCipher(sqlite.Database raw, String key) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(key)) {
    throw StateError('Invalid database key');
  }
  if (raw.select('PRAGMA cipher').isEmpty) {
    throw StateError('Encrypted engine unavailable');
  }
  raw.execute("PRAGMA cipher = 'sqlcipher'");
  if (raw.select('PRAGMA cipher').first.values.first != 'sqlcipher') {
    throw StateError('Unexpected cipher');
  }
  raw.execute('PRAGMA legacy = 4');
  // A 256-bit random secret encoded as hex, passed as a passphrase.
  // Only validated hex is interpolated. Do not log queries or this secret.
  raw.execute("PRAGMA key = '$key'");
}
