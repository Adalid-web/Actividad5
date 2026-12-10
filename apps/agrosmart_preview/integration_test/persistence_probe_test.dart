import 'package:agrosmart_preview/main.dart' show AgroSmartApp;
import 'package:agrosmart_preview/phase1/persistence_probe.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('protected persistence probe passes all checks', (tester) async {
    final completed = await PersistenceProbe().run();

    expect(completed, hasLength(10));
  });

  testWidgets('application reaches login after protected storage startup', (
    tester,
  ) async {
    await tester.pumpWidget(const AgroSmartApp());
    final timeout = Stopwatch()..start();
    final login = find.text('Bienvenido al campo');
    final diagnostic = find.textContaining('No fue posible verificar');
    while (login.evaluate().isEmpty &&
        diagnostic.evaluate().isEmpty &&
        timeout.elapsed < const Duration(seconds: 20)) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(login, findsOneWidget);
    expect(find.textContaining('Diagnóstico QA'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
