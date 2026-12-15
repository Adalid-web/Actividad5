import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/data/datos_locales.dart';
import 'core/database/agro_persistence.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final datos = DatosLocales(await openLocalDatabaseWithSeed());
  await datos.cargar();
  runApp(AgroSmartApp(datos: datos));
}
