import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;

/// Explicit API allow-lists; credentials, audit records and session tokens
/// deliberately have no mapping path.
abstract final class ApiDtoMapper {
  static const _fieldNames = <String, Map<String, String>>{
    'productores': {
      'id': 'id',
      'organizacion_id': 'organizacionId',
      'nombre_completo': 'nombreCompleto',
      'telefono': 'telefono',
      'comunidad': 'comunidad',
      'estado_sincronizacion': 'estadoSincronizacion',
      'fecha_actualizacion': 'fechaActualizacion',
      'version': 'version',
    },
    'parcelas': {
      'id': 'id',
      'organizacion_id': 'organizacionId',
      'productor_id': 'productorId',
      'nombre': 'nombre',
      'superficie_ha': 'superficieHa',
      'ubicacion': 'ubicacion',
      'estado_sincronizacion': 'estadoSincronizacion',
      'fecha_actualizacion': 'fechaActualizacion',
      'version': 'version',
    },
    'lotes_cultivo': {
      'id': 'id',
      'organizacion_id': 'organizacionId',
      'parcela_id': 'parcelaId',
      'cultivo': 'cultivo',
      'variedad': 'variedad',
      'fecha_siembra': 'fechaSiembra',
      'fecha_cosecha': 'fechaCosecha',
      'estado_cultivo': 'estadoCultivo',
      'estado_sincronizacion': 'estadoSincronizacion',
      'fecha_actualizacion': 'fechaActualizacion',
      'version': 'version',
    },
    'insumos_agricolas': {
      'id': 'id',
      'organizacion_id': 'organizacionId',
      'nombre': 'nombre',
      'categoria': 'categoria',
      'unidad_medida_id': 'unidadMedidaId',
      'stock_minimo': 'stockMinimo',
      'estado_sincronizacion': 'estadoSincronizacion',
      'fecha_actualizacion': 'fechaActualizacion',
      'version': 'version',
    },
    'actividades_agricolas': {
      'id': 'id',
      'organizacion_id': 'organizacionId',
      'parcela_id': 'parcelaId',
      'lote_cultivo_id': 'loteCultivoId',
      'titulo': 'titulo',
      'descripcion': 'descripcion',
      'fecha_programada': 'fechaProgramada',
      'estado_actividad': 'estadoActividad',
      'estado_sincronizacion': 'estadoSincronizacion',
      'fecha_actualizacion': 'fechaActualizacion',
      'version': 'version',
    },
    'insumos_actividad': {
      'id': 'id',
      'organizacion_id': 'organizacionId',
      'actividad_id': 'actividadId',
      'insumo_id': 'insumoId',
      'cantidad': 'cantidad',
      'estado_sincronizacion': 'estadoSincronizacion',
      'fecha_actualizacion': 'fechaActualizacion',
      'version': 'version',
    },
    'movimientos_inventario': {
      'id': 'id',
      'organizacion_id': 'organizacionId',
      'insumo_id': 'insumoId',
      'tipo_movimiento': 'tipoMovimiento',
      'cantidad': 'cantidad',
      'movimiento_revertido_id': 'movimientoRevertidoId',
      'usuario_id': 'usuarioId',
      'motivo': 'motivo',
      'estado_sincronizacion': 'estadoSincronizacion',
      'fecha_actualizacion': 'fechaActualizacion',
      'version': 'version',
    },
  };

  static Map<String, Object?> toApiDto(
    String entity,
    Map<String, Object?> row,
  ) {
    final names = _fieldNames[entity];
    if (names == null) {
      throw ArgumentError.value(entity, 'entity', 'Entidad no exportable');
    }
    return Map.unmodifiable({
      for (final entry in names.entries)
        if (row.containsKey(entry.key)) entry.value: row[entry.key],
    });
  }

  static Map<String, Object?> desdeRecurso(
      String entidad, String organizacionId, Map<String, Object?> recurso) {
    final campos = _fieldNames[entidad];
    if (campos == null) throw ArgumentError.value(entidad);
    final datos = recurso['datos'] as Map<String, dynamic>;
    final movimiento = datos['movimiento'];
    final valores = <String, Object?>{
      ...datos,
      if (movimiento is Map<String, dynamic>) ...movimiento,
      ...recurso,
      'organizacionId': organizacionId
    };
    final local = <String, Object?>{
      for (final campo in campos.entries)
        if (valores.containsKey(campo.value)) campo.key: valores[campo.value]
    };
    for (final campo in [
      'fecha_siembra',
      'fecha_cosecha',
      'fecha_programada',
      'fecha_actualizacion'
    ]) {
      final valor = local[campo];
      if (valor is String) {
        local[campo] =
            DateTime.parse(valor.length == 10 ? '${valor}T00:00:00Z' : valor)
                .toUtc()
                .toIso8601String();
      }
    }
    if (entidad == 'movimientos_inventario' &&
        local['movimiento_revertido_id'] != null) {
      local['tipo_movimiento'] = 'reversion';
    }
    return Map.unmodifiable(local);
  }

  static Map<String, Object?> syncOperation(Map<String, Object?> row) {
    final payload = jsonDecode(row['payload_json']! as String);
    if (payload is! Map<String, dynamic>) {
      throw const FormatException('El payload de sincronización no es objeto');
    }
    final entidad = row['entidad']! as String;
    final campos = _fieldNames[entidad];
    if (campos == null) throw const FormatException('Entidad no exportable');
    final datos = <String, Object?>{
      for (final campo in campos.values)
        if (!const {
          'id',
          'organizacionId',
          'estadoSincronizacion',
          'fechaActualizacion',
          'version'
        }.contains(campo))
          campo: payload[campo],
    };
    for (final fecha in ['fechaSiembra', 'fechaCosecha']) {
      if (datos[fecha] is String) {
        datos[fecha] = (datos[fecha] as String).split('T').first;
      }
    }
    return Map.unmodifiable({
      'versionBase': (row['version_entidad']! as int) - 1,
      'idOperacion': row['id_operacion'],
      'organizacionId': row['organizacion_id'],
      'entidad': entidad.replaceAllMapped(
          RegExp(r'_([a-z])'), (m) => m[1]!.toUpperCase()),
      'entidadId': row['entidad_id'],
      'tipoOperacion': row['tipo_operacion'],
      'payload': datos,
      'hashSolicitud': row['hash_solicitud'],
      'versionEntidad': row['version_entidad'],
    });
  }

  static String canonicalJson(Object? value) =>
      jsonEncode(_canonicalize(value));

  static String sha256(String value) =>
      crypto.sha256.convert(utf8.encode(value)).toString();

  static Object? _canonicalize(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => key.toString()).toList()..sort();
      return <String, Object?>{
        for (final key in keys) key: _canonicalize(value[key]),
      };
    }
    if (value is Iterable) {
      return value.map(_canonicalize).toList(growable: false);
    }
    return value;
  }
}
