import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agrosmart_ai_frontend/app.dart';
import 'package:agrosmart_ai_frontend/features/agro_ai/agro_ai_screen.dart';
import 'package:agrosmart_ai_frontend/features/profile/profile_screen.dart';

void main() {
  testWidgets('el inicio de sesión no expone configuración del servidor',
      (tester) async {
    await tester.pumpWidget(const AgroSmartApp());
    expect(find.text('Configurar servidor'), findsNothing);
    expect(find.text('Usuario o correo'), findsWidgets);
  });

  testWidgets('Apariencia cambia de tema y mantiene la página abierta',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final saved = <ThemeMode>[];
    await tester
        .pumpWidget(AgroSmartApp(saveTheme: (mode) async => saved.add(mode)));
    Future<void> select(String label) async {
      final menu = find.byTooltip('Apariencia');
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await select('Nocturno');
    expect(Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
        Brightness.dark);
    final demo = find.text('Explorar demostración');
    await tester.ensureVisible(demo);
    await tester.tap(demo);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parcelas').last);
    await tester.pumpAndSettle();
    await select('Diurno');
    expect(Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
        Brightness.light);
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2);
    await select('Según el sistema');
    expect(saved, [ThemeMode.dark, ThemeMode.light, ThemeMode.system]);
  });

  testWidgets('IA valida el límite de la API y oculta errores internos',
      (tester) async {
    var solicitudes = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AgroAiScreen(
          dataRevision: 0,
          loadInventoryAlerts: () async => [],
          analizar: (consulta, imagen) async {
            solicitudes++;
            throw Exception('detalle interno');
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final boton = find.text('Consultar asistente');
    await tester.enterText(find.byType(TextField), 'a' * 2001);
    await tester.ensureVisible(boton);
    await tester.tap(boton);
    await tester.pumpAndSettle();
    expect(solicitudes, 0);
    expect(find.textContaining('máximo de 2000'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '¿Cómo revisar la vid?');
    await tester.tap(boton);
    await tester.pumpAndSettle();
    expect(solicitudes, 1);
    expect(find.textContaining('detalle interno'), findsNothing);
    expect(find.textContaining('Revisa la conexión'), findsOneWidget);
  });

  testWidgets('la demostración permite entrar al panel principal',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const AgroSmartApp());
    await tester.ensureVisible(find.text('Explorar demostración'));
    await tester.tap(find.text('Explorar demostración'));
    await tester.pumpAndSettle();

    expect(find.text('¡Buen día, María!'), findsOneWidget);
    expect(find.text('Sin internet'), findsOneWidget);
  });

  testWidgets('la navegación muestra el módulo de inventario', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const AgroSmartApp());
    await tester.ensureVisible(find.text('Explorar demostración'));
    await tester.tap(find.text('Explorar demostración'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inventario').last);
    await tester.pumpAndSettle();

    expect(find.text('Existencias, movimientos y alertas de stock.'),
        findsOneWidget);
  });

  testWidgets('IA simulada y perfil se abren desde la navegación',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const AgroSmartApp());
    await tester.ensureVisible(find.text('Explorar demostración'));
    await tester.tap(find.text('Explorar demostración'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AgroSmart IA').last);
    await tester.pumpAndSettle();
    expect(find.text('Alertas de inventario'), findsOneWidget);
    expect(find.text('Compost orgánico: 8.0 sacos (mínimo 10.0 sacos)'),
        findsOneWidget);

    final simButton = find.text('Probar diagnóstico simulado');
    await tester.ensureVisible(simButton);
    await tester.tap(simButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('no se analizó una imagen'), findsOneWidget);

    await tester.tap(find.text('Perfil').last);
    await tester.pumpAndSettle();
    expect(find.text('Cooperativa de demostración'), findsOneWidget);
    expect(find.textContaining('cambios pendientes'), findsOneWidget);
  });

  testWidgets('las acciones de IA y perfil tienen semántica de botón',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              const SizedBox(
                height: 900,
                child: AgroAiScreen(
                  loadInventoryAlerts: _loadEmptyAlerts,
                  dataRevision: 0,
                ),
              ),
              SizedBox(
                height: 500,
                child: ProfileScreen(
                  userName: 'María Fernanda',
                  organizationName: 'Cooperativa de demostración',
                  roles: const ['Administradora'],
                  isOffline: true,
                  pendingCount: 1,
                  onSignOut: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final diagnosisButton = find.text('Probar diagnóstico simulado');
    final signOutButton = find.text('Cerrar sesión');
    await tester.ensureVisible(diagnosisButton);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(diagnosisButton).flagsCollection.isButton,
      isTrue,
    );
    await tester.ensureVisible(signOutButton);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(signOutButton).flagsCollection.isButton,
      isTrue,
    );
  });

  testWidgets('IA y perfil se adaptan a pantalla estrecha y texto grande',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget withLargeText(Widget child) {
      return MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: Scaffold(body: child),
          ),
        ),
      );
    }

    await tester.pumpWidget(
      withLargeText(
        const AgroAiScreen(
          loadInventoryAlerts: _loadEmptyAlerts,
          dataRevision: 0,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      withLargeText(
        ProfileScreen(
          userName: 'María Fernanda',
          organizationName: 'Cooperativa de demostración',
          roles: const ['Administradora'],
          isOffline: true,
          pendingCount: 1,
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

Future<List<InventoryAlertView>> _loadEmptyAlerts() async => const [];
