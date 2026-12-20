import 'package:agrosmart_ai_frontend/features/agro_ai/agro_ai_screen.dart';
import 'package:agrosmart_ai_frontend/features/agro_ai/nexus_agro_engine.dart';
import 'package:agrosmart_ai_frontend/features/agro_ai/triaje_campo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final snapshot = DatosSnapshot(
    organizacion: 'Cooperativa Valle Central',
    productores: 4,
    comunidades: const ['El Valle', 'Uriondo'],
    parcelas: 3,
    hectareasTotales: 12.5,
    lotes: const [
      LoteResumenSnapshot(
        cultivo: 'Vid',
        variedad: 'Moscatel',
        parcela: 'Parcela Norte',
        estado: 'en_curso',
      ),
    ],
    insumos: 5,
    alertas: const [
      AlertaInsumoSnapshot(
        nombre: 'Fertilizante de prueba',
        saldo: 0,
        minimo: 2,
        unidad: 'kg',
      ),
    ],
    proyecciones: const [
      ProyeccionInsumoSnapshot(
        nombre: 'Fertilizante de prueba',
        unidad: 'kg',
        estimado14Dias: 6,
        saldoActual: 0,
      ),
    ],
    actividades: [
      ActividadResumenSnapshot(
        titulo: 'Revisión de racimos',
        estado: 'pendiente',
        fecha: DateTime.now().subtract(const Duration(days: 2)),
        parcela: 'Parcela Norte',
      ),
    ],
    movimientos: 8,
    pendientesSync: 2,
    conflictosSync: 0,
    hayDatosLocales: true,
  );

  test('clasificación determinista e intención exacta', () {
    expect(NexusAgroEngine.clasificar('Hola'), IntencionIa.saludo);
    expect(NexusAgroEngine.clasificar('250 / 4'), IntencionIa.calculo);
    expect(
      NexusAgroEngine.clasificar('dosis 2.5 kg/ha en 3.2 ha'),
      IntencionIa.dosis,
    );
    expect(
      NexusAgroEngine.clasificar('¿Cómo están las alertas de stock?'),
      IntencionIa.inventario,
    );
    expect(
      NexusAgroEngine.clasificar('Proyección de consumo'),
      IntencionIa.proyeccion,
    );
    expect(
      NexusAgroEngine.clasificar('Qué plagas afectan la vid'),
      IntencionIa.plagas,
    );
    expect(
      NexusAgroEngine.clasificar('Resumen de finca'),
      IntencionIa.resumen,
    );
  });

  test('calculadora exacta y división por cero', () {
    final ok = NexusAgroEngine.responder('(12 + 8) * 2.5', datos: snapshot);
    expect(ok.texto, contains('50'));
    expect(ok.especialista, 'Cálculo y Dosis');

    final div0 = NexusAgroEngine.responder('10 / 0', datos: snapshot);
    expect(div0.texto, contains('división por cero'));
  });

  test('cálculo de dosis agrícola por hectárea', () {
    final res = NexusAgroEngine.responder(
      'dosis 2.5 kg/ha en 3.2 ha',
      datos: snapshot,
    );
    expect(res.intencion, IntencionIa.dosis);
    expect(res.texto, contains('8 kg'));
    expect(res.texto, contains('8000 g'));
  });

  test('coordinación multi-especialista genera traza de agentes', () {
    final res = NexusAgroEngine.responder(
      'Resumen de finca',
      datos: snapshot,
      modo: ModoIa.auto,
    );
    expect(res.actividades.length, greaterThanOrEqualTo(3));
    expect(res.texto, contains('Informe consolidado'));
    expect(res.texto, contains('Fertilizante de prueba'));
    expect(res.texto, contains('12.5 ha'));
    expect(res.texto, contains('Pendientes: 2'));
  });

  test('recomendaciones dinámicas priorizan alertas y tareas vencidas', () {
    final recs = NexusAgroEngine.recomendacionesReales(snapshot);
    expect(recs.any((r) => r.titulo.contains('stock crítico')), isTrue);
    expect(recs.any((r) => r.titulo.contains('faltante en 14 días')), isTrue);
    expect(recs.any((r) => r.titulo.contains('vencida')), isTrue);
  });

  test('triaje de campo identifica oídio probable en vid', () {
    final res = TriajeCampo.evaluar(
      cultivo: 'Vid / Uva',
      parte: 'Hoja',
      sintoma: 'Polvo blanco o ceniciento',
    );
    expect(res.hipotesis.first, contains('Oídio'));
    expect(res.precaucion, contains('Triaje local'));
  });

  testWidgets('AgroAiScreen responde localmente y ejecuta triaje',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AgroAiScreen(
          dataRevision: 0,
          loadInventoryAlerts: () async => const [],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text(NexusAgroEngine.version), findsOneWidget);

    await tester.enterText(
      find.byType(TextField),
      'dosis 2 kg/ha en 4.5 ha',
    );
    final boton = find.text('Consultar motor local');
    await tester.ensureVisible(boton);
    await tester.tap(boton);
    await tester.pumpAndSettle();

    expect(find.textContaining('9 kg'), findsOneWidget);
    expect(find.textContaining('Ver traza (1)'), findsOneWidget);

    await tester.tap(find.textContaining('Ver traza (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cálculo y Dosis'), findsWidgets);

    final triajeBtn = find.text('Analizar síntoma en campo');
    await tester.ensureVisible(triajeBtn);
    await tester.tap(triajeBtn);
    await tester.pumpAndSettle();
    expect(find.text('Hipótesis diferenciales:'), findsOneWidget);
  });
}
