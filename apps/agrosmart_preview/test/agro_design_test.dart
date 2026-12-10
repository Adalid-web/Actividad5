import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agrosmart_preview/ui/agro_design.dart';
import 'package:agrosmart_preview/ui/agro_navigation.dart';
import 'package:agrosmart_preview/ui/presentation_policy.dart';

void main() {
  test(
    'Theme uses specified primary/surface tokens and accessible contrast',
    () {
      double ratio(Color a, Color b) {
        final x = a.computeLuminance(), y = b.computeLuminance();
        return ((x > y ? x : y) + .05) / ((x < y ? x : y) + .05);
      }

      for (final brightness in Brightness.values) {
        final theme = agroTheme(brightness), c = theme.colorScheme;
        expect(
          c.primary,
          brightness == Brightness.light
              ? AgroTokens.primary
              : AgroTokens.darkPrimary,
        );
        expect(ratio(c.onPrimary, c.primary), greaterThanOrEqualTo(4.5));
        expect(ratio(c.onSurface, c.surface), greaterThanOrEqualTo(4.5));
        expect(ratio(c.onSurfaceVariant, c.surface), greaterThanOrEqualTo(4.5));
      }
    },
  );
  testWidgets('Responsive hero and navigation at all requested widths', (
    tester,
  ) async {
    for (final w in [360.0, 390.0, 600.0, 800.0, 1024.0, 1440.0, 1920.0]) {
      await tester.binding.setSurfaceSize(Size(w, 900));
      int? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: agroTheme(Brightness.light),
          home: Scaffold(
            bottomNavigationBar: AgroNavigation.mobile(0, (i) => picked = i),
            body: ListView(
              children: [
                const AgroHero(
                  eyebrow: 'AGROSMART AI',
                  title: 'Inteligencia para cultivar un mejor futuro.',
                  description: 'Consulta tus registros autorizados.',
                ),
                AgroNavigation.desktop(0, (i) => picked = i),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width $w');
      await tester.tap(find.text('Agenda').last);
      await tester.pump();
      expect(picked, 3);
    }
    await tester.binding.setSurfaceSize(null);
  });
  testWidgets(
    'Authentication splits only at desktop and preserves supplied form',
    (tester) async {
      for (final w in [390.0, 1024.0]) {
        await tester.binding.setSurfaceSize(Size(w, 800));
        await tester.pumpWidget(
          MaterialApp(
            theme: agroTheme(Brightness.dark),
            home: const Scaffold(
              body: AgroAuthLayout(
                opening: false,
                form: Center(
                  child: TextField(
                    decoration: InputDecoration(labelText: 'Usuario'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Usuario'), findsOneWidget);
        expect(
          find.text('El futuro del campo comienza aquí.'),
          w >= 1024 ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.binding.setSurfaceSize(null);
    },
  );
  testWidgets('Feature card actions and disabled states are genuine', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AgroFeatureCard(
                title: 'Parcelas',
                description: 'Consulta autorizada',
                icon: Icons.landscape,
                onTap: () => calls++,
              ),
              const AgroFeatureCard(
                title: 'Modelo no validado',
                description: 'Restringido',
                icon: Icons.lock_outline,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Parcelas'));
    await tester.pump();
    expect(calls, 1);
    await tester.tap(find.text('Modelo no validado'));
    await tester.pump();
    expect(calls, 1);
  });
  testWidgets('Splash shows real pending state and no skip control', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AgroSplash())),
    );
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Continuar'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
