import 'package:drift/drift.dart';

import 'database.dart';
import 'database_ids.dart';
import 'database_values.dart';
import 'dto_mapper.dart';

final class SyncDao {
  const SyncDao(this.database);

  final AgroDatabase database;

  Future<String> enqueue({
    required String organizationId,
    required String entity,
    required String entityId,
    required String operation,
    required int entityVersion,
    required Map<String, Object?> payload,
    required String updatedAt,
  }) =>
      enqueueOutbox(
        database,
        organizationId: organizationId,
        entity: entity,
        entityId: entityId,
        operation: operation,
        entityVersion: entityVersion,
        payload: payload,
        updatedAt: updatedAt,
      );

  Future<List<Map<String, Object?>>> pending(String organizationId) async {
    final rows = await database.customSelect(
      '''
      SELECT * FROM cola_sincronizacion
      WHERE organizacion_id = ? AND estado = 'pendiente'
      ORDER BY rowid
      ''',
      variables: [Variable<String>(organizationId)],
    ).get();
    return List.unmodifiable(rows.map((row) => row.data));
  }

  Future<List<Map<String, Object?>>> conflicts(String organizationId) async {
    final rows = await database.customSelect(
      '''
      SELECT * FROM conflictos_sincronizacion
      WHERE organizacion_id = ? AND estado_resolucion = 'pendiente'
      ORDER BY fecha_actualizacion, id_operacion
      ''',
      variables: [Variable<String>(organizationId)],
    ).get();
    return List.unmodifiable(rows.map((row) => row.data));
  }

  Future<Map<String, Object?>?> checkpoint(
    String organizationId,
    String clientId,
  ) async {
    final rows = await database.customSelect(
      '''
      SELECT * FROM puntos_control_sincronizacion
      WHERE organizacion_id = ? AND cliente_id = ?
      ''',
      variables: [
        Variable<String>(organizationId),
        Variable<String>(clientId),
      ],
    ).get();
    return rows.isEmpty ? null : rows.single.data;
  }

  Future<String> recordLocalConflict({
    required String organizationId,
    required String operationId,
    required int serverVersion,
    required Map<String, Object?> serverPayload,
  }) async {
    final now = utcNowIso();
    await database.transaction(() async {
      final operation = await database.customSelect(
        '''
        SELECT * FROM cola_sincronizacion
        WHERE organizacion_id = ? AND id_operacion = ?
        ''',
        variables: [
          Variable<String>(organizationId),
          Variable<String>(operationId),
        ],
      ).getSingle();
      final entity = operation.read<String>('entidad');
      final table = _tableFor(entity);
      final entityId = operation.read<String>('entidad_id');
      final localPayload = operation.read<String>('payload_json');
      final local = await database.customSelect(
        '''
        SELECT version FROM $table
        WHERE organizacion_id = ? AND id = ?
        ''',
        variables: [
          Variable<String>(organizationId),
          Variable<String>(entityId),
        ],
      ).getSingle();
      await database.customStatement(
        '''
        UPDATE cola_sincronizacion
        SET estado = 'conflicto', fecha_actualizacion = ?, version = version + 1
        WHERE organizacion_id = ? AND id_operacion = ?
        ''',
        [now, organizationId, operationId],
      );
      await database.customStatement(
        '''
        UPDATE $table
        SET estado_sincronizacion = 'conflicto',
            fecha_actualizacion = ?
        WHERE organizacion_id = ? AND id = ?
        ''',
        [now, organizationId, entityId],
      );
      await database.customStatement(
        '''
        INSERT INTO conflictos_sincronizacion (
          id_operacion, organizacion_id, entidad, entidad_id, version_local,
          version_servidor, estado_resolucion, payload_local_json,
          payload_servidor_json, estado_sincronizacion, fecha_actualizacion,
          version
        ) VALUES (?, ?, ?, ?, ?, ?, 'pendiente', ?, ?, 'conflicto', ?, 1)
        ON CONFLICT(id_operacion) DO UPDATE SET
          version_servidor = excluded.version_servidor,
          payload_servidor_json = excluded.payload_servidor_json,
          fecha_actualizacion = excluded.fecha_actualizacion,
          version = conflictos_sincronizacion.version + 1
        ''',
        [
          operationId,
          organizationId,
          entity,
          entityId,
          local.read<int>('version'),
          serverVersion,
          localPayload,
          ApiDtoMapper.canonicalJson(serverPayload),
          now,
        ],
      );
    });
    return operationId;
  }

  static String _tableFor(String entity) {
    const tables = {
      'productores',
      'parcelas',
      'lotes_cultivo',
      'insumos_agricolas',
      'actividades_agricolas',
      'insumos_actividad',
      'movimientos_inventario',
    };
    if (!tables.contains(entity)) {
      throw ArgumentError.value(
          entity, 'entity', 'Entidad fuera de allow-list');
    }
    return entity;
  }
}

final class SyncRepository {
  const SyncRepository(this.dao);

  final SyncDao dao;

  Future<List<Map<String, Object?>>> operacionesPendientes(
    String organizationId,
  ) =>
      dao.pending(organizationId);

  Future<List<Map<String, Object?>>> conflictosPendientes(
    String organizationId,
  ) =>
      dao.conflicts(organizationId);

  Future<void> guardarPuntoControl({
    required String organizationId,
    required String clientId,
    required String cursor,
  }) async {
    if (cursor.trim().isEmpty) {
      throw ArgumentError.value(cursor, 'cursor', 'No puede estar vacío');
    }
    final previous = await dao.checkpoint(organizationId, clientId);
    final oldCursor = previous?['cursor'];
    final oldNumber = oldCursor is String ? int.tryParse(oldCursor) : null;
    final newNumber = int.tryParse(cursor);
    if (oldNumber != null && newNumber != null && newNumber < oldNumber) {
      throw StateError('El punto de control no puede retroceder');
    }
    final now = utcNowIso();
    await dao.database.transaction(() async {
      await dao.database.customStatement(
        '''
        INSERT INTO puntos_control_sincronizacion (
          organizacion_id, cliente_id, cursor, estado_sincronizacion,
          fecha_actualizacion, version
        ) VALUES (?, ?, ?, 'sincronizado', ?, 1)
        ON CONFLICT(organizacion_id, cliente_id) DO UPDATE SET
          cursor = excluded.cursor,
          estado_sincronizacion = 'sincronizado',
          fecha_actualizacion = excluded.fecha_actualizacion,
          version = puntos_control_sincronizacion.version + 1
        ''',
        [organizationId, clientId, cursor, now],
      );
    });
  }

  Future<void> marcarSincronizada({
    required String organizationId,
    required String operationId,
  }) async {
    final operation = await dao.database.customSelect(
      '''
      SELECT entidad, entidad_id FROM cola_sincronizacion
      WHERE organizacion_id = ? AND id_operacion = ?
      ''',
      variables: [
        Variable<String>(organizationId),
        Variable<String>(operationId),
      ],
    ).getSingle();
    final entity = operation.read<String>('entidad');
    final table = SyncDao._tableFor(entity);
    final now = utcNowIso();
    await dao.database.transaction(() async {
      await dao.database.customStatement(
        '''
        UPDATE cola_sincronizacion
        SET estado = 'sincronizado', fecha_actualizacion = ?, version = version + 1
        WHERE organizacion_id = ? AND id_operacion = ? AND estado = 'pendiente'
        ''',
        [now, organizationId, operationId],
      );
      await dao.database.customStatement(
        '''
        UPDATE $table
        SET estado_sincronizacion = 'sincronizado',
            fecha_actualizacion = ?
        WHERE organizacion_id = ? AND id = ?
          AND NOT EXISTS (
            SELECT 1 FROM cola_sincronizacion c
            WHERE c.organizacion_id = $table.organizacion_id
              AND c.entidad_id = $table.id AND c.entidad = ?
              AND c.estado IN ('pendiente', 'conflicto')
          )
        ''',
        [
          now,
          organizationId,
          operation.read<String>('entidad_id'),
          entity,
        ],
      );
    });
  }

  Future<void> registrarIntento({
    required String organizationId,
    required String operationId,
  }) async {
    await dao.database.customStatement(
      '''
      UPDATE cola_sincronizacion
      SET intentos = intentos + 1, fecha_actualizacion = ?,
          version = version + 1
      WHERE organizacion_id = ? AND id_operacion = ? AND estado = 'pendiente'
      ''',
      [utcNowIso(), organizationId, operationId],
    );
  }

  Map<String, Object?> aDtoApi(Map<String, Object?> operation) =>
      ApiDtoMapper.syncOperation(operation);
}
