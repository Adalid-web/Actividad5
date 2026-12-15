import 'dart:ffi' show DynamicLibrary;
import 'dart:io';
import 'package:agrosmart_ai_frontend/app.dart';
import 'package:material_ui/material_ui.dart';
import 'package:agrosmart_ai_frontend/core/data/datos_locales.dart';
import 'package:agrosmart_ai_frontend/core/database/agro_persistence.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
        OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
  }
  testWidgets('Perfil y alertas de IA reflejan SQLite', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final datos = await tester.runAsync(() async {
      final db = await createInMemoryTestDatabase(seed: true);
      final local = DatosLocales(db);
      await local.agregar(4, 'Semilla de quinua', 'Semilla', '6',
          SyntheticSeedIds.unitKilogram);
      return local;
    });
    addTearDown(datos!.db.close);
    await tester.pumpWidget(AgroSmartApp(datos: datos));
    await tester.ensureVisible(find.text('Explorar demostración'));
    await tester.tap(find.text('Explorar demostración'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AgroSmart IA').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Semilla de quinua: 0.0 kg'), findsOneWidget);
    await tester.tap(find.text('Perfil').last);
    await tester.pumpAndSettle();
    expect(find.text(datos.organizacion), findsOneWidget);
    expect(find.textContaining('1 cambio pendiente'), findsOneWidget);
  });

  test('Esquema, seed, catálogos, auditoría, reversión y sincronización local',
      () async {
    final db = await createInMemoryTestDatabase(seed: true);
    addTearDown(db.close);
    await SyntheticSeedRepository(db).seedIfEmpty();
    final tablas = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type='table'")
        .get();
    expect(tablas.map((r) => r.read<String>('name')),
        containsAll(expectedTableNames));
    final datos = DatosLocales(db);
    await datos.cargar();
    expect(datos.modulos[1]!.items, hasLength(1));
    expect(datos.alertas, hasLength(1));
    await datos.agregar(1, 'Rosa', 'Tarija', '', null);
    final cola = await SyncDao(db).pending(DatosLocales.org);
    final dto = ApiDtoMapper.syncOperation(cola.single);
    expect(dto['versionBase'], 0);
    expect(dto['payload'],
        {'nombreCompleto': 'Rosa', 'comunidad': 'Tarija', 'telefono': null});
    final local = ApiDtoMapper.desdeRecurso('productores', DatosLocales.org,
        {'datos': dto['payload'], 'id': dto['entidadId'], 'version': 1});
    expect(local['nombre_completo'], 'Rosa');
    expect(datos.cantidades['productores'], 1);
    final inv = InventoryDao(db);
    final id = await inv.registrarMovimiento(
        organizationId: DatosLocales.org,
        insumoId: SyntheticSeedIds.input,
        tipoMovimiento: 'entrada',
        cantidad: 4,
        usuarioId: DatosLocales.usuario);
    await datos.cargar();
    expect(datos.alertas, isEmpty);
    Future<String> revertir() => inv.revertirMovimiento(
        organizationId: DatosLocales.org,
        movimientoId: id,
        usuarioId: DatosLocales.usuario);
    await datos.revertir(datos.reversibles.keys.single);
    expect(datos.reversibles, isEmpty);
    await expectLater(revertir(), throwsA(isA<StateError>()));
    expect(await inv.saldo(DatosLocales.org, SyntheticSeedIds.input), 0);
    await datos.sincronizar();
    expect(datos.pendientes, 0);
    expect(datos.alertas, hasLength(1));
    expect(await db.customSelect('SELECT * FROM eventos_auditoria').get(),
        hasLength(3));
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });
}
