import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class VersionAgro {
  const VersionAgro(
      {required this.nombre,
      required this.codigo,
      required this.minimo,
      required this.hash,
      required this.tamano,
      required this.notas,
      required this.obligatoria,
      required this.url});

  factory VersionAgro.fromJson(Map<String, dynamic> datos) {
    final version = VersionAgro(
        nombre: datos['version_name'] as String,
        codigo: datos['version_code'] as int,
        minimo: datos['min_supported_code'] as int,
        hash: datos['apk_sha256'] as String,
        tamano: datos['apk_size'] as int,
        notas: datos['release_notes'] as String,
        obligatoria: datos['mandatory'] == true,
        url: Uri.parse(datos['url'] as String));
    if (version.codigo <= 0 ||
        version.minimo < 0 ||
        version.minimo > version.codigo ||
        version.tamano <= 0 ||
        version.tamano > 1024 * 1024 * 1024 ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(version.hash) ||
        version.url.scheme != 'https' ||
        version.url.userInfo.isNotEmpty) {
      throw const FormatException('Metadatos de actualización inválidos.');
    }
    return version;
  }

  final String nombre, hash, notas;
  final int codigo, minimo, tamano;
  final bool obligatoria;
  final Uri url;
  bool esNueva(int instalada) => codigo > instalada;
  bool exigeActualizar(int instalada) => obligatoria || instalada < minimo;
}

class UpdateService {
  static const _canal = MethodChannel('agrosmart/actualizacion');
  static const _origen = String.fromEnvironment('SUPABASE_URL');
  static const _clave = String.fromEnvironment('SUPABASE_ANON_KEY',
      defaultValue: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'));
  static const _canalVersion =
      String.fromEnvironment('UPDATE_CHANNEL', defaultValue: 'stable');

  static bool get habilitado =>
      !const bool.fromEnvironment('AGRO_ACADEMIC') &&
      Platform.isAndroid && _origen.isNotEmpty && _clave.isNotEmpty;

  Future<int> versionInstalada() async =>
      (await _canal.invokeMethod<int>('version'))!;

  Future<VersionAgro?> buscar() async {
    if (!habilitado) return null;
    final origen = Uri.parse(_origen);
    if (origen.scheme != 'https') {
      throw const FormatException('Configuración inválida.');
    }
    final codigo = await versionInstalada();
    final instalacion = await _canal.invokeMethod<String>('installation_id');
    final respuesta = await http
        .post(origen.resolve('/functions/v1/app-update-check'),
            headers: {
              'apikey': _clave,
              'Authorization': 'Bearer $_clave',
              'Content-Type': 'application/json'
            },
            body: jsonEncode({
              'version_code': codigo,
              'channel': _canalVersion,
              'installation_id': instalacion
            }))
        .timeout(const Duration(seconds: 15));
    if (respuesta.statusCode != 200) {
      throw const HttpException('No pudimos conectar.');
    }
    final datos = jsonDecode(respuesta.body) as Map<String, dynamic>;
    final metadata = datos['update'];
    if (metadata == null) return null;
    final version = VersionAgro.fromJson(metadata as Map<String, dynamic>);
    if (version.url.host != origen.host || version.url.port != origen.port) {
      throw const FormatException('Origen de descarga inválido.');
    }
    return version.esNueva(codigo) ? version : null;
  }

  static Future<bool> verificar(File archivo, VersionAgro version) async {
    if (await archivo.length() != version.tamano) return false;
    return (await sha256.bind(archivo.openRead()).first).toString() ==
        version.hash.toLowerCase();
  }

  Future<bool> descargarEInstalar(
      VersionAgro version, void Function(double) progreso) async {
    if (!version.esNueva(await versionInstalada())) {
      throw const FormatException('Versión inválida.');
    }
    final carpeta =
        Directory('${(await getTemporaryDirectory()).path}/agro_updates');
    await carpeta.create(recursive: true);
    final archivo = File('${carpeta.path}/actualizacion.apk');
    final cliente = http.Client();
    IOSink? salida;
    try {
      final peticion = http.Request('GET', version.url)
        ..followRedirects = false;
      final respuesta =
          await cliente.send(peticion).timeout(const Duration(seconds: 30));
      if (respuesta.statusCode != 200) {
        throw const HttpException('Descarga no disponible.');
      }
      salida = archivo.openWrite();
      var recibidos = 0;
      await for (final bloque
          in respuesta.stream.timeout(const Duration(seconds: 30))) {
        recibidos += bloque.length;
        if (recibidos > version.tamano) {
          throw const FormatException('Tamaño inválido.');
        }
        salida.add(bloque);
        progreso(recibidos / version.tamano);
      }
      await salida.close();
      salida = null;
      if (!await verificar(archivo, version)) {
        throw const FormatException('Archivo inválido.');
      }
      return await _canal
              .invokeMethod<bool>('instalar', {'codigo': version.codigo}) ??
          false;
    } catch (_) {
      await salida?.close();
      if (await archivo.exists()) await archivo.delete();
      rethrow;
    } finally {
      cliente.close();
    }
  }
}
