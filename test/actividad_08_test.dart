import 'package:material_ui/material_ui.dart';
import 'package:agrosmart_ai_frontend/features/sync/sync_screen.dart';
import 'package:agrosmart_ai_frontend/features/inspector/mvi/inspector_controller.dart';
import 'package:agrosmart_ai_frontend/features/inspector/mvi/inspector_intent.dart';
import 'package:agrosmart_ai_frontend/features/inspector/mvi/inspector_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel permissionChannel = MethodChannel(
    'flutter.baseflow.com/permissions/methods',
  );

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permissionChannel, (call) async {
      if (call.method == 'checkPermissionStatus') {
        return 0; // denied
      }
      if (call.method == 'requestPermissions') {
        return <int, int>{1: 1, 7: 1};
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permissionChannel, null);
  });

  test('InspectorState copyWith actualiza campos y limpia errores/rutas', () {
    const inicial = InspectorState();
    final conDatos = inicial.copyWith(
      permisoCamara: EstadoPermiso.concedido,
      permisoMicrofono: EstadoPermiso.denegadoPermanente,
      rutaFoto: '/tmp/foto.jpg',
      rutaAudio: '/tmp/nota.m4a',
      tipoHallazgo: 'Helada / Granizada',
      observacionCampo: 'Lote 4 - Viñedo Norte',
      mensajeError: 'Error de prueba',
    );

    expect(conDatos.permisoCamara, EstadoPermiso.concedido);
    expect(conDatos.permisoMicrofono, EstadoPermiso.denegadoPermanente);
    expect(conDatos.tienePermisoDenegadoPermanente, isTrue);
    expect(conDatos.todosPermisosConcedidos, isFalse);
    expect(conDatos.rutaFoto, '/tmp/foto.jpg');
    expect(conDatos.rutaAudio, '/tmp/nota.m4a');

    final limpiado = conDatos.copyWith(
      limpiarError: true,
      limpiarFoto: true,
      limpiarAudio: true,
    );
    expect(limpiado.mensajeError, isNull);
    expect(limpiado.rutaFoto, isNull);
    expect(limpiado.rutaAudio, isNull);
  });

  test('InspectorController procesa intents de contexto y limpieza MVI',
      () async {
    final controller = InspectorController();
    addTearDown(controller.dispose);

    await controller.dispatch(
      SeleccionarTipoHallazgoIntent('Avance de Cosecha'),
    );
    await controller.dispatch(
      ActualizarObservacionIntent('Lote 2 - Uva Moscatel'),
    );

    expect(controller.value.tipoHallazgo, 'Avance de Cosecha');
    expect(controller.value.observacionCampo, 'Lote 2 - Uva Moscatel');

    await controller.dispatch(LimpiarReporteIntent());
    expect(controller.value.tipoHallazgo, 'Plaga / Enfermedad');
    expect(controller.value.observacionCampo, isEmpty);
    expect(controller.value.mensajeError, isNull);
  });

  testWidgets('Sincronización abre y cierra el inspector en pantalla estrecha',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SyncScreen(
          isOffline: true,
          pendingCount: 0,
          onConnectivityChanged: (_) {},
          onSyncCompleted: () async {},
        ),
      ),
    ));
    final acceso = find.textContaining('Actividad 8');
    await tester.ensureVisible(acceso);
    await tester.tap(acceso);
    await tester.pumpAndSettle();

    expect(find.text('AgroCampo Inspector'), findsOneWidget);
    expect(find.text('Estado de Permisos Nativos'), findsOneWidget);
    expect(find.text('Contexto AgroTech de Campo'), findsOneWidget);
    expect(find.text('Tomar Foto de Evidencia'), findsOneWidget);
    expect(find.text('Grabar Nota de Voz'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(acceso, findsOneWidget);
  });
}
