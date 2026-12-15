import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agrosmart_ai_frontend/app.dart';
import 'package:agrosmart_ai_frontend/features/agro_ai/agro_ai_screen.dart';
import 'package:agrosmart_ai_frontend/features/profile/profile_screen.dart';

void main() {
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
    expect(find.text('Offline'), findsOneWidget);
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

    await tester.tap(find.text('Probar diagnóstico simulado'));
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
