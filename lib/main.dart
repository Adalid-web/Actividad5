import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/backend/agro_backend.dart';
import 'core/theme/app_theme.dart';
import 'core/data/datos_locales.dart';
import 'core/database/agro_persistence.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final datos = DatosLocales(await openLocalDatabaseWithSeed());
  await datos.cargar();
  await datos.db.customStatement(
      'CREATE TABLE IF NOT EXISTS preferencias_ui (clave TEXT PRIMARY KEY, valor TEXT NOT NULL)');
  final row = await datos.db
      .customSelect("SELECT valor FROM preferencias_ui WHERE clave = 'tema'")
      .getSingleOrNull();
  final mode = ThemeMode.values.firstWhere(
      (mode) => mode.name == row?.read<String>('valor'),
      orElse: () => ThemeMode.system);
  final estilo = await datos.db
      .customSelect("SELECT valor FROM preferencias_ui WHERE clave = 'estilo'")
      .getSingleOrNull();
  final valorEstilo = EstiloAgro.values.firstWhere(
      (v) => v.name == estilo?.read<String>('valor'),
      orElse: () => EstiloAgro.bosque);
  try {
    await AgroBackend.inicializar(datos.db);
  } catch (_) {}
  runApp(AgroSmartApp(
    datos: datos,
    initialTheme: mode,
    initialStyle: valorEstilo,
    saveStyle: (estilo) => datos.db.customStatement(
        "INSERT OR REPLACE INTO preferencias_ui (clave, valor) VALUES ('estilo', ?)",
        [estilo.name]),
    saveTheme: (mode) => datos.db.customStatement(
        "INSERT OR REPLACE INTO preferencias_ui (clave, valor) VALUES ('tema', ?)",
        [mode.name]),
  ));
}
