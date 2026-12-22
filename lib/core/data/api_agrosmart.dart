import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiAgroSmart {
  ApiAgroSmart(
    String url, {
    bool permitirLaboratorioLocal = false,
    bool permitirLanPrivada = false,
  }) : base = Uri.parse(url) {
    final esLoopback = base.host == '127.0.0.1' || base.host == 'localhost';
    final esLocalPermitido = permitirLaboratorioLocal &&
        base.scheme == 'http' &&
        esLoopback;
    final esLanPermitida = permitirLanPrivada &&
        base.scheme == 'http' &&
        _esIpPrivadaRfc1918(base.host);

    if ((!esLocalPermitido && !esLanPermitida && base.scheme != 'https') ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        (base.path.isNotEmpty && base.path != '/')) {
      throw const FormatException('Configura una URL HTTPS de la API.');
    }
  }

  static const int limiteRespuestaBytes = 10 * 1024 * 1024; // 10 MiB

  final Uri base;
  final _cliente = http.Client();
  String? _token;

  String? get token => _token;
  set token(String? valor) {
    if (valor == null || valor.isEmpty) {
      _token = null;
      return;
    }
    if (valor.contains('\r') ||
        valor.contains('\n') ||
        valor.length > 4096) {
      throw const FormatException('Token de sesión inválido.');
    }
    _token = valor;
  }

  static bool _esIpPrivadaRfc1918(String host) {
    final partes = host.split('.');
    if (partes.length != 4) return false;
    final octetos = <int>[];
    for (final p in partes) {
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return false;
      octetos.add(n);
    }
    return octetos[0] == 10 ||
        (octetos[0] == 172 && octetos[1] >= 16 && octetos[1] <= 31) ||
        (octetos[0] == 192 && octetos[1] == 168);
  }

  Uri _resolverRutaSegura(String ruta) {
    if (!ruta.startsWith('/') || ruta.startsWith('//') || ruta.contains('..')) {
      throw const FormatException('Ruta de API inválida.');
    }
    final destino = base.resolve(ruta);
    if (destino.origin != base.origin) {
      throw const FormatException('Redirección fuera del origen bloqueada.');
    }
    return destino;
  }

  Future<Object?> solicitar(String metodo, String ruta, [Object? cuerpo]) {
    final req = http.Request(metodo, _resolverRutaSegura(ruta));
    req.headers['Accept'] = 'application/json';
    if (cuerpo != null) {
      req.headers['Content-Type'] = 'application/json; charset=utf-8';
      req.body = jsonEncode(cuerpo);
    }
    return _enviar(req);
  }

  Future<String> analizar(
    String organizacion,
    String consulta, [
    String? imagen,
    Map<String, dynamic>? metadatosRedNeuronal,
  ]) async {
    if (!RegExp(r'^[a-fA-F0-9-]{36}$').hasMatch(organizacion)) {
      throw const FormatException('Identificador de organización inválido.');
    }
    final req = http.MultipartRequest(
      'POST',
      _resolverRutaSegura('/api/organizaciones/$organizacion/ia/analizar'),
    );
    req.headers['Accept'] = 'application/json';
    req.fields['consulta'] = consulta;
    if (metadatosRedNeuronal != null && metadatosRedNeuronal.isNotEmpty) {
      req.fields['analisisLocal'] = jsonEncode(metadatosRedNeuronal);
    }
    if (imagen != null) {
      req.files.add(await http.MultipartFile.fromPath('imagen', imagen));
    }
    final resultado = await _enviar(req) as Map<String, dynamic>;
    final texto = resultado['respuesta'];
    if (texto is! String || texto.isEmpty) {
      throw const ErrorApiRemota(502);
    }
    return texto;
  }

  Future<Object?> _enviar(http.BaseRequest req) async {
    req.followRedirects = false;
    final jwt = _token;
    if (jwt != null) req.headers['Authorization'] = 'Bearer $jwt';
    final respuesta = await (() async {
      final flujo = await _cliente.send(req);
      final bytes = <int>[];
      await for (final chunk in flujo.stream) {
        if (bytes.length + chunk.length > limiteRespuestaBytes) {
          throw const ErrorApiRemota(413);
        }
        bytes.addAll(chunk);
      }
      return http.Response.bytes(bytes, flujo.statusCode, headers: flujo.headers);
    })()
        .timeout(const Duration(seconds: 75));
    if (respuesta.statusCode >= 300 && respuesta.statusCode < 400) {
      throw const ErrorApiRemota(502);
    }
    if (respuesta.statusCode < 200 || respuesta.statusCode >= 300) {
      throw ErrorApiRemota(respuesta.statusCode);
    }
    return respuesta.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(respuesta.bodyBytes));
  }

  void cerrar() {
    _token = null;
    _cliente.close();
  }
}

class ErrorApiRemota implements Exception {
  const ErrorApiRemota(this.estado);
  final int estado;
  @override
  String toString() => switch (estado) {
        400 => 'La solicitud contiene datos inválidos.',
        401 => 'Credenciales incorrectas o sesión vencida.',
        403 => 'La cuenta no tiene permiso para esta operación.',
        413 => 'La respuesta o el archivo supera el límite permitido.',
        429 => 'Demasiadas solicitudes. Intenta más tarde.',
        502 || 503 => 'El servicio remoto no está disponible temporalmente.',
        _ => 'El servidor respondió con el código $estado.',
      };
}
