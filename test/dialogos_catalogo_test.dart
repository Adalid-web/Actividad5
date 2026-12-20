import 'package:agrosmart_ai_frontend/core/data/mock_data.dart';
import 'package:agrosmart_ai_frontend/features/catalog/catalog_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (var i = 1; i <= 7; i++) {
    testWidgets('Formulario de catálogo $i abre, cancela y guarda sin error',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final modulo = MockData.modules[i]!;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CatalogScreen(
            module: modulo,
            indice: i,
            syncRevision: 0,
            onItemAdded: () {},
          ),
        ),
      ));
      final agregar = find.text(modulo.addLabel);
      await tester.tap(agregar);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(agregar);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), 'Registro QA');
      await tester.tap(find.text('Agregar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Registro QA'), findsOneWidget);
    });
  }
}
