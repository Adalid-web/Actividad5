import 'package:drift/drift.dart';

import 'database.dart';
import 'database_ids.dart';
import 'database_values.dart';
import 'dto_mapper.dart';
import 'sync_dao.dart';

final class FarmDao {
  FarmDao(this.database) : _sync = SyncDao(database);

  final AgroDatabase database;
  final SyncDao _sync;

  Future<String> guardarProductor({
    required String organizationId,
    required String nombreCompleto,
    String? telefono,
    String comunidad = '',
    String? id,
    int? expectedVersion,
    String? usuarioId,
  }) =>
      _save(
        organizationId: organizationId,
        entity: 'productores',
        id: id,
        expectedVersion: expectedVersion,
        userId: usuarioId,
        fields: {
          'nombre_completo': nombreCompleto,
          'telefono': telefono,
          'comunidad': comunidad,
        },
      );

  Future<void> eliminarProductor({
    required String organizationId,
    required String id,
    required int expectedVersion,
    String? usuarioId,
  }) =>
      eliminarRegistro(
          entidad: 'productores',
          organizationId: organizationId,
          id: id,
          expectedVersion: expectedVersion,
          usuarioId: usuarioId);

  Future<void> eliminarRegistro({
    required String entidad,
    required String organizationId,
    required String id,
    required int expectedVersion,
    String? usuarioId,
  }) async {
    final tabla = _tableFor(entidad);
    const dependencias = <String, Map<String, String>>{
      'productores': {'parcelas': 'productor_id'},
      'parcelas': {
        'lotes_cultivo': 'parcela_id',
        'actividades_agricolas': 'parcela_id'
      },
      'lotes_cultivo': {'actividades_agricolas': 'lote_cultivo_id'},
      'insumos_agricolas': {
        'insumos_actividad': 'insumo_id',
        'movimientos_inventario': 'insumo_id'
      },
      'actividades_agricolas': {'insumos_actividad': 'actividad_id'},
    };
    final ahora = utcNowIso();
    await database.transaction(() async {
      final fila = await database.customSelect(
        'SELECT version FROM $tabla WHERE organizacion_id=? AND id=? AND eliminado=0',
        variables: [Variable(organizationId), Variable(id)],
      ).getSingleOrNull();
      if (fila == null || fila.read<int>('version') != expectedVersion) {
        throw StateError('El registro cambió; vuelve a cargarlo.');
      }
      for (final dependencia in (dependencias[tabla] ?? {}).entries) {
        final filtro = dependencia.key == 'movimientos_inventario'
            ? ''
            : 'AND eliminado=0';
        final hijo = await database.customSelect(
          'SELECT id FROM ${dependencia.key} WHERE organizacion_id=? AND ${dependencia.value}=? $filtro LIMIT 1',
          variables: [Variable(organizationId), Variable(id)],
        ).getSingleOrNull();
        if (hijo != null) {
          throw StateError('El registro tiene dependencias activas.');
        }
      }
      await database.customStatement(
        "UPDATE $tabla SET eliminado=1, estado_sincronizacion='pendiente', fecha_actualizacion=?, version=version+1 WHERE organizacion_id=? AND id=? AND version=?",
        [ahora, organizationId, id, expectedVersion],
      );
      await _sync.enqueue(
        organizationId: organizationId,
        entity: entidad,
        entityId: id,
        operation: 'eliminar',
        entityVersion: expectedVersion + 1,
        payload: {},
        updatedAt: ahora,
      );
      await appendLocalAudit(
        database,
        organizationId: organizationId,
        userId: usuarioId,
        eventType: 'registro_eliminado_local',
        entity: entidad,
        entityId: id,
        details: {'entidadId': id, 'version': expectedVersion + 1},
        updatedAt: ahora,
      );
    });
  }

  Future<String> guardarParcela({
    required String organizationId,
    required String productorId,
    required String nombre,
    required double superficieHa,
    String ubicacion = '',
    String? id,
    int? expectedVersion,
    String? usuarioId,
  }) =>
      _save(
        organizationId: organizationId,
        entity: 'parcelas',
        id: id,
        expectedVersion: expectedVersion,
        userId: usuarioId,
        fields: {
          'productor_id': productorId,
          'nombre': nombre,
          'superficie_ha': superficieHa,
          'ubicacion': ubicacion,
        },
      );

  Future<String> guardarLoteCultivo({
    required String organizationId,
    required String parcelaId,
    required String cultivo,
    required String fechaSiembraUtc,
    String variedad = '',
    String? fechaCosechaUtc,
    String estadoCultivo = 'planificado',
    String? id,
    int? expectedVersion,
    String? usuarioId,
  }) {
    _requireUtcIso(fechaSiembraUtc, 'fechaSiembraUtc');
    if (fechaCosechaUtc != null) {
      _requireUtcIso(fechaCosechaUtc, 'fechaCosechaUtc');
    }
    return _save(
      organizationId: organizationId,
      entity: 'lotes_cultivo',
      id: id,
      expectedVersion: expectedVersion,
      userId: usuarioId,
      fields: {
        'parcela_id': parcelaId,
        'cultivo': cultivo,
        'variedad': variedad,
        'fecha_siembra': fechaSiembraUtc,
        'fecha_cosecha': fechaCosechaUtc,
        'estado_cultivo': estadoCultivo,
      },
    );
  }

  Future<String> guardarInsumo({
    required String organizationId,
    required String nombre,
    required String categoria,
    required String unidadMedidaId,
    double stockMinimo = 0,
    String? id,
    int? expectedVersion,
    String? usuarioId,
  }) =>
      _save(
        organizationId: organizationId,
        entity: 'insumos_agricolas',
        id: id,
        expectedVersion: expectedVersion,
        userId: usuarioId,
        fields: {
          'nombre': nombre,
          'categoria': categoria,
          'unidad_medida_id': unidadMedidaId,
          'stock_minimo': stockMinimo,
        },
      );

  Future<String> guardarActividad({
    required String organizationId,
    required String parcelaId,
    required String titulo,
    required String fechaProgramadaUtc,
    String? loteCultivoId,
    String descripcion = '',
    String estadoActividad = 'pendiente',
    String? id,
    int? expectedVersion,
    String? usuarioId,
  }) {
    _requireUtcIso(fechaProgramadaUtc, 'fechaProgramadaUtc');
    return _save(
      organizationId: organizationId,
      entity: 'actividades_agricolas',
      id: id,
      expectedVersion: expectedVersion,
      userId: usuarioId,
      fields: {
        'parcela_id': parcelaId,
        'lote_cultivo_id': loteCultivoId,
        'titulo': titulo,
        'descripcion': descripcion,
        'fecha_programada': fechaProgramadaUtc,
        'estado_actividad': estadoActividad,
      },
    );
  }

  Future<String> guardarInsumoActividad({
    required String organizationId,
    required String actividadId,
    required String insumoId,
    required double cantidad,
    String? id,
    int? expectedVersion,
    String? usuarioId,
  }) =>
      _save(
        organizationId: organizationId,
        entity: 'insumos_actividad',
        id: id,
        expectedVersion: expectedVersion,
        userId: usuarioId,
        fields: {
          'actividad_id': actividadId,
          'insumo_id': insumoId,
          'cantidad': cantidad,
        },
      );

  Future<String> _save({
    required String organizationId,
    required String entity,
    required Map<String, Object?> fields,
    required String? id,
    required int? expectedVersion,
    required String? userId,
  }) async {
    final table = _tableFor(entity);
    final recordId = id ?? newUuidV4();
    final now = utcNowIso();
    return database.transaction(() async {
      final matches = await database.customSelect(
        'SELECT version FROM $table WHERE organizacion_id = ? AND id = ?',
        variables: [
          Variable<String>(organizationId),
          Variable<String>(recordId),
        ],
      ).get();
      final isCreate = matches.isEmpty;
      if (isCreate && expectedVersion != null) {
        throw StateError('No existe la versión local esperada');
      }
      if (!isCreate &&
          (expectedVersion == null ||
              expectedVersion != matches.single.read<int>('version'))) {
        throw StateError(
            'La versión local cambió; vuelve a cargar el registro');
      }
      final columns = fields.keys.toList(growable: false);
      if (isCreate) {
        final names = [
          'id',
          'organizacion_id',
          ...columns,
          'estado_sincronizacion',
          'fecha_actualizacion',
          'version',
        ];
        await database.customStatement(
          'INSERT INTO $table (${names.join(', ')}) '
          'VALUES (${List.filled(names.length, '?').join(', ')})',
          [
            recordId,
            organizationId,
            ...fields.values,
            'pendiente',
            now,
            1,
          ],
        );
      } else {
        final sets = [
          ...columns.map((column) => '$column = ?'),
          "estado_sincronizacion = 'pendiente'",
          'fecha_actualizacion = ?',
          'version = version + 1',
        ];
        await database.customStatement(
          'UPDATE $table SET ${sets.join(', ')} '
          'WHERE organizacion_id = ? AND id = ? AND version = ?',
          [
            ...fields.values,
            now,
            organizationId,
            recordId,
            expectedVersion,
          ],
        );
      }
      final saved = await database.customSelect(
        'SELECT * FROM $table WHERE organizacion_id = ? AND id = ?',
        variables: [
          Variable<String>(organizationId),
          Variable<String>(recordId),
        ],
      ).getSingle();
      final dto = ApiDtoMapper.toApiDto(entity, saved.data);
      await _sync.enqueue(
        organizationId: organizationId,
        entity: entity,
        entityId: recordId,
        operation: isCreate ? 'crear' : 'actualizar',
        entityVersion: saved.read<int>('version'),
        payload: dto,
        updatedAt: now,
      );
      await appendLocalAudit(
        database,
        organizationId: organizationId,
        userId: userId,
        eventType:
            isCreate ? 'registro_creado_local' : 'registro_actualizado_local',
        entity: entity,
        entityId: recordId,
        details: {'entidadId': recordId, 'version': saved.read<int>('version')},
        updatedAt: now,
      );
      return recordId;
    });
  }

  static String _tableFor(String entity) {
    const tables = {
      'productores',
      'parcelas',
      'lotes_cultivo',
      'insumos_agricolas',
      'actividades_agricolas',
      'insumos_actividad',
    };
    if (!tables.contains(entity)) {
      throw ArgumentError.value(
          entity, 'entity', 'Entidad fuera de allow-list');
    }
    return entity;
  }

  static void _requireUtcIso(String value, String name) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null || !parsed.isUtc || !value.endsWith('Z')) {
      throw ArgumentError.value(value, name, 'Debe ser una fecha ISO-8601 UTC');
    }
  }
}

final class FarmRepository {
  FarmRepository(AgroDatabase database) : dao = FarmDao(database);

  final FarmDao dao;

  Future<String> guardarProductor({
    required String organizationId,
    required String nombreCompleto,
    String? telefono,
    String comunidad = '',
    String? id,
    int? expectedVersion,
    String? usuarioId,
  }) =>
      dao.guardarProductor(
        organizationId: organizationId,
        nombreCompleto: nombreCompleto,
        telefono: telefono,
        comunidad: comunidad,
        id: id,
        expectedVersion: expectedVersion,
        usuarioId: usuarioId,
      );

  Future<String> guardarParcela({
    required String organizationId,
    required String productorId,
    required String nombre,
    required double superficieHa,
    String ubicacion = '',
    String? id,
    int? expectedVersion,
    String? usuarioId,
  }) =>
      dao.guardarParcela(
        organizationId: organizationId,
        productorId: productorId,
        nombre: nombre,
        superficieHa: superficieHa,
        ubicacion: ubicacion,
        id: id,
        expectedVersion: expectedVersion,
        usuarioId: usuarioId,
      );

  Future<String> guardarLoteCultivo({
    required String organizationId,
    required String parcelaId,
    required String cultivo,
    required String fechaSiembraUtc,
    String variedad = '',
    String? fechaCosechaUtc,
    String estadoCultivo = 'planificado',
    String? id,
    int? expectedVersion,
    String? usuarioId,
  }) =>
      dao.guardarLoteCultivo(
        organizationId: organizationId,
        parcelaId: parcelaId,
        cultivo: cultivo,
        fechaSiembraUtc: fechaSiembraUtc,
        variedad: variedad,
        fechaCosechaUtc: fechaCosechaUtc,
        estadoCultivo: estadoCultivo,
        id: id,
        expectedVersion: expectedVersion,
        usuarioId: usuarioId,
      );

  Future<String> guardarActividad({
    required String organizationId,
    required String parcelaId,
    required String titulo,
    required String fechaProgramadaUtc,
    String? loteCultivoId,
    String descripcion = '',
    String estadoActividad = 'pendiente',
    String? id,
    int? expectedVersion,
    String? usuarioId,
  }) =>
      dao.guardarActividad(
        organizationId: organizationId,
        parcelaId: parcelaId,
        titulo: titulo,
        fechaProgramadaUtc: fechaProgramadaUtc,
        loteCultivoId: loteCultivoId,
        descripcion: descripcion,
        estadoActividad: estadoActividad,
        id: id,
        expectedVersion: expectedVersion,
        usuarioId: usuarioId,
      );
}
