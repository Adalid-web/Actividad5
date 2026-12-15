import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiAgroSmart {
  ApiAgroSmart(String url, {bool permitirLaboratorioLocal = false})
      : base = Uri.parse(url) {
    final local = permitirLaboratorioLocal &&
        base.scheme == 'http' &&
        base.host == '127.0.0.1';
    if ((!local && base.scheme != 'https') ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        (base.path.isNotEmpty && base.path != '/')) {
      throw const FormatException('Configura una URL HTTPS de la API.');
    }
  }

  final Uri base;
  final _cliente = http.Client();
  String? token;

  Future<Object?> solicitar(String metodo, String ruta, [Object? cuerpo]) {
    final req = http.Request(metodo, base.resolve(ruta));
    if (cuerpo != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(cuerpo);
    }
    return _enviar(req);
  }

  Future<String> analizar(String organizacion, String consulta,
      [String? imagen]) async {
    final req = http.MultipartRequest(
        'POST', base.resolve('/api/organizaciones/$organizacion/ia/analizar'));
    req.fields['consulta'] = consulta;
    if (imagen != null) {
      req.files.add(await http.MultipartFile.fromPath('imagen', imagen));
    }
    final resultado = await _enviar(req) as Map<String, dynamic>;
    return resultado['respuesta'] as String;
  }

  Future<Object?> _enviar(http.BaseRequest req) async {
    req.followRedirects = false;
    final jwt = token;
    if (jwt != null) req.headers['Authorization'] = 'Bearer $jwt';
    final respuesta = await (() async {
      final flujo = await _cliente.send(req);
      return http.Response.fromStream(flujo);
    })()
        .timeout(const Duration(seconds: 75));
    if (respuesta.statusCode < 200 || respuesta.statusCode >= 300) {
      throw ErrorApiRemota(respuesta.statusCode);
    }
    return respuesta.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(respuesta.bodyBytes));
  }

  void cerrar() {
    token = null;
    _cliente.close();
  }
}

class ErrorApiRemota implements Exception {
  const ErrorApiRemota(this.estado);
  final int estado;
  @override
  String toString() => switch (estado) {
        401 => 'Credenciales incorrectas o sesión vencida.',
        403 => 'La cuenta no tiene permiso para esta operación.',
        429 => 'Demasiadas solicitudes. Intenta más tarde.',
        _ => 'El servidor respondió con el código $estado.',
      };
}
