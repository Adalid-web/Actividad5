import 'package:agrosmart_ai_frontend/features/sync/prueba_lotes.dart';
import 'package:agrosmart_ai_frontend/features/sync/prueba_lotes_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('envía los registros válidos en veinte bloques y separa los corruptos',
      () async {
    final eventos = await procesarLote(intervalo: Duration.zero).toList();
    expect(eventos, hasLength(20));
    expect(eventos.first.enviados, 250);
    expect(eventos.last.enviados, 4950);
    expect(eventos.last.invalidos, 50);
    expect(eventos.last.kilos, greaterThan(0));
  });

  testWidgets('el timeout presenta Reintentar y el siguiente intento termina',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PruebaLotesScreen()));
    await tester.ensureVisible(find.text('Simular timeout de red'));
    await tester.tap(find.text('Simular timeout de red'));
    await tester.pump(const Duration(milliseconds: 650));
    expect(find.textContaining('Tiempo de espera agotado'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Reintento completado.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('puede interactuar y desmontar la pantalla durante el lote',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PruebaLotesScreen()));
    await tester.tap(find.text('Simular procesamiento masivo de lotes'));
    await tester.pump();
    await tester.tap(find.text('Probar respuesta de la pantalla · 0'));
    await tester.pump();
    expect(find.text('Probar respuesta de la pantalla · 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 700)));
    expect(tester.takeException(), isNull);
  });
}
