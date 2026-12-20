import 'package:drift/drift.dart';

import '../database/agro_persistence.dart';
import 'datos_locales.dart';

/// Importación explícita de productores creados en la cuenta local.
/// Cada destino conserva un comprobante local para que los reintentos no
/// dupliquen fichas ni confirmen un registro antes del recibo remoto.
class TrasladoLocal {
  TrasladoLocal(this.origen, this.destino, this.organizacion, this.usuario);

  final DatosLocales origen;
  final AgroDatabase destino;
  final String organizacion;
  final String usuario;

  Future<List<QueryRow>> productoresPendientes() => origen.db.customSelect(
        """
        SELECT p.* FROM productores p
        WHERE p.organizacion_id=? AND p.eliminado=0
        AND EXISTS (SELECT 1 FROM cola_sincronizacion c
          WHERE c.organizacion_id=p.organizacion_id AND c.entidad='productores'
          AND c.entidad_id=p.id AND c.tipo_operacion='crear'
          AND c.estado='pendiente')
        ORDER BY p.id
        """,
        variables: [Variable(origen.idOrganizacion)],
      ).get();

  Future<void> _prepararTabla() => destino.customStatement(
        """
        CREATE TABLE IF NOT EXISTS traslados_productores_locales (
          id TEXT PRIMARY KEY, organizacion_origen TEXT NOT NULL,
          version_origen INTEGER NOT NULL, organizacion_destino TEXT NOT NULL
        )
        """,
      );

  bool _coincide(QueryRow a, QueryRow b) =>
      a.read<String>('nombre_completo') == b.read<String>('nombre_completo') &&
      a.readNullable<String>('telefono') ==
          b.readNullable<String>('telefono') &&
      a.read<String>('comunidad') == b.read<String>('comunidad');

  Future<QueryRow?> _productorDestino(String id) => destino.customSelect(
        'SELECT * FROM productores WHERE organizacion_id=? AND id=? AND eliminado=0',
        variables: [Variable(organizacion), Variable(id)],
      ).getSingleOrNull();

  Future<void> preparar(List<QueryRow> productores) async {
    await _prepararTabla();
    for (final productor in productores) {
      final id = productor.read<String>('id');
      await destino.transaction(() async {
        final existente = await _productorDestino(id);
        if (existente == null) {
          await FarmDao(destino).guardarProductor(
            organizationId: organizacion,
            usuarioId: usuario,
            id: id,
            nombreCompleto: productor.read<String>('nombre_completo'),
            telefono: productor.readNullable<String>('telefono'),
            comunidad: productor.read<String>('comunidad'),
          );
        } else if (!_coincide(productor, existente)) {
          throw StateError(
              'Existe una ficha diferente en la cuenta de destino.');
        }
        await destino.customStatement(
          'INSERT OR IGNORE INTO traslados_productores_locales VALUES(?,?,?,?)',
          [
            id,
            origen.idOrganizacion,
            productor.read<int>('version'),
            organizacion
          ],
        );
      });
    }
  }

  Future<void> confirmar() async {
    await _prepararTabla();
    final traslados = await destino.customSelect(
      'SELECT * FROM traslados_productores_locales WHERE organizacion_destino=? AND organizacion_origen=?',
      variables: [Variable(organizacion), Variable(origen.idOrganizacion)],
    ).get();
    for (final traslado in traslados) {
      final id = traslado.read<String>('id');
      final remoto = await _productorDestino(id);
      if (remoto == null ||
          remoto.read<String>('estado_sincronizacion') != 'sincronizado') {
        continue;
      }
      final operaciones = await SyncDao(destino).pending(organizacion);
      if (operaciones
          .any((o) => o['entidad'] == 'productores' && o['entidad_id'] == id)) {
        continue;
      }
      await origen.db.transaction(() async {
        final local = await origen.db.customSelect(
          'SELECT * FROM productores WHERE organizacion_id=? AND id=? AND eliminado=0',
          variables: [Variable(origen.idOrganizacion), Variable(id)],
        ).getSingleOrNull();
        if (local == null ||
            local.read<int>('version') !=
                traslado.read<int>('version_origen') ||
            !_coincide(local, remoto)) {
          return;
        }
        final cola = await SyncDao(origen.db).pending(origen.idOrganizacion);
        for (final op in cola.where(
            (o) => o['entidad'] == 'productores' && o['entidad_id'] == id)) {
          await SyncRepository(SyncDao(origen.db)).marcarSincronizada(
            organizationId: origen.idOrganizacion,
            operationId: op['id_operacion']! as String,
          );
        }
      });
    }
    await origen.cargar();
  }
}
