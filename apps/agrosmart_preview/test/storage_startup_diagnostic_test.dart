import 'package:agrosmart_preview/main.dart';
import 'package:agrosmart_preview/phase1/persistence_probe.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('debug startup reports type without exposing exception text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AccountPage.forTesting(
          openDatabase: () async => throw StateError('private exception text'),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Diagnóstico QA: StateError'), findsOneWidget);
    expect(find.textContaining('private exception text'), findsNothing);
  });

  testWidgets('debug startup shows only the probe safe diagnostic', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AccountPage.forTesting(
          openDatabase: () async => throw ProbeFailure([
            'Clave protegida recuperable',
          ], 'SQLite: código 26.'),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.textContaining(
        'Diagnóstico QA: 1/10 comprobaciones; SQLite: código 26.',
      ),
      findsOneWidget,
    );
  });
}
