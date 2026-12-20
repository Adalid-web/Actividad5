import 'package:material_ui/material_ui.dart';

/// Espera también la salida visual del diálogo antes de liberar recursos
/// utilizados por sus campos de texto.
Future<T?> mostrarDialogoCompleto<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) async {
  final navegador = Navigator.of(context, rootNavigator: true);
  final ruta = DialogRoute<T>(
    context: context,
    builder: builder,
    themes: InheritedTheme.capture(from: context, to: navegador.context),
  );
  final resultado = await navegador.push(ruta);
  await ruta.completed;
  return resultado;
}
