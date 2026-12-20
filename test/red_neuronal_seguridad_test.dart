import 'package:agrosmart_ai_frontend/core/data/api_agrosmart.dart';
import 'package:agrosmart_ai_frontend/core/data/conectividad.dart';
import 'package:agrosmart_ai_frontend/features/agro_ai/red_neuronal_agro.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('RedNeuronalAgro clasifica hoja sana, oídio, clorosis y no foliar', () {
    final sano = RedNeuronalAgro.predecirDesdeMetricas(
      const MetricasEspectrales(
        pctVegetacion: 0.80,
        pctSano: 0.88,
        pctClorosis: 0.05,
        pctNecrosis: 0.02,
        pctPolvoBlanco: 0.02,
        pctMohoGris: 0.02,
        pctOxido: 0.01,
        exg: 0.30,
        gli: 0.25,
        vari: 0.20,
        saturacion: 0.58,
        brillo: 0.48,
        densidadBordes: 0.14,
        varianzaLesion: 0.06,
        nitidez: 0.08,
      ),
    );
    expect(sano.principal.codigo, 'sano');
    expect(sano.principal.porcentaje, greaterThan(80));
    expect(sano.severidad, 'Sin daño aparente');

    final oidio = RedNeuronalAgro.predecirDesdeMetricas(
      const MetricasEspectrales(
        pctVegetacion: 0.70,
        pctSano: 0.48,
        pctClorosis: 0.09,
        pctNecrosis: 0.04,
        pctPolvoBlanco: 0.32,
        pctMohoGris: 0.05,
        pctOxido: 0.02,
        exg: 0.14,
        gli: 0.11,
        vari: 0.08,
        saturacion: 0.30,
        brillo: 0.67,
        densidadBordes: 0.21,
        varianzaLesion: 0.18,
        nitidez: 0.07,
      ),
    );
    expect(oidio.principal.codigo, 'oidio');
    expect(oidio.sintomaSugerido, 'Polvo blanco o ceniciento');

    final clorosis = RedNeuronalAgro.predecirDesdeMetricas(
      const MetricasEspectrales(
        pctVegetacion: 0.72,
        pctSano: 0.33,
        pctClorosis: 0.56,
        pctNecrosis: 0.04,
        pctPolvoBlanco: 0.02,
        pctMohoGris: 0.02,
        pctOxido: 0.03,
        exg: 0.06,
        gli: 0.05,
        vari: -0.07,
        saturacion: 0.54,
        brillo: 0.63,
        densidadBordes: 0.12,
        varianzaLesion: 0.11,
        nitidez: 0.07,
      ),
    );
    expect(clorosis.principal.codigo, 'clorosis');

    final noFoliar = RedNeuronalAgro.predecirDesdeMetricas(
      const MetricasEspectrales(
        pctVegetacion: 0.05,
        pctSano: 0.10,
        pctClorosis: 0.10,
        pctNecrosis: 0.25,
        pctPolvoBlanco: 0.20,
        pctMohoGris: 0.25,
        pctOxido: 0.10,
        exg: -0.05,
        gli: -0.04,
        vari: -0.05,
        saturacion: 0.20,
        brillo: 0.50,
        densidadBordes: 0.20,
        varianzaLesion: 0.10,
        nitidez: 0.06,
      ),
    );
    expect(noFoliar.principal.codigo, 'no_foliar');
    expect(noFoliar.calidadOk, isFalse);
  });

  test('extraerMetricasRgba calcula ExG/GLI/vegetación sobre píxeles reales', () {
    const w = 16;
    const h = 16;
    final bytes = ByteData(w * h * 4);
    for (var i = 0; i < w * h; i++) {
      final off = i * 4;
      bytes.setUint8(off, 40); // R
      bytes.setUint8(off + 1, 160); // G
      bytes.setUint8(off + 2, 45); // B
      bytes.setUint8(off + 3, 255); // A
    }
    final metricas = RedNeuronalAgro.extraerMetricasRgba(bytes, w, h);
    expect(metricas.pctVegetacion, greaterThan(0.95));
    expect(metricas.pctSano, greaterThan(0.95));
    expect(metricas.exg, greaterThan(0.7));
  });

  test('ApiAgroSmart valida seguridad URL, LAN privada y token sin CRLF', () {
    expect(
      () => ApiAgroSmart('http://example.com'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => ApiAgroSmart('http://192.168.1.10:5000'),
      throwsA(isA<FormatException>()),
    );
    final lan = ApiAgroSmart(
      'http://192.168.1.10:5000',
      permitirLanPrivada: true,
    );
    addTearDown(lan.cerrar);
    expect(() => lan.token = 'abc\r\nEvil: 1', throwsA(isA<FormatException>()));
    expect(
      () => lan.solicitar('GET', '//evil.com/steal'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => ApiAgroSmart('http://8.8.8.8', permitirLanPrivada: true),
      throwsA(isA<FormatException>()),
    );
  });

  test('Conexion.detalle detecta Ethernet con Internet y Ethernet LAN local',
      () async {
    const canal = MethodChannel('agrosmart/conectividad');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(canal, null));

    messenger.setMockMethodCallHandler(canal, (call) async {
      if (call.method == 'detalle') {
        return {
          'tipo': 'ethernet',
          'ethernetConectado': true,
          'tieneInternet': true,
          'redLocal': false,
          'medida': false,
          'interfaz': 'eth0',
          'ipLocal': '192.168.1.44',
          'velocidadMbps': 100,
        };
      }
      return 'ethernet';
    });

    final eth = await Conexion.detalle();
    expect(eth.conexion, Conexion.ethernet);
    expect(eth.conexion.esEthernet, isTrue);
    expect(eth.conexion.disponible, isTrue);
    expect(eth.resumen, contains('eth0'));
    expect(eth.resumen, contains('100 Mbps'));

    messenger.setMockMethodCallHandler(canal, (call) async {
      return {
        'tipo': 'ethernet_local',
        'ethernetConectado': true,
        'tieneInternet': false,
        'redLocal': true,
        'medida': false,
        'interfaz': 'eth0',
        'ipLocal': '192.168.1.44',
      };
    });
    final lan = await Conexion.detalle();
    expect(lan.conexion, Conexion.ethernetLocal);
    expect(lan.conexion.esEthernet, isTrue);
    expect(lan.conexion.disponible, isFalse);
    expect(lan.redLocal, isTrue);
  });
}
