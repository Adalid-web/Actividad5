import 'package:drift/drift.dart';

import '../database/agro_persistence.dart';
import '../database/sincronizacion_remota.dart';
import '../models/agro_models.dart';
import 'mock_data.dart';

class DatosLocales {
  DatosLocales(this.db,
      {String? organizacionRemota,
      String? usuarioRemoto,
      this.rolesRemotos,
      this.sincronizarRemoto})
      : idOrganizacion = organizacionRemota ?? org,
        idUsuario = usuarioRemoto ?? usuario;
  final String idOrganizacion;
  final String idUsuario;
  final List<String>? rolesRemotos;
  final Future<void> Function({ProgresoSincronizacion? onProgress})?
      sincronizarRemoto;
  ProgresoSincronizacion? onSyncProgress;
  final AgroDatabase db;
  static const org = SyntheticSeedIds.organization;
  static const usuario = SyntheticSeedIds.user;
  static const tablas = [
    'organizaciones',
    'productores',
    'parcelas',
    'lotes_cultivo',
    'insumos_agricolas',
    'actividades_agricolas',
    'movimientos_inventario',
    'usuarios',
  ];
  final modulos = <int, CatalogModule>{};
  final archivados = <int, List<CatalogItem>>{};
  bool get puedeConsultarArchivados =>
      rolesRemotos == null ||
      rolesRemotos!.any((r) => r == 'propietario' || r == 'administrador');
  final opciones = <int, Map<String, String>>{};
  final alertas =
      <({String nombre, double saldo, double minimo, String unidad})>[];
  int pendientes = 0;
  int conflictos = 0;
  final cantidades = <String, int>{};
  final reversibles = <CatalogItem, String>{};
  int contar(SyncState estado) => modulos.values
      .expand((m) => m.items)
      .where((e) => e.state == estado)
      .length;

  // La UI y la cola local respetan el último rol confirmado. El servidor
  // vuelve a autorizar cada operación antes de aceptar la sincronización.
  bool puedeGestionarCatalogo(int indice, {String accion = 'crear'}) {
    if (rolesRemotos == null) return true;
    if (rolesRemotos!.any((r) => r == 'propietario' || r == 'administrador')) {
      return indice >= 1 && indice <= 6;
    }
    if (indice != 5) return false;
    if (rolesRemotos!.contains('tecnico')) return true;
    return rolesRemotos!.contains('productor') && accion == 'crear';
  }

  Future<void> revertir(CatalogItem item) async {
    if (!puedeGestionarCatalogo(6)) throw StateError('Acceso denegado');
    await InventoryDao(db).revertirMovimiento(
        organizationId: idOrganizacion,
        movimientoId: reversibles[item]!,
        usuarioId: idUsuario);
    await cargar();
  }

  String organizacion = '';
  String nombre = '';
  List<String> roles = [];

  Future<List<QueryRow>> consultar(String sql) =>
      db.customSelect(sql, variables: [Variable<String>(idOrganizacion)]).get();

  Future<void> cargar() async {
    organizacion =
        (await consultar('SELECT nombre FROM organizaciones WHERE id=?'))
            .single
            .read('nombre');
    roles = rolesRemotos ??
        (await db.customSelect('''
      SELECT r.nombre FROM miembros_organizacion m
      JOIN miembros_roles mr ON mr.organizacion_id=m.organizacion_id AND mr.miembro_id=m.id
      JOIN roles r ON r.organizacion_id=m.organizacion_id AND r.id=mr.rol_id
      WHERE m.organizacion_id=? AND m.usuario_id=? AND m.activo=1
    ''', variables: [Variable(idOrganizacion), Variable(idUsuario)]).get())
            .map((r) => r.read<String>('nombre'))
            .toList();
    final cola = await SyncDao(db).pending(idOrganizacion);
    pendientes = cola.length;
    conflictos = (await SyncDao(db).conflicts(idOrganizacion)).length;
    cantidades.clear();
    reversibles.clear();
    for (final op in cola) {
      final entidad = op['entidad']! as String;
      cantidades[entidad] = (cantidades[entidad] ?? 0) + 1;
    }
    final unidades = await consultar(
        'SELECT id,abreviatura FROM unidades_medida WHERE organizacion_id=?');
    opciones[0] = {
      for (final u in unidades)
        u.read<String>('id'): u.read<String>('abreviatura')
    };
    alertas.clear();
    archivados.clear();
    for (var i = 1; i <= 7; i++) {
      final plantilla = MockData.modules[i]!;
      final filas = await consultar(
          'SELECT * FROM ${tablas[i]} WHERE organizacion_id=? ${i <= 5 && !puedeConsultarArchivados ? 'AND eliminado=0' : ''} ORDER BY fecha_actualizacion DESC');
      final items = <CatalogItem>[];
      final bajas = <CatalogItem>[];
      final revertidos = i == 6
          ? filas.map((f) => f.data['movimiento_revertido_id']).toSet()
          : const <Object?>{};
      opciones[i] = {};
      for (final fila in filas) {
        final d = fila.data;
        final id = fila.read<String>('id');
        final baja = i <= 5 && d['eliminado'] == 1;
        String texto(String campo) => d[campo]?.toString() ?? '';
        String relacionado(int tabla, String campo) =>
            opciones[tabla]?[texto(campo)] ?? '';
        final (titulo, sub, detalle) = switch (i) {
          1 => (
              texto('nombre_completo'),
              texto('comunidad'),
              texto('telefono')
            ),
          2 => (
              texto('nombre'),
              relacionado(1, 'productor_id'),
              '${texto("superficie_ha")} ha · ${texto("ubicacion")}'
            ),
          3 => (
              texto('cultivo'),
              relacionado(2, 'parcela_id'),
              texto('variedad')
            ),
          4 => (
              texto('nombre'),
              texto('categoria'),
              relacionado(0, 'unidad_medida_id')
            ),
          5 => (
              texto('titulo'),
              relacionado(2, 'parcela_id'),
              texto('descripcion')
            ),
          6 => (
              relacionado(4, 'insumo_id'),
              '${texto("tipo_movimiento")} · ${texto("cantidad")}',
              texto('motivo')
            ),
          _ => (
              texto('nombre_completo'),
              texto('correo'),
              id == idUsuario ? roles.join(', ') : 'Usuario local'
            ),
        };
        if (i == 7 && id == idUsuario) nombre = titulo;
        var info = detalle;
        if (i == 4) {
          final saldo = await InventoryDao(db).saldo(idOrganizacion, id);
          final minimo = fila.read<double>('stock_minimo');
          info = 'Saldo: $saldo $detalle · Mínimo: $minimo';
          if (!baja && saldo <= minimo) {
            alertas.add((
              nombre: titulo,
              saldo: saldo,
              minimo: minimo,
              unidad: detalle
            ));
          }
        }
        if (!baja) opciones[i]![id] = titulo;
        (baja ? bajas : items).add(CatalogItem(
            id: id,
            version: d['version'] as int?,
            campos: Map.unmodifiable(d),
            title: titulo,
            subtitle: sub,
            detail: info,
            tag: baja ? 'Dado de baja' : plantilla.title,
            icon: plantilla.icon,
            state: switch (d['estado_sincronizacion']) {
              'sincronizado' => SyncState.synced,
              'solo_local' => SyncState.localOnly,
              _ => SyncState.pending,
            }));
      }
      if (i == 6) {
        for (var j = 0; j < filas.length; j++) {
          final id = filas[j].read<String>('id');
          if (!revertidos.contains(id) &&
              filas[j].data['movimiento_revertido_id'] == null) {
            reversibles[items[j]] = id;
          }
        }
      }
      if (bajas.isNotEmpty) archivados[i] = bajas;
      modulos[i] = CatalogModule(
          title: plantilla.title,
          description: plantilla.description,
          icon: plantilla.icon,
          addLabel: plantilla.addLabel,
          items: items,
          searchHint: plantilla.searchHint);
    }
  }

  Future<void> eliminarProductor(CatalogItem item) => eliminarRegistro(1, item);

  Future<void> eliminarRegistro(int indice, CatalogItem item) async {
    if (!puedeGestionarCatalogo(indice, accion: 'eliminar')) {
      throw StateError('Acceso denegado');
    }
    await FarmDao(db).eliminarRegistro(
      entidad: tablas[indice],
      organizationId: idOrganizacion,
      id: item.id!,
      expectedVersion: item.version!,
      usuarioId: idUsuario,
    );
    await cargar();
  }

  Future<void> editarProductor(CatalogItem anterior, String nombre,
      String comunidad, String telefono) async {
    if (!puedeGestionarCatalogo(1, accion: 'editar')) {
      throw StateError('Acceso denegado');
    }
    await FarmDao(db).guardarProductor(
      organizationId: idOrganizacion,
      nombreCompleto: nombre,
      comunidad: comunidad,
      telefono: telefono.isEmpty ? null : telefono,
      id: anterior.id!,
      expectedVersion: anterior.version!,
      usuarioId: idUsuario,
    );
    await cargar();
  }

  Future<void> agregar(
      int i, String titulo, String sub, String detalle, String? referencia,
      {CatalogItem? anterior}) async {
    if (!puedeGestionarCatalogo(i,
        accion: anterior == null ? 'crear' : 'editar')) {
      throw StateError('Acceso denegado');
    }
    final dao = FarmDao(db);
    final ahora = utcNowIso();
    double numero(String valor) {
      final n = double.tryParse(valor.replaceAll(',', '.'));
      if (n == null || !n.isFinite) {
        throw const FormatException('Ingrese una cantidad válida.');
      }
      return n;
    }

    switch (i) {
      case 1:
        await dao.guardarProductor(
            organizationId: idOrganizacion,
            id: anterior?.id,
            expectedVersion: anterior?.version,
            nombreCompleto: titulo,
            comunidad: sub,
            telefono: detalle.isEmpty ? null : detalle,
            usuarioId: idUsuario);
      case 2:
        await dao.guardarParcela(
            organizationId: idOrganizacion,
            id: anterior?.id,
            expectedVersion: anterior?.version,
            productorId: referencia!,
            nombre: titulo,
            ubicacion: sub,
            superficieHa: numero(detalle),
            usuarioId: idUsuario);
      case 3:
        await dao.guardarLoteCultivo(
            organizationId: idOrganizacion,
            id: anterior?.id,
            expectedVersion: anterior?.version,
            parcelaId: referencia!,
            cultivo: titulo,
            variedad: sub,
            fechaCosechaUtc: anterior?.campos['fecha_cosecha'] as String?,
            estadoCultivo:
                anterior?.campos['estado_cultivo'] as String? ?? 'planificado',
            fechaSiembraUtc: detalle.isEmpty
                ? ahora
                : DateTime.parse(detalle).toUtc().toIso8601String(),
            usuarioId: idUsuario);
      case 4:
        await dao.guardarInsumo(
            organizationId: idOrganizacion,
            id: anterior?.id,
            expectedVersion: anterior?.version,
            nombre: titulo,
            categoria: sub.isEmpty ? 'General' : sub,
            unidadMedidaId: referencia!,
            stockMinimo: detalle.isEmpty ? 0 : numero(detalle),
            usuarioId: idUsuario);
      case 5:
        await dao.guardarActividad(
            organizationId: idOrganizacion,
            id: anterior?.id,
            expectedVersion: anterior?.version,
            parcelaId: referencia!,
            titulo: titulo,
            descripcion: sub,
            loteCultivoId: anterior?.campos['parcela_id'] == referencia
                ? anterior?.campos['lote_cultivo_id'] as String?
                : null,
            estadoActividad:
                anterior?.campos['estado_actividad'] as String? ?? 'pendiente',
            fechaProgramadaUtc: detalle.isEmpty
                ? ahora
                : DateTime.parse(detalle).toUtc().toIso8601String(),
            usuarioId: idUsuario);
      case 6:
        await InventoryDao(db).registrarMovimiento(
            organizationId: idOrganizacion,
            insumoId: referencia!,
            tipoMovimiento: titulo.toLowerCase(),
            cantidad: numero(sub),
            motivo: detalle,
            usuarioId: idUsuario);
      case 7:
        if (sincronizarRemoto != null) {
          throw StateError('Los miembros se administran en el servidor.');
        }
        final id = newUuidV4();
        await db.transaction(() async {
          await db.customStatement(
              "INSERT INTO usuarios(id,organizacion_id,nombre_completo,correo,estado_sincronizacion,fecha_actualizacion) VALUES(?,?,?,?,'solo_local',?)",
              [id, idOrganizacion, titulo, sub, ahora]);
          final miembro = newUuidV4();
          await db.customStatement(
              "INSERT INTO miembros_organizacion(id,organizacion_id,usuario_id,estado_sincronizacion,fecha_actualizacion) VALUES(?,?,?,'solo_local',?)",
              [miembro, idOrganizacion, id, ahora]);
          await db.customStatement(
              "INSERT INTO miembros_roles(id,organizacion_id,miembro_id,rol_id,estado_sincronizacion,fecha_actualizacion) VALUES(?,?,?,?,'solo_local',?)",
              [
                newUuidV4(),
                idOrganizacion,
                miembro,
                SyntheticSeedIds.roleProducer,
                ahora
              ]);
        });
    }
    await cargar();
  }

  Future<void> sincronizar() async {
    final remoto = sincronizarRemoto;
    if (remoto != null) {
      try {
        await remoto(onProgress: onSyncProgress);
      } finally {
        await cargar();
      }
      return;
    }
    throw StateError(
        'Servidor sin configurar. Los cambios permanecen pendientes.');
  }
}
