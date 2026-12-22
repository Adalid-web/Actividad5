import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as kdf;
import 'dart:math';
import '../database/database.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _KeystoreSession extends LocalStorage {
  static const _storage = FlutterSecureStorage();
  static const _key = 'agrosmart_session_v1';
  const _KeystoreSession();

  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() => _storage.containsKey(key: _key);
  @override
  Future<String?> accessToken() => _storage.read(key: _key);
  @override
  Future<void> removePersistedSession() => _storage.delete(key: _key);
  @override
  Future<void> persistSession(String persistSessionString) =>
      _storage.write(key: _key, value: persistSessionString);
}

class _KeystorePkce implements GotrueAsyncStorage {
  static const _storage = FlutterSecureStorage();
  const _KeystorePkce();
  @override
  Future<String?> getItem({required String key}) =>
      _storage.read(key: 'pkce_$key');
  @override
  Future<void> setItem({required String key, required String value}) =>
      _storage.write(key: 'pkce_$key', value: value);
  @override
  Future<void> removeItem({required String key}) =>
      _storage.delete(key: 'pkce_$key');
}

class AgroBackend {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const publishableKey = String.fromEnvironment(
      'SUPABASE_PUBLISHABLE_KEY',
      defaultValue: String.fromEnvironment('SUPABASE_ANON_KEY'));
  static const redirect = 'agrosmart://auth/callback';
  static AgroBackend? instancia;
  AgroBackend._(this._cliente, this._bloqueo);
  final BloqueoLocal _bloqueo;
  final SupabaseClient _cliente;

  static Future<void> inicializar(AgroDatabase db) async {
    if (url.isEmpty || publishableKey.isEmpty) return;
    await Supabase.initialize(
      debug: false,
      url: url,
      publishableKey: publishableKey,
      authOptions: const FlutterAuthClientOptions(
        localStorage: _KeystoreSession(),
        pkceAsyncStorage: _KeystorePkce(),
        authFlowType: AuthFlowType.pkce,
      ),
    );
    final bloqueo = BloqueoLocal(db);
    await bloqueo.preparar();
    await bloqueo.db.customStatement(
        "CREATE TABLE IF NOT EXISTS verificadores_offline (identificador_hash TEXT PRIMARY KEY, sal TEXT NOT NULL, hash TEXT NOT NULL)");
    instancia = AgroBackend._(Supabase.instance.client, bloqueo);
  }

  Stream<AuthState> get cambios => _cliente.auth.onAuthStateChange;
  User? get usuario => _cliente.auth.currentUser;

  Future<void> acceder(String identificador, String clave) async {
    if (await _bloqueo.activo(identificador)) {
      throw StateError('Acceso temporalmente bloqueado');
    }
    try {
      final response = await _cliente.functions.invoke('auth-login', body: {
        'identifier': identificador.trim(),
        'password': clave,
      });
      final data = Map<String, dynamic>.from(response.data as Map);
      await _cliente.auth.setSession(data['refresh_token'] as String,
          accessToken: data['access_token'] as String);
      await _bloqueo.reiniciar(identificador);
    } on FunctionException catch (error) {
      if (error.status == 401 || error.status == 429) {
        await _bloqueo.fallo(identificador,
            bloqueadoServidor: error.status == 429);
      }
      rethrow;
    }
  }

  static const _seguro = FlutterSecureStorage();
  static String _identificadorHash(String valor) =>
      sha256.convert(utf8.encode(valor.trim().toLowerCase())).toString();
  static Future<List<int>> _derivar(String clave, List<int> sal) async {
    final algoritmo = kdf.Argon2id(
        parallelism: 1, memory: 19456, iterations: 2, hashLength: 32);
    final llave = await algoritmo.deriveKey(
        secretKey: kdf.SecretKey(utf8.encode(clave)), nonce: sal);
    return llave.extractBytes();
  }

  static bool _iguales(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diferencia = 0;
    for (var i = 0; i < a.length; i++) {
      diferencia |= a[i] ^ b[i];
    }
    return diferencia == 0;
  }

  Future<void> guardarAccesoOffline(String identificador, String clave,
      Map<String, dynamic> organizacion) async {
    final user = usuario;
    if (user == null) return;
    if ((await factores()).isNotEmpty) {
      await _seguro.delete(key: 'agrosmart_offline');
      return;
    }
    final id = _identificadorHash(identificador);
    final sal = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final hash = await _derivar(clave, sal);
    final salTexto = base64Encode(sal);
    final hashTexto = base64Encode(hash);
    await _bloqueo.db.customStatement(
        'INSERT OR REPLACE INTO verificadores_offline VALUES(?,?,?)',
        [id, salTexto, hashTexto]);
    // La vinculación guardada en Keystore detecta alteraciones del verificador y organización.
    await _seguro.write(
        key: 'agrosmart_offline',
        value: jsonEncode({
          'id': id,
          'usuario': user.id,
          'organizacion': organizacion,
          'integridad':
              sha256.convert(utf8.encode(salTexto + hashTexto)).toString(),
          'caducidad': DateTime.now()
              .add(const Duration(hours: 24))
              .millisecondsSinceEpoch,
        }));
  }

  Future<Map<String, dynamic>> accederOffline(
      String identificador, String clave) async {
    if (await _bloqueo.activo(identificador)) {
      throw StateError('Acceso temporalmente bloqueado');
    }
    final id = _identificadorHash(identificador);
    final registro = await _seguro.read(key: 'agrosmart_offline');
    try {
      final datos =
          Map<String, dynamic>.from(jsonDecode(registro ?? '{}') as Map);
      if (usuario == null ||
          usuario!.id != datos['usuario'] ||
          requiereMfa ||
          datos['id'] != id ||
          (datos['caducidad'] as int? ?? 0) <=
              DateTime.now().millisecondsSinceEpoch) {
        throw StateError('Acceso offline no disponible');
      }
      // id es un hash hexadecimal de longitud fija, sin texto del usuario.
      final fila = await _bloqueo.db
          .customSelect(
              "SELECT * FROM verificadores_offline WHERE identificador_hash = '$id'")
          .getSingle();
      final sal = fila.read<String>('sal');
      final esperado = fila.read<String>('hash');
      if (sha256.convert(utf8.encode(sal + esperado)).toString() !=
          datos['integridad']) {
        throw StateError('Acceso offline no disponible');
      }
      if (!_iguales(
          await _derivar(clave, base64Decode(sal)), base64Decode(esperado))) {
        throw StateError('Acceso offline no disponible');
      }
      await _bloqueo.reiniciar(identificador);
      return Map<String, dynamic>.from(datos['organizacion'] as Map);
    } catch (_) {
      await _bloqueo.fallo(identificador);
      rethrow;
    }
  }

  Future<void> registrar(
          String nombre, String usuario, String correo, String clave,
          {String? invitacion}) =>
      _cliente.auth.signUp(
        email: correo.trim(),
        password: clave,
        emailRedirectTo: redirect,
        data: {
          'username': usuario.trim(),
          'display_name': nombre.trim(),
          if (invitacion != null && invitacion.trim().isNotEmpty)
            'invitation_code': invitacion.trim(),
        },
      ).then((_) {});

  Future<void> recuperar(String correo) =>
      _cliente.auth.resetPasswordForEmail(correo.trim(), redirectTo: redirect);

  Future<void> cambiarClave(String clave) async {
    await _cliente.auth.updateUser(UserAttributes(password: clave));
    await invalidarAccesoOffline();
    await _cliente.auth.signOut(scope: SignOutScope.global);
  }

  bool get requiereMfa {
    final niveles = _cliente.auth.mfa.getAuthenticatorAssuranceLevel();
    return niveles.nextLevel == AuthenticatorAssuranceLevels.aal2 &&
        niveles.currentLevel != AuthenticatorAssuranceLevels.aal2;
  }

  Future<List<Factor>> factores() async =>
      (await _cliente.auth.mfa.listFactors()).totp;

  Future<AuthMFAEnrollResponse> inscribirFactor() => _cliente.auth.mfa
      .enroll(issuer: 'AgroSmart AI', friendlyName: 'AgroSmart');

  Future<void> invalidarAccesoOffline() =>
      _seguro.delete(key: 'agrosmart_offline');

  Future<void> cancelarFactor(String id) =>
      _cliente.auth.mfa.unenroll(id).then((_) {});

  Future<void> verificarFactor(String id, String codigo) => _cliente.auth.mfa
      .challengeAndVerify(factorId: id, code: codigo)
      .then((_) {});

  Future<void> cerrar({bool todos = false}) async {
    await invalidarAccesoOffline();
    await _cliente.auth
        .signOut(scope: todos ? SignOutScope.global : SignOutScope.local);
  }

  Future<List<Map<String, dynamic>>> organizaciones() async {
    final data = await _cliente.rpc('agro_organizaciones');
    final organizaciones = List<Map<String, dynamic>>.from(data as List);
    if (organizaciones.isNotEmpty) return organizaciones;
    await _cliente.rpc('agro_organizacion_personal');
    final resultado = await _cliente.rpc('agro_organizaciones');
    return List<Map<String, dynamic>>.from(resultado as List);
  }

  Future<int> alcanceProductor(String org) async {
    final data = await _cliente.rpc('agro_alcance', params: {'p_org': org});
    return data as int;
  }

  Future<List<Map<String, dynamic>>> equipo(String org) async {
    final resultado = await _cliente.rpc('agro_equipo', params: {'p_org': org});
    return List<Map<String, dynamic>>.from(resultado as List);
  }

  Future<Map<String, dynamic>> invitar(
      String org, String rol, String correo) async {
    final resultado = await _cliente.rpc('agro_invitar', params: {
      'p_org': org,
      'p_rol': rol,
      'p_correo': correo.trim().isEmpty ? null : correo.trim(),
    });
    return Map<String, dynamic>.from(
        resultado is List ? resultado.single as Map : resultado as Map);
  }

  Future<void> aceptarInvitacion(String codigo) async {
    await _cliente
        .rpc('agro_aceptar_invitacion', params: {'p_codigo': codigo.trim()});
  }

  Future<void> cambiarRol(String org, String miembro, String rol) async {
    await _cliente.rpc('agro_cambiar_rol', params: {
      'p_org': org,
      'p_miembro': miembro,
      'p_rol': rol,
    });
  }

  Future<List<Map<String, dynamic>>> fichasEquipo(String org) async {
    final filas = await _cliente
        .from('productores')
        .select('id,nombre_completo')
        .eq('organizacion_id', org)
        .eq('eliminado', false);
    return List<Map<String, dynamic>>.from(filas);
  }

  Future<void> vincularProductor(
      String org, String productor, String usuario) async {
    await _cliente.rpc('agro_vincular_productor', params: {
      'p_org': org,
      'p_productor': productor,
      'p_usuario': usuario,
    });
  }

  Future<void> transferirPropiedad(
      String org, String miembro, String clave) async {
    await _cliente.functions.invoke('team-transfer', body: {
      'p_org': org,
      'p_miembro': miembro,
      'password': clave,
    });
  }

  Future<Object?> sincronizar(String organizacion, String metodo, String ruta,
      [Object? cuerpo]) async {
    final uri = Uri.parse(ruta);
    if (uri.path == '/sincronizacion/inicial' && metodo == 'GET') {
      return _cliente.rpc('agro_sync_inicial', params: {'p_org': organizacion});
    }
    if (uri.path == '/sincronizacion/push' && metodo == 'POST') {
      final datos = cuerpo as Map;
      return _cliente.rpc('agro_sync_push', params: {
        'p_org': organizacion,
        'p_cliente': datos['clienteId'],
        'p_operaciones': datos['operaciones']
      });
    }
    if (uri.path == '/sincronizacion/pull' && metodo == 'GET') {
      return _cliente.rpc('agro_sync_pull', params: {
        'p_org': organizacion,
        'p_cliente': uri.queryParameters['clienteId'],
        'p_cursor': int.parse(uri.queryParameters['cursor'] ?? '0'),
        'p_limite': int.parse(uri.queryParameters['limite'] ?? '100')
      });
    }
    throw UnsupportedError('Acción no disponible');
  }
}

abstract final class FortalezaClave {
  static bool valida(String clave) =>
      clave.length >= 12 &&
      clave.length <= 72 &&
      utf8.encode(clave).length <= 72;
  static int puntuacion(String clave) => [
        clave.length >= 12,
        RegExp(r'[a-z]').hasMatch(clave) && RegExp(r'[A-Z]').hasMatch(clave),
        RegExp(r'[0-9]').hasMatch(clave),
        RegExp(r'[^A-Za-z0-9]').hasMatch(clave),
      ].where((v) => v).length;
}

class BloqueoLocal {
  BloqueoLocal(this.db, {DateTime Function()? reloj})
      : ahora = reloj ?? DateTime.now;
  final AgroDatabase db;
  final DateTime Function() ahora;
  static const duracion = Duration(minutes: 15);
  static const maximo = 5;
  String _id(String identificador) => sha256
      .convert(utf8.encode(identificador.trim().toLowerCase()))
      .toString();

  Future<void> preparar() => db.customStatement(
      'CREATE TABLE IF NOT EXISTS intentos_acceso_locales(identificador_hash TEXT PRIMARY KEY, intentos INTEGER NOT NULL, inicio INTEGER NOT NULL, bloqueado_hasta INTEGER NOT NULL)');

  Future<bool> activo(String identificador) async {
    final id = _id(identificador);
    final fila = await db
        .customSelect(
            "SELECT bloqueado_hasta FROM intentos_acceso_locales WHERE identificador_hash = '$id'")
        .getSingleOrNull();
    return fila != null &&
        fila.read<int>('bloqueado_hasta') > ahora().millisecondsSinceEpoch;
  }

  Future<void> fallo(String identificador,
      {bool bloqueadoServidor = false}) async {
    final id = _id(identificador);
    final instante = ahora().millisecondsSinceEpoch;
    await db.transaction(() async {
      final fila = await db
          .customSelect(
              "SELECT * FROM intentos_acceso_locales WHERE identificador_hash = '$id'")
          .getSingleOrNull();
      final inicio = fila?.read<int>('inicio') ?? instante;
      final vigente = instante - inicio < duracion.inMilliseconds;
      final intentos = bloqueadoServidor
          ? maximo
          : (vigente ? fila?.read<int>('intentos') ?? 0 : 0) + 1;
      final bloqueado =
          intentos >= maximo ? instante + duracion.inMilliseconds : 0;
      await db.customStatement(
          'INSERT OR REPLACE INTO intentos_acceso_locales VALUES(?,?,?,?)',
          [id, intentos, vigente ? inicio : instante, bloqueado]);
    });
  }

  Future<void> reiniciar(String identificador) => db.customStatement(
      'DELETE FROM intentos_acceso_locales WHERE identificador_hash=?',
      [_id(identificador)]);
}
