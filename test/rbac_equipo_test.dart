import 'package:agrosmart_ai_frontend/core/data/datos_locales.dart';
import 'package:agrosmart_ai_frontend/core/database/database.dart';
import 'package:agrosmart_ai_frontend/features/users/team_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('los roles restringen la cola offline antes de llegar al servidor',
      () async {
    final db = AgroDatabase.memory();
    addTearDown(db.close);
    final productor = DatosLocales(db, rolesRemotos: ['productor']);
    final tecnico = DatosLocales(db, rolesRemotos: ['tecnico']);
    final admin = DatosLocales(db, rolesRemotos: ['administrador']);
    expect(productor.puedeGestionarCatalogo(5), isTrue);
    expect(productor.puedeGestionarCatalogo(5, accion: 'editar'), isFalse);
    expect(productor.puedeGestionarCatalogo(1), isFalse);
    expect(productor.puedeGestionarCatalogo(6), isFalse);
    expect(tecnico.puedeGestionarCatalogo(5, accion: 'eliminar'), isTrue);
    expect(tecnico.puedeGestionarCatalogo(6), isFalse);
    expect(admin.puedeGestionarCatalogo(6), isTrue);
    expect(admin.puedeGestionarCatalogo(7), isFalse);
    await expectLater(productor.agregar(1, 'No autorizado', '', '', null),
        throwsA(isA<StateError>()));
  });

  testWidgets('el equipo requiere sesión y conexión para administrar accesos',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TeamScreen(
      organizacion: 'org',
      remoto: false,
      conectado: true,
      onSalir: () {},
    ))));
    expect(find.text('Usuarios y roles'), findsOneWidget);
    expect(find.text('Inicia sesión con tu cuenta para gestionar el equipo.'),
        findsOneWidget);
    expect(find.text('Invitar usuario'), findsNothing);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TeamScreen(
      organizacion: 'org',
      remoto: true,
      conectado: false,
      onSalir: () {},
    ))));
    expect(
        find.text('Conéctate a Internet para consultar y administrar accesos.'),
        findsOneWidget);
    expect(find.text('Invitar usuario'), findsNothing);
  });
}
