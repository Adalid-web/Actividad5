import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';

import 'schema.dart';
import 'schema_integridad.dart';

const localSchemaVersion = 3;

const tablasConBaja = [
  'productores',
  'parcelas',
  'lotes_cultivo',
  'insumos_agricolas',
  'actividades_agricolas',
  'insumos_actividad',
];

final class AgroDatabase extends GeneratedDatabase {
  AgroDatabase(super.executor);

  factory AgroDatabase.memory() => AgroDatabase(
        NativeDatabase.memory(
          setup: (raw) => raw.execute('PRAGMA foreign_keys = ON'),
        ),
      );

  static Future<AgroDatabase> openLocal(
      {String archivo = 'agrosmart_local.sqlite'}) async {
    final directory = await getApplicationSupportDirectory();
    return AgroDatabase(
      NativeDatabase.createInBackground(
        File('${directory.path}${Platform.pathSeparator}$archivo'),
        setup: (raw) => raw.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  @override
  int get schemaVersion => localSchemaVersion;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  Iterable<DatabaseSchemaEntity> get allSchemaEntities => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (_) async {
          await transaction(() async {
            for (final statement in schemaStatements) {
              await customStatement(statement);
            }
            await _agregarBajas();
            await _agregarIntegridad();
          });
        },
        onUpgrade: (_, from, to) async {
          if (from < 1 || from >= to || to != localSchemaVersion) {
            throw StateError('Migración local no definida: $from -> $to');
          }
          await transaction(() async {
            if (from < 2) await _agregarBajas();
            if (from < 3) await _agregarIntegridad();
          });
        },
        beforeOpen: (_) async {
          final result = await customSelect('PRAGMA foreign_keys').getSingle();
          if (result.data.values.single != 1) {
            throw StateError('SQLite foreign keys are disabled');
          }
        },
      );

  Future<void> _agregarIntegridad() async {
    for (final statement in integridadStatements) {
      await customStatement(statement);
    }
  }

  Future<void> _agregarBajas() async {
    for (final tabla in tablasConBaja) {
      await customStatement(
        'ALTER TABLE $tabla ADD COLUMN eliminado INTEGER NOT NULL DEFAULT 0 '
        'CHECK (eliminado IN (0, 1))',
      );
    }
  }
}
