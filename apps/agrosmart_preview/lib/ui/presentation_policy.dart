import 'package:flutter/foundation.dart' as foundation;
import 'package:material_ui/material_ui.dart';
import '../build_capabilities.dart';
import 'agro_design.dart';

// An explicit fail-closed boundary, not a claim of desktop/web support.
bool get supportedIdentityPlatform =>
    !foundation.kIsWeb &&
    (foundation.defaultTargetPlatform == foundation.TargetPlatform.android ||
        nativeIdentityEnabled &&
            const {
              foundation.TargetPlatform.windows,
              foundation.TargetPlatform.linux,
              foundation.TargetPlatform.macOS,
              foundation.TargetPlatform.iOS,
            }.contains(foundation.defaultTargetPlatform));

ThemeData agroTheme(Brightness brightness, {bool highContrast = false}) =>
    agroEditorialTheme(brightness, highContrast: highContrast);

final class PresentationLayout {
  final double maxWidth, padding;
  const PresentationLayout._(this.maxWidth, this.padding);

  static PresentationLayout forWidth(
    double width, {
    required bool signedIn,
    bool adaptive = false,
    bool tv = false,
  }) => PresentationLayout._(
    adaptive && signedIn
        ? (width >= 1024
              ? 1280
              : width >= 800
              ? 960
              : 720)
        : (signedIn && width >= 720 ? 820 : 540),
    tv && width >= 720
        ? 32
        : width <= 360
        ? 12
        : width >= 1024
        ? 32
        : 20,
  );
}

class UnsupportedPlatformPage extends StatelessWidget {
  const UnsupportedPlatformPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('AgroSmart AI')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: ListView(
            padding: const EdgeInsets.all(20),
            shrinkWrap: true,
            children: [
              Semantics(
                header: true,
                child: const Text(
                  'Plataforma aún no validada',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'El acceso a cuentas y datos protegidos solo está habilitado en Android. '
                'No se abrirá ni creará una base de identidad en esta plataforma.',
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
