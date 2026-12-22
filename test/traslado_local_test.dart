import 'dart:ffi';
import 'dart:io';

import 'package:agrosmart_ai_frontend/core/data/datos_locales.dart';
import 'package:agrosmart_ai_frontend/core/data/traslado_local.dart';
import 'package:agrosmart_ai_frontend/core/database/agro_persistence.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
        OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
  }
  test('traslado idempotente conserva el pendiente hasta confirmación real',
      () async {
    final fuente = await createInMemoryTestDatabase(seed: true);
    final destino = await createInMemoryTestDatabase(seed: true);
    addTearDown(fuente.close);
    addTearDown(destino.close);
    final origen = DatosLocales(fuente);
    await origen.cargar();
    await origen.agregar(1, 'Ficha QA', 'Comunidad QA', '', null);
    final traslado =
        TrasladoLocal(origen, destino, DatosLocales.org, DatosLocales.usuario);
    final pendientes = await traslado.productoresPendientes();
    expect(pendientes, hasLength(1));
    await traslado.preparar(pendientes);
    await traslado.preparar(pendientes);
    expect(await SyncDao(destino).pending(DatosLocales.org), hasLength(1));
    await traslado.confirmar();
    expect(origen.pendientes, 1);
    final remoto = (await SyncDao(destino).pending(DatosLocales.org)).single;
    await SyncRepository(SyncDao(destino)).marcarSincronizada(
        organizationId: DatosLocales.org,
        operationId: remoto['id_operacion']! as String);
    await traslado.confirmar();
    expect(origen.pendientes, 0);
    expect(origen.modulos[1]!.items.any((i) => i.title == 'Ficha QA'), isTrue);
    expect(await traslado.productoresPendientes(), isEmpty);
  });
}
