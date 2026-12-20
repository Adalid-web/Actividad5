import 'package:agrosmart_ai_frontend/features/shell/app_shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
      'Atrás cierra el diálogo, vuelve a Inicio y pide confirmación de salida',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var salidas = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') salidas++;
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(MaterialApp(
        home: AppShell(
      userName: 'QA',
      userRole: 'Administrador',
      organizationName: 'QA',
      loadInventoryAlerts: () async => [],
      onSignOut: () {},
    )));
    await tester.tap(find.text('Productores').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuevo productor'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Nuevo productor'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('¡Buen día'), findsOneWidget);
    await tester.tap(find.text('Sincronización').first);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('¡Buen día'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Presiona atrás otra vez para salir'), findsOneWidget);
    expect(salidas, 0);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(salidas, 1);
  });
}
