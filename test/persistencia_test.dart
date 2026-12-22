import 'dart:ffi' show DynamicLibrary;
import 'dart:io';
import 'package:agrosmart_ai_frontend/app.dart';
import 'package:material_ui/material_ui.dart';
import 'package:agrosmart_ai_frontend/core/data/datos_locales.dart';
import 'package:agrosmart_ai_frontend/core/database/agro_persistence.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:agrosmart_ai_frontend/features/shell/app_shell.dart';
import 'package:sqlite3/open.dart';

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
        OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
  }
  test('alta, edición y baja de catálogos quedan pendientes sin servidor',
      () async {
    final db = await createInMemoryTestDatabase(seed: true);
    addTearDown(db.close);
    final datos = DatosLocales(db);
    await datos.cargar();
    final casos = <(int, String, String, String, int?)>[
      (1, 'Productor QA', 'Comunidad QA', '123', null),
      (2, 'Parcela QA', 'Ubicación QA', '2', 1),
      (3, 'Cultivo QA', 'Variedad QA', '2026-01-01', 2),
      (4, 'Insumo QA', 'Categoría QA', '2', 0),
      (5, 'Actividad QA', 'Descripción QA', '2026-01-01', 2),
    ];
    for (final (indice, titulo, sub, detalle, tabla) in casos) {
      final referencia =
          tabla == null ? null : datos.opciones[tabla]!.keys.first;
      await datos.agregar(indice, titulo, sub, detalle, referencia);
      final creado =
          datos.modulos[indice]!.items.singleWhere((i) => i.title == titulo);
      await datos.agregar(
          indice, '$titulo actualizado', sub, detalle, referencia,
          anterior: creado);
      final editado =
          datos.modulos[indice]!.items.singleWhere((i) => i.id == creado.id);
      expect(editado.title, '$titulo actualizado');
      await datos.eliminarRegistro(indice, editado);
      expect(
          datos.modulos[indice]!.items.any((i) => i.id == creado.id), isFalse);
    }
    final cola = await SyncDao(db).pending(datos.idOrganizacion);
    expect(cola, hasLength(15));
    await expectLater(datos.sincronizar(), throwsStateError);
    expect(await SyncDao(db).pending(datos.idOrganizacion), hasLength(15));
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });

  testWidgets('red real activa sincronización automática al reconectar',
      (tester) async {
    const canal = MethodChannel('agrosmart/conectividad');
    var red = 'sin_internet';
    var intentos = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(canal, (_) async => red);
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(canal, null));
    final datos = await tester.runAsync(() async {
      final db = await createInMemoryTestDatabase(seed: true);
      final local = DatosLocales(db, sincronizarRemoto: ({onProgress}) async {
        intentos++;
      });
      await local.cargar();
      return local;
    });
    addTearDown(datos!.db.close);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: AppShell(
        datos: datos,
        userName: 'QA',
        userRole: 'Administrador',
        organizationName: 'QA',
        loadInventoryAlerts: () async => [],
        onSignOut: () {},
      ),
    ));
    await tester.pump();
    expect(intentos, 0);
    expect(find.text('Sin internet'), findsOneWidget);
    red = 'ethernet';
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(intentos, 1);
    expect(find.text('Sin internet'), findsNothing);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });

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

  test(
      'Ficha de productor canónica se edita y da de baja mediante la cola real',
      () async {
    final db = await createInMemoryTestDatabase(seed: true);
    addTearDown(db.close);
    final datos = DatosLocales(db);
    await datos.cargar();
    await datos.agregar(1, 'Productor integrado', 'Tarija', '', null);
    final original = datos.modulos[1]!.items
        .firstWhere((p) => p.title == 'Productor integrado');
    await datos.editarProductor(
        original, 'Nombre modificado', 'San Lorenzo', '70000000');
    final nuevo =
        datos.modulos[1]!.items.firstWhere((p) => p.id == original.id);
    expect(nuevo.version, 2);
    expect(nuevo.title, 'Nombre modificado');
    expect(nuevo.subtitle, 'San Lorenzo');
    await expectLater(
        datos.editarProductor(original, 'Conflicto', '', ''), throwsStateError);
    await datos.eliminarProductor(nuevo);
    expect(datos.modulos[1]!.items.any((p) => p.id == original.id), isFalse);
    final cola = await SyncDao(db).pending(DatosLocales.org);
    expect(cola.map((o) => o['tipo_operacion']),
        ['crear', 'actualizar', 'eliminar']);
    final existente = datos.modulos[1]!.items.single;
    await expectLater(datos.eliminarProductor(existente), throwsStateError);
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
    await expectLater(datos.sincronizar(), throwsStateError);
    expect(datos.pendientes, greaterThan(0));
    expect(datos.alertas, hasLength(1));
    expect(await db.customSelect('SELECT * FROM eventos_auditoria').get(),
        hasLength(3));
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });
}
