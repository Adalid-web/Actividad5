import 'package:flutter/services.dart';

enum Conexion {
  sinInternet,
  wifi,
  datos,
  ethernet,
  ethernetLocal,
  internet;

  bool get disponible =>
      this != Conexion.sinInternet && this != Conexion.ethernetLocal;

  bool get esEthernet =>
      this == Conexion.ethernet || this == Conexion.ethernetLocal;

  String get etiqueta => switch (this) {
        Conexion.sinInternet => 'Sin internet',
        Conexion.wifi => 'Wi-Fi',
        Conexion.datos => 'Datos móviles',
        Conexion.ethernet => 'Ethernet',
        Conexion.ethernetLocal => 'Ethernet LAN',
        Conexion.internet => 'Internet',
      };

  static Conexion _desdeCodigo(String? codigo) => switch (codigo) {
        'wifi' => Conexion.wifi,
        'datos' => Conexion.datos,
        'ethernet' => Conexion.ethernet,
        'ethernet_local' => Conexion.ethernetLocal,
        'internet' => Conexion.internet,
        _ => Conexion.sinInternet,
      };

  static Future<Conexion> consultar() async {
    const canal = MethodChannel('agrosmart/conectividad');
    try {
      return _desdeCodigo(await canal.invokeMethod<String>('consultar'));
    } on PlatformException {
      return Conexion.sinInternet;
    } on MissingPluginException {
      return Conexion.sinInternet;
    }
  }

  static Future<EstadoRed> detalle() async {
    const canal = MethodChannel('agrosmart/conectividad');
    try {
      final mapa = await canal.invokeMapMethod<String, dynamic>('detalle');
      if (mapa != null) {
        return EstadoRed(
          conexion: _desdeCodigo(mapa['tipo']?.toString()),
          ethernetConectado: mapa['ethernetConectado'] == true,
          tieneInternet: mapa['tieneInternet'] == true,
          redLocal: mapa['redLocal'] == true,
          medida: mapa['medida'] == true,
          interfaz: mapa['interfaz']?.toString(),
          ipLocal: mapa['ipLocal']?.toString(),
          velocidadMbps: (mapa['velocidadMbps'] as num?)?.toInt(),
        );
      }
    } catch (_) {
      // Compatibilidad con canales/mocks que solo responden 'consultar'.
    }
    final c = await consultar();
    return EstadoRed(
      conexion: c,
      ethernetConectado: c.esEthernet,
      tieneInternet: c.disponible,
      redLocal: c == Conexion.ethernetLocal,
    );
  }
}

/// Estado detallado de red incluyendo detección de adaptadores Ethernet
/// (con acceso a Internet o únicamente en red local LAN).
class EstadoRed {
  const EstadoRed({
    this.conexion = Conexion.sinInternet,
    this.ethernetConectado = false,
    this.tieneInternet = false,
    this.redLocal = false,
    this.medida = false,
    this.interfaz,
    this.ipLocal,
    this.velocidadMbps,
  });

  final Conexion conexion;
  final bool ethernetConectado;
  final bool tieneInternet;
  final bool redLocal;
  final bool medida;
  final String? interfaz;
  final String? ipLocal;
  final int? velocidadMbps;

  String get resumen {
    final partes = <String>[conexion.etiqueta];
    if (interfaz != null && interfaz!.isNotEmpty) {
      partes.add(interfaz!);
    }
    if (ipLocal != null && ipLocal!.isNotEmpty) {
      partes.add(ipLocal!);
    }
    if (velocidadMbps != null && velocidadMbps! > 0) {
      partes.add('$velocidadMbps Mbps');
    }
    return partes.join(' · ');
  }
}
