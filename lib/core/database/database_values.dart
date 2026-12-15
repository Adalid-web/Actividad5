import 'package:drift/drift.dart';

import 'database.dart';
import 'database_ids.dart';
import 'dto_mapper.dart';

List<Variable> sqlVariables(Iterable<Object?> values) => values.map((value) {
      if (value is String) return Variable<String>(value);
      if (value is int) return Variable<int>(value);
      if (value is double) return Variable<double>(value);
      if (value is bool) return Variable<int>(value ? 1 : 0);
      if (value == null) return const Variable<String>(null);
      throw ArgumentError.value(value, 'value', 'Unsupported SQLite value');
    }).toList(growable: false);

Future<String> enqueueOutbox(
  AgroDatabase database, {
  required String organizationId,
  required String entity,
  required String entityId,
  required String operation,
  required int entityVersion,
  required Map<String, Object?> payload,
  required String updatedAt,
}) async {
  final payloadJson = ApiDtoMapper.canonicalJson(payload);
  final operationId = newUuidV4();
  await database.customStatement(
    '''
    INSERT OR IGNORE INTO cola_sincronizacion (
      id_operacion, organizacion_id, entidad, entidad_id, tipo_operacion,
      payload_json, hash_solicitud, estado, intentos, version_entidad,
      fecha_actualizacion
    ) VALUES (?, ?, ?, ?, ?, ?, ?, 'pendiente', 0, ?, ?)
    ''',
    [
      operationId,
      organizationId,
      entity,
      entityId,
      operation,
      payloadJson,
      ApiDtoMapper.sha256(payloadJson),
      entityVersion,
      updatedAt,
    ],
  );
  final row = await database.customSelect(
    '''
    SELECT id_operacion FROM cola_sincronizacion
    WHERE organizacion_id = ? AND entidad = ? AND entidad_id = ?
      AND version_entidad = ?
    ''',
    variables: sqlVariables([
      organizationId,
      entity,
      entityId,
      entityVersion,
    ]),
  ).getSingle();
  return row.read<String>('id_operacion');
}

Future<void> appendLocalAudit(
  AgroDatabase database, {
  required String organizationId,
  required String? userId,
  required String eventType,
  required String entity,
  required String entityId,
  required Map<String, Object?> details,
  required String updatedAt,
}) async {
  await database.customStatement(
    '''
    INSERT INTO eventos_auditoria (
      id, organizacion_id, usuario_id, tipo_evento, entidad, entidad_id,
      detalles_json, fecha_evento, estado_sincronizacion,
      fecha_actualizacion, version
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'solo_local', ?, 1)
    ''',
    [
      newUuidV4(),
      organizationId,
      userId,
      eventType,
      entity,
      entityId,
      ApiDtoMapper.canonicalJson(details),
      updatedAt,
      updatedAt,
    ],
  );
}
