import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Controla el gesto de regreso en la ruta principal.
class SalidaApp extends StatefulWidget {
  const SalidaApp({required this.child, this.onBack, super.key});

  final Widget child;

  /// Devuelve true cuando se atendió el regreso dentro de la pantalla.
  final bool Function()? onBack;

  @override
  State<SalidaApp> createState() => _SalidaAppState();
}

class _SalidaAppState extends State<SalidaApp> {
  DateTime? _ultimo;

  void _regresar(bool didPop, Object? _) {
    if (didPop) return;
    if (widget.onBack?.call() == true) {
      _ultimo = null;
      return;
    }
    final ahora = DateTime.now();
    final anterior = _ultimo;
    if (anterior != null &&
        ahora.difference(anterior) < const Duration(seconds: 2)) {
      _ultimo = null;
      SystemNavigator.pop();
      return;
    }
    _ultimo = ahora;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Presiona atrás otra vez para salir'),
        duration: Duration(seconds: 2),
      ));
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: _regresar,
        child: widget.child,
      );
}
