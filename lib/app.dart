import 'package:material_ui/material_ui.dart';

import 'core/data/datos_locales.dart';
import 'core/data/api_agrosmart.dart';
import 'core/database/agro_persistence.dart';
import 'core/database/sincronizacion_remota.dart';
import 'core/theme/app_theme.dart';
import 'features/agro_ai/agro_ai_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/shell/app_shell.dart';

class AgroSmartApp extends StatefulWidget {
  const AgroSmartApp({this.datos, super.key});
  final DatosLocales? datos;

  @override
  State<AgroSmartApp> createState() => _AgroSmartAppState();
}

class _AgroSmartAppState extends State<AgroSmartApp> {
  bool _authenticated = false;
  String _userName = 'María Fernanda';
  String _userRole = 'Administradora';

  void _signIn({required String name, required String role}) {
    setState(() {
      _userName = name;
      _userRole = role;
      _authenticated = true;
    });
  }

  static const _urlApi = String.fromEnvironment('AGRO_API_URL');
  ApiAgroSmart? _api;
  DatosLocales? _datosRemotos;
  DatosLocales? get _datos => _datosRemotos ?? widget.datos;

  Future<void> _acceder(String correo, String clave) async {
    final api = ApiAgroSmart(_urlApi);
    AgroDatabase? db;
    try {
      final sesion = await api.solicitar(
              'POST', '/api/acceso', {'correo': correo, 'contrasena': clave})
          as Map<String, dynamic>;
      api.token = sesion['token'] as String;
      final usuario = sesion['usuario'] as Map<String, dynamic>;
      final membresias =
          (sesion['organizaciones'] as List).cast<Map<String, dynamic>>();
      if (membresias.isEmpty) {
        throw StateError('La cuenta no tiene una organización activa.');
      }
      if (!mounted) return;
      final organizacion = membresias.length == 1
          ? membresias.single
          : await showDialog<Map<String, dynamic>>(
              context: context,
              builder: (context) => SimpleDialog(
                      title: const Text('Elige tu organización'),
                      children: [
                        for (final opcion in membresias)
                          SimpleDialogOption(
                              onPressed: () => Navigator.pop(context, opcion),
                              child: Text(opcion['nombre'] as String))
                      ]));
      if (organizacion == null || !mounted) return;
      String uuid(Object? valor) {
        if (valor is! String ||
            !RegExp(r'^[a-fA-F0-9-]{36}$').hasMatch(valor)) {
          throw const FormatException('Identificador de cuenta inválido.');
        }
        return valor;
      }

      final org = uuid(organizacion['id']);
      final id = uuid(usuario['id']);
      db = await AgroDatabase.openLocal(archivo: 'agro_${org}_$id.sqlite');
      await db.customStatement(
          "INSERT INTO organizaciones(id,nombre,fecha_actualizacion,estado_sincronizacion) VALUES(?,?,?,'sincronizado') ON CONFLICT(id) DO UPDATE SET nombre=excluded.nombre",
          [org, organizacion['nombre'], utcNowIso()]);
      await db.customStatement(
          'CREATE TABLE IF NOT EXISTS identidad_cliente(id TEXT NOT NULL PRIMARY KEY)');
      final fila = await db
          .customSelect('SELECT id FROM identidad_cliente')
          .getSingleOrNull();
      final cliente = fila?.read<String>('id') ?? newUuidV4();
      if (fila == null) {
        await db.customStatement(
            'INSERT INTO identidad_cliente(id) VALUES(?)', [cliente]);
      }
      final sincronizacion = SincronizacionRemota(
          db,
          org,
          cliente,
          (metodo, ruta, [cuerpo]) =>
              api.solicitar(metodo, '/api/organizaciones/$org$ruta', cuerpo));
      if (await SyncDao(db).checkpoint(org, cliente) == null) {
        await sincronizacion.sincronizar();
      }
      final roles = (organizacion['roles'] as List).cast<String>();
      final datos = DatosLocales(db,
          organizacionRemota: org,
          usuarioRemoto: id,
          rolesRemotos: roles,
          sincronizarRemoto: sincronizacion.sincronizar);
      await datos.cargar();
      if (!mounted) return;
      _api = api;
      _datosRemotos = datos;
      _signIn(
          name: usuario['nombreCompleto'] as String, role: roles.join(', '));
    } finally {
      if (_api != api) {
        api.cerrar();
        await db?.close();
      }
    }
  }

  void _signOut() {
    final datos = _datosRemotos;
    _api?.cerrar();
    _api = null;
    setState(() {
      _datosRemotos = null;
      _authenticated = false;
    });
    datos?.db.close();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AgroSmart AI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: _authenticated
            ? AppShell(
                key: const ValueKey('app-shell'),
                datos: _datos,
                analizarIa: _api == null
                    ? null
                    : (consulta, imagen) => _api!.analizar(
                        _datosRemotos!.idOrganizacion, consulta, imagen),
                userName: _userName,
                userRole: _userRole,
                organizationName:
                    _datos?.organizacion ?? 'Cooperativa de demostración',
                loadInventoryAlerts: _loadDemoInventoryAlerts,
                onSignOut: _signOut,
              )
            : LoginScreen(
                key: const ValueKey('login-screen'),
                onSignIn: _signIn,
                onAcceso: _urlApi.isEmpty ? null : _acceder,
              ),
      ),
    );
  }

  Future<List<InventoryAlertView>> _loadDemoInventoryAlerts() async {
    final datos = _datos;
    if (datos != null) {
      return [
        for (final a in datos.alertas)
          InventoryAlertView(
              name: a.nombre,
              available: a.saldo,
              minimum: a.minimo,
              unit: a.unidad)
      ];
    }
    return const [
      InventoryAlertView(
        name: 'Compost orgánico',
        available: 8,
        minimum: 10,
        unit: 'sacos',
      ),
    ];
  }
}
