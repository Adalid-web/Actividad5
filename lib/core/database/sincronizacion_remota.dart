import 'package:drift/drift.dart';

import 'database.dart';
import 'database_ids.dart';
import 'dto_mapper.dart';
import 'sync_dao.dart';

typedef ProgresoSincronizacion = void Function(
    int completados, int total, String fase);

typedef SolicitudRemota = Future<Object?> Function(String metodo, String ruta,
    [Object? cuerpo]);

/// Aplica cada página junto con su cursor. Los reintentos conservan el UUID
/// de la operación de origen y la confirmación solo ocurre tras un recibo.
final class SincronizacionRemota {
  SincronizacionRemota(
      this.db, this.organizacionId, this.clienteId, this.solicitar)
      : _dao = SyncDao(db);

  final AgroDatabase db;
  final String organizacionId;
  final String clienteId;
  final SolicitudRemota solicitar;
  final SyncDao _dao;
  Future<void>? _ejecucion;

  static const _recursos = {
    'productores': 'productores',
    'parcelas': 'parcelas',
    'lotesCultivo': 'lotes_cultivo',
    'insumosAgricolas': 'insumos_agricolas',
    'actividadesAgricolas': 'actividades_agricolas',
    'insumosActividad': 'insumos_actividad',
  };

  Future<void> sincronizar(
          {ProgresoSincronizacion? onProgress, bool reconciliar = false}) =>
      _ejecucion ??= _sincronizar(onProgress, reconciliar)
          .whenComplete(() => _ejecucion = null);

  Future<void> _sincronizar(
      ProgresoSincronizacion? onProgress, bool reconciliar) async {
    onProgress?.call(0, 0, 'Consultando servidor');
    final punto = await _dao.checkpoint(organizacionId, clienteId);
    var cursor = punto == null || reconciliar
        ? await _inicializar()
        : int.parse(punto['cursor']! as String);

    final pendientes = await _dao.pending(organizacionId);
    var completados = 0;
    onProgress?.call(0, pendientes.length, 'Enviando cambios');
    Object? errorEnvio;
    StackTrace? trazaEnvio;
    try {
      for (final fila in pendientes) {
        final entidad = fila['entidad']! as String;
        final id = fila['entidad_id']! as String;
        if (await _operacionLocal(entidad, id, 'conflicto') != null) {
          onProgress?.call(
              ++completados, pendientes.length, 'Revisando cambios');
          continue;
        }
        final operacionId = fila['id_operacion']! as String;
        await SyncRepository(_dao).registrarIntento(
            organizationId: organizacionId, operationId: operacionId);
        final respuesta =
            _lista(await solicitar('POST', '/sincronizacion/push', {
          'clienteId': clienteId,
          'operaciones': [ApiDtoMapper.syncOperation(fila)],
        }));
        final recibo = _mapa(respuesta.single['recibo']);
        if (recibo['idOperacion'] != operacionId || recibo['entidadId'] != id) {
          throw const FormatException('La API devolvió un recibo inesperado.');
        }
        switch (recibo['estado']) {
          case 'aplicada':
            await SyncRepository(_dao).marcarSincronizada(
                organizationId: organizacionId, operationId: operacionId);
          case 'conflicto':
            final conflicto = _mapa(recibo['conflicto']);
            await _dao.recordLocalConflict(
                organizationId: organizacionId,
                operationId: operacionId,
                serverVersion: recibo['versionServidor']! as int,
                serverPayload: _mapa(conflicto['payloadServidor']));
          default:
            throw const FormatException(
                'Estado de sincronización desconocido.');
        }
        onProgress?.call(++completados, pendientes.length, 'Enviando cambios');
      }
    } catch (error, stack) {
      errorEnvio = error;
      trazaEnvio = stack;
    }

    // Un envío rechazado no debe ocultar las operaciones del equipo. El
    // pendiente permanece intacto y se vuelve a intentar en otro ciclo.
    onProgress?.call(completados, pendientes.length, 'Descargando cambios');
    while (true) {
      final ruta = Uri(path: '/sincronizacion/pull', queryParameters: {
        'clienteId': clienteId,
        'cursor': cursor.toString(),
        'limite': '100',
      });
      final cambios = _lista(await solicitar('GET', ruta.toString()));
      if (cambios.isEmpty) break;
      await _actualizarReferencias(cambios);
      final cursorFinal = await db.transaction(() async {
        var siguiente = cursor;
        for (final cambio in cambios) {
          final cursorCambio = cambio['cursor']! as int;
          if (cursorCambio <= siguiente) {
            throw const FormatException(
                'La página contiene cursores fuera de orden.');
          }
          siguiente = cursorCambio;
          if (cambio['estado'] == 'conflicto') continue;
          final entidadApi = cambio['entidad']! as String;
          final entidad = entidadApi == 'movimientosInventario'
              ? 'movimientos_inventario'
              : _recursos[entidadApi];
          if (entidad == null) {
            throw FormatException('Entidad desconocida: $entidadApi');
          }
          final recurso = _mapa(cambio['resultado']);
          await _aplicarRecurso(entidad, recurso);
        }
        await _guardarCursor(siguiente);
        return siguiente;
      });
      cursor = cursorFinal;
    }
    if (errorEnvio != null) {
      Error.throwWithStackTrace(errorEnvio, trazaEnvio!);
    }
  }

  Future<int> _inicializar() async {
    final respuesta = _mapa(await solicitar('GET', '/sincronizacion/inicial'));
    final cursor = respuesta['cursor']! as int;
    final recursos = _mapa(respuesta['recursos']);
    await db.transaction(() async {
      await _guardarReferencias(respuesta);
      for (final recurso in _recursos.entries) {
        for (final fila in _lista(recursos[recurso.key])) {
          await _aplicarRecurso(recurso.value, fila);
        }
      }
      final movimientos = _lista(respuesta['movimientos']);
      // Una compensación referencia una fila original.
      for (final esReversion in [false, true]) {
        for (final movimiento in movimientos.where(
            (m) => (m['movimientoRevertidoId'] != null) == esReversion)) {
          await _aplicarRecurso('movimientos_inventario', {
            'id': movimiento['id'],
            'datos': {'movimiento': movimiento},
            'fechaActualizacion': movimiento['fechaEvento'],
            'version': 1,
          });
        }
      }
      await _guardarCursor(cursor);
    });
    return cursor;
  }

  Future<void> _actualizarReferencias(
      List<Map<String, Object?>> cambios) async {
    for (final cambio in cambios.where((c) => c['estado'] == 'aplicada')) {
      final (String tabla, Object? id) = switch (cambio['entidad']) {
        'movimientosInventario' => (
            'usuarios',
            _mapa(_mapa(_mapa(cambio['resultado'])['datos'])['movimiento'])[
                'usuarioId'],
          ),
        'insumosAgricolas' => (
            'unidades_medida',
            _mapa(_mapa(cambio['resultado'])['datos'])['unidadMedidaId'],
          ),
        _ => ('', null),
      };
      if (id is! String) continue;
      final referencia = await db.customSelect(
        'SELECT id FROM $tabla WHERE organizacion_id=? AND id=?',
        variables: [Variable(organizacionId), Variable(id)],
      ).getSingleOrNull();
      if (referencia == null) {
        final respuesta =
            _mapa(await solicitar('GET', '/sincronizacion/inicial'));
        await db.transaction(() => _guardarReferencias(respuesta));
        return;
      }
    }
  }

  Future<void> _guardarReferencias(Map<String, Object?> respuesta) async {
    final ahora = utcNowIso();
    for (final unidad in _lista(respuesta['unidades'])) {
      await _guardar('unidades_medida', {
        'id': unidad['id'],
        'nombre': unidad['nombre'],
        'abreviatura': unidad['abreviatura'],
        'fecha_actualizacion': ahora,
      });
    }
    for (final usuario in _lista(respuesta['usuarios'])) {
      await _guardar('usuarios', {
        'id': usuario['id'],
        'nombre_completo': usuario['nombreCompleto'],
        'correo': usuario['correo'],
        'activo': usuario['activo'] == false ? 0 : 1,
        'fecha_actualizacion': ahora,
      });
    }
  }

  Future<void> _aplicarRecurso(
      String entidad, Map<String, Object?> recurso) async {
    if (entidad == 'movimientos_inventario') {
      final datos = _mapa(recurso['datos']);
      final version = datos['versionInsumo'];
      if (version is int) {
        final insumo = _mapa(datos['movimiento'])['insumoId']! as String;
        if (await _operacionLocal('insumos_agricolas', insumo, 'pendiente') ==
                null &&
            await _operacionLocal('insumos_agricolas', insumo, 'conflicto') ==
                null) {
          await db.customStatement(
            'UPDATE insumos_agricolas SET version=? WHERE organizacion_id=? '
            'AND id=? AND version<?',
            [version, organizacionId, insumo, version],
          );
        }
      }
    }
    final id = recurso['id']! as String;
    final version = recurso['version']! as int;
    final existente = await db.customSelect(
      'SELECT version FROM $entidad WHERE organizacion_id=? AND id=?',
      variables: [Variable(organizacionId), Variable(id)],
    ).getSingleOrNull();
    if (existente != null && existente.read<int>('version') >= version) return;
    // El push detecta versiones divergentes. Mientras la edición permanezca
    // pendiente o en conflicto, conserva la copia local.
    if (await _operacionLocal(entidad, id, 'pendiente') != null ||
        await _operacionLocal(entidad, id, 'conflicto') != null) {
      return;
    }

    final fila = {
      ...ApiDtoMapper.desdeRecurso(entidad, organizacionId, recurso),
      if (tablasConBaja.contains(entidad))
        'eliminado': recurso['eliminado'] == true ? 1 : 0,
    };
    // SQLite representa los opcionales de texto como cadenas vacías.
    for (final campo in [
      'comunidad',
      'ubicacion',
      'variedad',
      'descripcion',
      'motivo'
    ]) {
      if (fila.containsKey(campo) && fila[campo] == null) fila[campo] = '';
    }
    await _guardar(entidad, fila);
  }

  Future<QueryRow?> _operacionLocal(String entidad, String id, String estado) =>
      db.customSelect(
        'SELECT id_operacion FROM cola_sincronizacion WHERE organizacion_id=? '
        'AND entidad=? AND entidad_id=? AND estado=? LIMIT 1',
        variables: [
          Variable(organizacionId),
          Variable(entidad),
          Variable(id),
          Variable(estado),
        ],
      ).getSingleOrNull();

  Future<void> _guardar(String tabla, Map<String, Object?> fila) async {
    final valores = {
      ...fila,
      'organizacion_id': organizacionId,
      'estado_sincronizacion': 'sincronizado',
    };
    final columnas = valores.keys;
    final marcadores = List.filled(columnas.length, '?').join(',');
    final actualizar = columnas
        .where((c) => c != 'id' && c != 'organizacion_id')
        .map((c) => '$c=excluded.$c')
        .join(',');
    await db.customStatement(
      'INSERT INTO $tabla (${columnas.join(',')}) VALUES ($marcadores) '
      'ON CONFLICT(organizacion_id,id) DO UPDATE SET $actualizar',
      valores.values.toList(),
    );
  }

  Future<void> _guardarCursor(int cursor) =>
      SyncRepository(_dao).guardarPuntoControl(
        organizationId: organizacionId,
        clientId: clienteId,
        cursor: cursor.toString(),
      );

  static Map<String, Object?> _mapa(Object? valor) =>
      Map<String, Object?>.from(valor! as Map);

  static List<Map<String, Object?>> _lista(Object? valor) =>
      (valor! as List).map(_mapa).toList();
}
