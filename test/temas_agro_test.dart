import 'package:agrosmart_ai_frontend/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double contraste(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return l1 > l2 ? (l1 + .05) / (l2 + .05) : (l2 + .05) / (l1 + .05);
}

void main() {
  for (final estilo in EstiloAgro.values) {
    for (final brillo in Brightness.values) {
      test(
          '${estilo.nombre} ${brillo.name} conserva contraste del texto normal',
          () {
        final tema = AppTheme.build(brillo, estilo: estilo);
        final paleta = tema.extension<AgroPalette>()!;
        expect(contraste(paleta.ink, paleta.paper), greaterThanOrEqualTo(4.5));
        expect(
            contraste(paleta.muted, paleta.paper), greaterThanOrEqualTo(4.5));
        expect(contraste(paleta.forest, paleta.onForest),
            greaterThanOrEqualTo(4.5));
      });
    }
  }
}
