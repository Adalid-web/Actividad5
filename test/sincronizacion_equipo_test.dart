import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:agrosmart_ai_frontend/core/data/datos_locales.dart';
import 'package:agrosmart_ai_frontend/core/database/agro_persistence.dart';
import 'package:agrosmart_ai_frontend/core/database/sincronizacion_remota.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
        OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
  }

  Map<String, Object?> ficha(String id, {bool baja = false}) => {
        'id': id,
        'version': baja ? 2 : 1,
        'fechaActualizacion': utcNowIso(),
        'eliminado': baja,
        'datos': {
          'nombreCompleto': 'Ficha del compañero',
          'telefono': null,
          'comunidad': 'Tarija'
        }
      };

  test(
      'un propietario recibe cambios del equipo aunque falle un pendiente propio',
      () async {
    final db = await createInMemoryTestDatabase(seed: true);
    addTearDown(db.close);
    const org = SyntheticSeedIds.organization;
    final cliente = newUuidV4();
    await SyncRepository(SyncDao(db)).guardarPuntoControl(
        organizationId: org, clientId: cliente, cursor: '0');
    await FarmDao(db).guardarProductor(
        organizationId: org,
        nombreCompleto: 'Pendiente propio',
        comunidad: 'QA',
        usuarioId: SyntheticSeedIds.user);
    final remoto = newUuidV4();
    final sync =
        SincronizacionRemota(db, org, cliente, (metodo, ruta, [cuerpo]) async {
      if (metodo == 'POST') throw StateError('Envío rechazado');
      final cursor = Uri.parse(ruta).queryParameters['cursor'];
      return cursor == '0'
          ? [
              {
                'cursor': 1,
                'estado': 'aplicada',
                'entidad': 'productores',
                'resultado': ficha(remoto)
              }
            ]
          : <Object>[];
    });
    await expectLater(sync.sincronizar(), throwsStateError);
    final datos = DatosLocales(db, rolesRemotos: ['propietario']);
    await datos.cargar();
    expect(datos.modulos[1]!.items.any((e) => e.id == remoto), isTrue);
    expect(await SyncDao(db).pending(org), hasLength(1));
    expect((await SyncDao(db).checkpoint(org, cliente))!['cursor'], '1');
  });

  test('la conciliación recupera bajas del compañero aunque exista un cursor',
      () async {
    final db = await createInMemoryTestDatabase(seed: true);
    addTearDown(db.close);
    const org = SyntheticSeedIds.organization;
    final cliente = newUuidV4();
    final remoto = newUuidV4();
    await SyncRepository(SyncDao(db)).guardarPuntoControl(
        organizationId: org, clientId: cliente, cursor: '2');
    final sync =
        SincronizacionRemota(db, org, cliente, (metodo, ruta, [cuerpo]) async {
      if (ruta == '/sincronizacion/inicial') {
        return {
          'cursor': 2,
          'unidades': [],
          'usuarios': [],
          'movimientos': [],
          'recursos': {
            'productores': [ficha(remoto, baja: true)],
            'parcelas': [],
            'lotesCultivo': [],
            'insumosAgricolas': [],
            'actividadesAgricolas': [],
            'insumosActividad': []
          }
        };
      }
      return <Object>[];
    });
    await sync.sincronizar(reconciliar: true);
    final propietario = DatosLocales(db, rolesRemotos: ['propietario']);
    final admin = DatosLocales(db, rolesRemotos: ['administrador']);
    final productor = DatosLocales(db, rolesRemotos: ['productor']);
    for (final datos in [propietario, admin, productor]) {
      await datos.cargar();
    }
    expect(propietario.modulos[1]!.items.any((e) => e.id == remoto), isFalse);
    expect(propietario.archivados[1]!.single.id, remoto);
    expect(admin.archivados[1]!.single.id, remoto);
    expect(productor.archivados[1], isNull);
    expect(propietario.opciones[1]!.containsKey(remoto), isFalse);
  });
}
