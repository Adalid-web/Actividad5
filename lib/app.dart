import 'dart:async';
import 'package:material_ui/material_ui.dart';

import 'core/data/datos_locales.dart';
import 'core/data/traslado_local.dart';
import 'core/data/conectividad.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'core/backend/agro_backend.dart';
import 'core/widgets/dialogo.dart';
import 'features/update/update_gate.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/data/api_agrosmart.dart';
import 'core/database/agro_persistence.dart';
import 'core/database/sincronizacion_remota.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/appearance.dart';
import 'features/agro_ai/agro_ai_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/shell/app_shell.dart';

class AgroSmartApp extends StatefulWidget {
  const AgroSmartApp(
      {this.datos,
      this.initialTheme = ThemeMode.system,
      this.saveTheme,
      this.initialApiUrl = const String.fromEnvironment('AGRO_API_URL'),
      this.saveApiUrl,
      this.initialStyle = EstiloAgro.bosque,
      this.saveStyle,
      super.key});
  final DatosLocales? datos;
  final EstiloAgro initialStyle;
  final Future<void> Function(EstiloAgro)? saveStyle;
  final ThemeMode initialTheme;
  final Future<void> Function(ThemeMode)? saveTheme;
  final String initialApiUrl;
  final Future<void> Function(String)? saveApiUrl;

  @override
  State<AgroSmartApp> createState() => _AgroSmartAppState();
}

class _AgroSmartAppState extends State<AgroSmartApp> {
  late ThemeMode _mode = widget.initialTheme;
  late EstiloAgro _estilo = widget.initialStyle;
  bool _sesionSupabase = false;

  StreamSubscription<AuthState>? _cambiosAuth;
  bool _recuperando = false;
  Timer? _inactividad;

  @override
  void initState() {
    super.initState();
    _cambiosAuth = AgroBackend.instancia?.cambios.listen((evento) {
      if (evento.event == AuthChangeEvent.passwordRecovery && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _recuperarClave());
      }
    });
  }

  @override
  void dispose() {
    _inactividad?.cancel();
    _cambiosAuth?.cancel();
    super.dispose();
  }

  void _renovarInactividad() {
    _inactividad?.cancel();
    if (_sesionSupabase) {
      _inactividad = Timer(const Duration(minutes: 15), () {
        if (mounted && _sesionSupabase) _signOut();
      });
    }
  }

  Future<void> _recuperarClave() async {
    if (_recuperando || !mounted) return;
    final contexto = _navegador.currentContext;
    if (contexto == null) return;
    _recuperando = true;
    final clave = TextEditingController();
    final confirmar = TextEditingController();
    final formulario = GlobalKey<FormState>();
    try {
      final valor = await mostrarDialogoCompleto<String>(
        context: contexto,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Nueva contraseña'),
          content: Form(
              key: formulario,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(
                    controller: clave,
                    obscureText: true,
                    maxLength: 72,
                    decoration: const InputDecoration(
                        labelText: 'Contraseña (mínimo 12 caracteres)'),
                    validator: (v) => FortalezaClave.valida(v ?? '')
                        ? null
                        : 'Contraseña inválida'),
                TextFormField(
                    controller: confirmar,
                    obscureText: true,
                    decoration: const InputDecoration(
                        labelText: 'Confirmar contraseña'),
                    validator: (v) => v == clave.text
                        ? null
                        : 'Las contraseñas no coinciden'),
              ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () {
                  if (formulario.currentState!.validate()) {
                    Navigator.pop(context, clave.text);
                  }
                },
                child: const Text('Cambiar')),
          ],
        ),
      );
      if (valor != null) {
        await AgroBackend.instancia!.cambiarClave(valor);
        await AgroBackend.instancia!.cerrar(todos: true);
        if (_sesionSupabase) _signOut();
        _messenger.currentState?.showSnackBar(const SnackBar(
            content: Text('Contraseña actualizada. Inicia sesión de nuevo.')));
      } else {
        await AgroBackend.instancia!.cerrar();
        if (_sesionSupabase) _signOut();
      }
    } catch (_) {
      _messenger.currentState?.showSnackBar(const SnackBar(
          content:
              Text('No pudimos cambiar la contraseña. Inténtalo de nuevo.')));
    } finally {
      clave.dispose();
      confirmar.dispose();
      _recuperando = false;
    }
  }

  Future<void> _seguridad() async {
    final backend = AgroBackend.instancia;
    final contexto = _navegador.currentContext;
    if (backend == null || contexto == null) return;
    try {
      final accion = await showDialog<String>(
          context: contexto,
          builder: (context) => SimpleDialog(
                title: const Text('Seguridad de la cuenta'),
                children: [
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(context, 'factor'),
                      child: const Text('Añadir autenticador TOTP')),
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(context, 'salir'),
                      child: const Text(
                          'Cerrar sesión en todos los dispositivos')),
                ],
              ));
      if (accion == 'salir') {
        await backend.cerrar(todos: true);
        if (mounted) _signOut();
      }
      if (accion == 'factor' && mounted) {
        final factor = await backend.inscribirFactor();
        final secreto = factor.totp?.secret;
        if (secreto == null || !mounted) {
          throw StateError('Factor no disponible');
        }
        final codigo = TextEditingController();
        final valor = await mostrarDialogoCompleto<String>(
            context: _navegador.currentContext!,
            builder: (context) => AlertDialog(
                  scrollable: true,
                  title: const Text('Configura tu autenticador'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text(
                        'Añade una cuenta TOTP en tu autenticador con esta clave. Conserva el segundo autenticador como respaldo.'),
                    if (factor.totp != null)
                      QrImageView(
                          data: factor.totp!.uri,
                          size: 170,
                          backgroundColor: Colors.white),
                    SelectableText(secreto),
                    TextField(
                        controller: codigo,
                        maxLength: 6,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Código de seis dígitos')),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancelar')),
                    FilledButton(
                        onPressed: () =>
                            Navigator.pop(context, codigo.text.trim()),
                        child: const Text('Verificar')),
                  ],
                ));
        codigo.dispose();
        if (valor == null) {
          await backend.cancelarFactor(factor.id);
          return;
        }
        await backend.verificarFactor(factor.id, valor);
        await backend.invalidarAccesoOffline();
        _messenger.currentState?.showSnackBar(
            const SnackBar(content: Text('Autenticador verificado.')));
      }
    } catch (_) {
      _messenger.currentState?.showSnackBar(const SnackBar(
          content:
              Text('No pudimos completar esta acción. Inténtalo de nuevo.')));
    }
  }

  Future<void> _cambiarEstilo(EstiloAgro estilo) async {
    setState(() => _estilo = estilo);
    if (estilo == EstiloAgro.oscuro) await _changeAppearance(ThemeMode.dark);
    try {
      await widget.saveStyle?.call(estilo);
    } catch (_) {}
  }

  final _messenger = GlobalKey<ScaffoldMessengerState>();

  Future<void> _changeAppearance(ThemeMode mode) async {
    setState(() => _mode = mode);
    try {
      await widget.saveTheme?.call(mode);
    } catch (_) {
      _messenger.currentState?.showSnackBar(const SnackBar(
        content: Text('La apariencia se aplicó solo para esta sesión.'),
      ));
    }
  }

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

  String get _urlApi => widget.initialApiUrl;
  final _navegador = GlobalKey<NavigatorState>();

  ApiAgroSmart? _api;
  DatosLocales? _datosRemotos;
  DatosLocales? get _datos => _datosRemotos ?? widget.datos;

  Future<void> _acceder(String correo, String clave) async {
    final backend = AgroBackend.instancia;
    if (backend != null) {
      await _accederSupabase(backend, correo, clave);
      return;
    }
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
              context: _navegador.currentContext!,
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

  Future<void> _accederSupabase(
      AgroBackend backend, String identificador, String clave) async {
    AgroDatabase? base;
    try {
      final offline = !(await Conexion.consultar()).disponible;
      final organizacionOffline =
          offline ? await backend.accederOffline(identificador, clave) : null;
      if (!offline) await backend.acceder(identificador, clave);
      if (!offline && backend.requiereMfa) {
        final factores = await backend.factores();
        if (factores.isEmpty || !mounted) {
          throw StateError('Verificación requerida');
        }
        final controlador = TextEditingController();
        final codigo = await mostrarDialogoCompleto<String>(
          context: _navegador.currentContext!,
          builder: (context) => AlertDialog(
            title: const Text('Verificación de dos pasos'),
            content: TextField(
                controller: controlador,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(
                    labelText: 'Código de autenticación')),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancelar')),
              FilledButton(
                  onPressed: () =>
                      Navigator.pop(context, controlador.text.trim()),
                  child: const Text('Verificar')),
            ],
          ),
        );
        controlador.dispose();
        if (codigo == null || !RegExp(r'^\d{6}$').hasMatch(codigo)) {
          throw StateError('Verificación requerida');
        }
        await backend.verificarFactor(factores.first.id, codigo);
      }
      final usuario = backend.usuario;
      if (usuario == null) throw StateError('Acceso no disponible');
      final organizaciones =
          offline ? [organizacionOffline!] : await backend.organizaciones();
      if (organizaciones.isEmpty || !mounted) {
        throw StateError('Cuenta sin organización');
      }
      final organizacion = organizaciones.length == 1
          ? organizaciones.single
          : await showDialog<Map<String, dynamic>>(
              context: _navegador.currentContext!,
              builder: (context) => SimpleDialog(
                title: const Text('Elige tu organización'),
                children: [
                  for (final opcion in organizaciones)
                    SimpleDialogOption(
                        onPressed: () => Navigator.pop(context, opcion),
                        child: Text(opcion['nombre'] as String)),
                ],
              ),
            );
      if (organizacion == null || !mounted) {
        throw StateError('Acceso cancelado');
      }
      final org = organizacion['id'] as String;
      if (!RegExp(r'^[a-fA-F0-9-]{36}$').hasMatch(org) ||
          !RegExp(r'^[a-fA-F0-9-]{36}$').hasMatch(usuario.id)) {
        throw const FormatException('Cuenta inválida');
      }
      final nombre =
          usuario.userMetadata?['display_name']?.toString().trim() ?? '';
      final nombreFinal = nombre.isEmpty ? 'Usuario AgroSmart' : nombre;
      final roles = (organizacion['roles'] as List).cast<String>();
      final privilegio =
          roles.contains('propietario') || roles.contains('administrador');
      final productor = roles.contains('productor');
      final alcance = productor
          ? (offline
              ? organizacion['alcance'] as int?
              : await backend.alcanceProductor(org))
          : null;
      if (productor && alcance == null) {
        throw StateError('Verifica tu acceso en línea antes de entrar.');
      }
      if (productor) organizacion['alcance'] = alcance;
      final categoria = privilegio
          ? ''
          : (roles.contains('tecnico') ? '_tecnico' : '_productor_$alcance');
      base = await AgroDatabase.openLocal(
          archivo: 'supabase_${org}_${usuario.id}$categoria.sqlite');
      await base.customStatement(
          "INSERT INTO organizaciones(id,nombre,fecha_actualizacion,estado_sincronizacion) VALUES(?,?,?,'sincronizado') ON CONFLICT(id) DO UPDATE SET nombre=excluded.nombre",
          [org, organizacion['nombre'], utcNowIso()]);
      await base.customStatement(
          'CREATE TABLE IF NOT EXISTS identidad_cliente(id TEXT NOT NULL PRIMARY KEY)');
      final fila = await base
          .customSelect('SELECT id FROM identidad_cliente')
          .getSingleOrNull();
      final cliente = fila?.read<String>('id') ?? newUuidV4();
      if (fila == null) {
        await base.customStatement(
            'INSERT INTO identidad_cliente(id) VALUES(?)', [cliente]);
      }
      final sync = SincronizacionRemota(
          base,
          org,
          cliente,
          (metodo, ruta, [cuerpo]) =>
              backend.sincronizar(org, metodo, ruta, cuerpo));
      final tieneCache = await SyncDao(base).checkpoint(org, cliente) != null;
      if (offline && !tieneCache) {
        throw StateError('Datos locales no disponibles');
      }
      if (!offline) {
        try {
          await sync.sincronizar(reconciliar: true);
        } catch (_) {
          if (!tieneCache) rethrow;
          // Permite abrir la copia existente si una solicitud falla. El monitor
          // de conexión reanuda la sincronización sin perder los cambios.
        }
      }
      final origen = privilegio ? widget.datos : null;
      final traslado =
          origen == null ? null : TrasladoLocal(origen, base, org, usuario.id);
      if (!offline && traslado != null && mounted) {
        final candidatos = await traslado.productoresPendientes();
        if (candidatos.isNotEmpty && mounted) {
          final aceptar = await showDialog<bool>(
            context: _navegador.currentContext!,
            builder: (context) => AlertDialog(
              title: const Text('Recuperar fichas locales'),
              content: Text(
                  'Hay ${candidatos.length} fichas nuevas pendientes en este dispositivo. ¿Quieres copiarlas a ${organizacion['nombre']} y sincronizarlas?'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Más tarde')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Importar y sincronizar')),
              ],
            ),
          );
          if (aceptar == true) {
            try {
              await traslado.preparar(candidatos);
            } catch (_) {
              _messenger.currentState?.showSnackBar(const SnackBar(
                  content: Text(
                      'Algunas fichas necesitan revisión. Los datos siguen guardados.')));
            }
          }
        }
      }
      final datos = DatosLocales(base,
          organizacionRemota: org,
          usuarioRemoto: usuario.id,
          rolesRemotos: roles, sincronizarRemoto: ({onProgress}) async {
        final membresias = await backend.organizaciones();
        final coincidencias = membresias.where((m) => m['id'] == org);
        final vigentes = coincidencias.isEmpty
            ? <String>[]
            : (coincidencias.single['roles'] as List).cast<String>();
        if (vigentes.length != roles.length ||
            !vigentes.toSet().containsAll(roles) ||
            vigentes.isEmpty ||
            (productor && await backend.alcanceProductor(org) != alcance)) {
          await backend.invalidarAccesoOffline();
          if (mounted && _sesionSupabase) {
            _messenger.currentState?.showSnackBar(const SnackBar(
                content:
                    Text('Tus permisos cambiaron. Inicia sesión nuevamente.')));
            _signOut();
          }
          throw StateError('Permisos modificados');
        }
        await sync.sincronizar(onProgress: onProgress);
        await traslado?.confirmar();
      });
      await datos.cargar();
      if (!offline) {
        await backend.guardarAccesoOffline(identificador, clave, organizacion);
      }
      if (!mounted) throw StateError('Acceso cancelado');
      _datosRemotos = datos;
      _sesionSupabase = true;
      _renovarInactividad();
      _signIn(name: nombreFinal, role: roles.join(', '));
    } catch (_) {
      await base?.close();
      if ((await Conexion.consultar()).disponible) {
        try {
          await backend.cerrar();
        } catch (_) {}
      }
      rethrow;
    }
  }

  void _signOut() {
    _inactividad?.cancel();
    final datos = _datosRemotos;
    if (_sesionSupabase) {
      _sesionSupabase = false;
      AgroBackend.instancia!.cerrar().catchError((_) {});
    }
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
      scaffoldMessengerKey: _messenger,
      navigatorKey: _navegador,
      theme: AppTheme.build(Brightness.light, estilo: _estilo),
      darkTheme: AppTheme.build(Brightness.dark, estilo: _estilo),
      themeMode: _mode,
      builder: (context, child) => Appearance(
        mode: _mode,
        change: _changeAppearance,
        estilo: _estilo,
        changeStyle: _cambiarEstilo,
        child: Listener(
            onPointerDown: (_) => _renovarInactividad(),
            child: UpdateGate(navigatorKey: _navegador, child: child!)),
      ),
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
                onSeguridad: _sesionSupabase ? _seguridad : null,
                equipoRemoto: _sesionSupabase,
              )
            : LoginScreen(
                key: const ValueKey('login-screen'),
                onSignIn: _signIn,
                onAcceso: _urlApi.isEmpty && AgroBackend.instancia == null
                    ? null
                    : _acceder,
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
