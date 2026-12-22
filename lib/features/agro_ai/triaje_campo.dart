import 'dart:io';
import 'dart:ui' as ui;

/// Metadatos reales verificados localmente de un archivo de imagen.
class InfoImagenLocal {
  const InfoImagenLocal({
    required this.ruta,
    required this.formato,
    required this.bytes,
    this.ancho,
    this.alto,
    this.valida = true,
    this.nota = '',
  });

  final String ruta;
  final String formato;
  final int bytes;
  final int? ancho;
  final int? alto;
  final bool valida;
  final String nota;

  String get tamanoLegible {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String get resolucion =>
      (ancho != null && alto != null) ? '${ancho}x$alto px' : 'no disponible';
}

/// Resultado estructurado del triaje técnico offline por síntomas visibles.
class ResultadoTriaje {
  const ResultadoTriaje({
    required this.titulo,
    required this.hipotesis,
    required this.verificar,
    required this.precaucion,
  });

  final String titulo;
  final List<String> hipotesis;
  final List<String> verificar;
  final String precaucion;
}

class TriajeCampo {
  static const List<String> cultivos = [
    'Vid / Uva',
    'Maíz',
    'Papa',
    'Tomate',
    'Durazno / Frutales',
    'Hortalizas',
  ];

  static const List<String> partes = [
    'Hoja',
    'Fruto / Racimo',
    'Tallo / Brote',
    'Cuello / Raíz',
  ];

  static const List<String> sintomas = [
    'Polvo blanco o ceniciento',
    'Manchas oscuras o húmedas',
    'Amarillamiento / clorosis',
    'Perforaciones o mordeduras',
    'Marchitez o hojas caídas',
    'Podredumbre o moho gris',
    'Daño por helada / granizo',
  ];

  /// Inspecciona la cabecera mágica (igual que `AsistenteIa.cs`) y dimensiones
  /// reales del archivo de imagen sin enviarlo a la red, con límite de 15 MiB.
  static Future<InfoImagenLocal> inspeccionarImagen(String ruta) async {
    final archivo = File(ruta);
    if (!await archivo.exists()) {
      return InfoImagenLocal(
        ruta: ruta,
        formato: 'desconocido',
        bytes: 0,
        valida: false,
        nota: 'No se encontró el archivo en el dispositivo.',
      );
    }
    final stat = await archivo.stat();
    if (stat.size <= 0 || stat.size > 15 * 1024 * 1024) {
      return InfoImagenLocal(
        ruta: ruta,
        formato: 'desconocido',
        bytes: stat.size,
        valida: false,
        nota: 'La imagen debe pesar entre 1 byte y 15 MiB.',
      );
    }
    final bytes = await archivo.readAsBytes();
    final formato = _detectarFormato(bytes);
    if (formato == 'desconocido') {
      return InfoImagenLocal(
        ruta: ruta,
        formato: formato,
        bytes: bytes.length,
        valida: false,
        nota: 'Formato no reconocido. Usa JPEG, PNG o WEBP.',
      );
    }
    int? ancho;
    int? alto;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      ancho = frame.image.width;
      alto = frame.image.height;
      frame.image.dispose();
      codec.dispose();
    } catch (_) {
      // Si el codec no puede decodificar en el entorno actual, conservamos
      // formato y tamaño reales verificados por cabecera.
    }
    final resolucionBaja = ancho != null && alto != null && (ancho < 400 || alto < 400);
    return InfoImagenLocal(
      ruta: ruta,
      formato: formato,
      bytes: bytes.length,
      ancho: ancho,
      alto: alto,
      valida: true,
      nota: resolucionBaja
          ? 'Resolución baja: acerca la cámara al síntoma con buena luz.'
          : 'Imagen lista para registro técnico o envío cuando haya conexión.',
    );
  }

  static String _detectarFormato(List<int> data) {
    if (data.length >= 3 &&
        data[0] == 255 &&
        data[1] == 216 &&
        data[2] == 255) {
      return 'JPEG';
    }
    if (data.length >= 8 &&
        data[0] == 137 &&
        data[1] == 80 &&
        data[2] == 78 &&
        data[3] == 71 &&
        data[4] == 13 &&
        data[5] == 10 &&
        data[6] == 26 &&
        data[7] == 10) {
      return 'PNG';
    }
    if (data.length >= 12 &&
        data[0] == 82 &&
        data[1] == 73 &&
        data[2] == 70 &&
        data[3] == 70 &&
        data[8] == 87 &&
        data[9] == 69 &&
        data[10] == 66 &&
        data[11] == 80) {
      return 'WEBP';
    }
    return 'desconocido';
  }

  /// Genera hipótesis diferenciales y lista de verificación real en campo.
  static ResultadoTriaje evaluar({
    required String cultivo,
    required String parte,
    required String sintoma,
    InfoImagenLocal? imagen,
  }) {
    final hipotesis = <String>[];
    final verificar = <String>[
      'Revisa si el síntoma aparece en plantas aisladas, en bordes o en todo el lote.',
      'Anota la fecha de inicio y si hubo lluvia, riego excesivo o helada reciente.',
    ];

    switch (sintoma) {
      case 'Polvo blanco o ceniciento':
        hipotesis.addAll([
          if (cultivo == 'Vid / Uva')
            'Oídio (Uncinula necator): muy probable si se desprende al frotar y afecta brotes o racimos.'
          else
            'Oídio / cenicilla: polvo superficial en haz o envés con humedad relativa media-alta.',
          'Posible depósito de polvo mineral o residuo seco de aplicación previa.',
        ]);
        verificar.add('Frota suavemente la zona afectada: el oídio deja mancha/olor fúngico y el polvo seco sale limpio.');
        verificar.add('Revisa sombreado excesivo y falta de ventilación en el dosel.');
      case 'Manchas oscuras o húmedas':
        hipotesis.addAll([
          if (cultivo == 'Papa' || cultivo == 'Tomate')
            'Tizón tardío o temprano: lesiones que avanzan tras rocío o lluvia.'
          else if (cultivo == 'Vid / Uva')
            'Mildiu o antracnosis: revisar envés de la hoja en busca de esporulación.'
          else
            'Mancha foliar fúngica o bacteriana favorecida por humedad prolongada.',
          'Quemadura química si coincide con una fumigación reciente en horas calurosas.',
        ]);
        verificar.add('Observa si hay anillos concéntricos, halo amarillo o pelusa blanca en el envés.');
      case 'Amarillamiento / clorosis':
        hipotesis.addAll([
          'Deficiencia nutricional (nitrógeno si empieza en hojas viejas; hierro/zinc si es en hojas jóvenes).',
          'Estrés hídrico (falta de agua o exceso que asfixia raíces).',
          'Posible virosis o daño por ácaros si va acompañado de moteado o deformación.',
        ]);
        verificar.add('Comprueba humedad del suelo a 15 cm y diferencia si el nervio permanece verde.');
      case 'Perforaciones o mordeduras':
        hipotesis.addAll([
          if (cultivo == 'Maíz')
            'Gusano cogollero o larvas masticadoras en cogollo.'
          else
            'Larvas masticadoras, escarabajos o daño de aves/roedores según tamaño del borde.',
          'Si hay bordes raspados plateados, sospechar trips.',
        ]);
        verificar.add('Busca larvas, huevos o excremento dentro del cogollo, brote o envés.');
      case 'Marchitez o hojas caídas':
        hipotesis.addAll([
          'Déficit hídrico o problema de presión/obstrucción en el riego.',
          'Enfermedad vascular o pudrición de cuello/raíz si solo afecta algunas plantas.',
        ]);
        verificar.add('Revisa el cuello de la planta al ras del suelo y verifica si recupera turgencia al atardecer.');
      case 'Podredumbre o moho gris':
        hipotesis.addAll([
          'Botritis / podredumbre gris en tejidos heridos o muy apretados con humedad.',
          'Podredumbre secundaria tras ataque de insectos o rajado de fruto.',
        ]);
        verificar.add('Aísla y retira material muy afectado para reducir inóculo en el lote.');
      case 'Daño por helada / granizo':
        hipotesis.addAll([
          'Necrosis aguda en brotes tiernos y bordes expuestos por baja temperatura.',
          'Heridas mecánicas de impacto con riesgo posterior de entrada de hongos.',
        ]);
        verificar.add('Espera 24-48 h para cuantificar tejido vivo antes de podar o fertilizar.');
      default:
        hipotesis.add('Síntoma inespecífico que requiere observación complementaria en campo.');
    }

    if (imagen != null && imagen.valida) {
      verificar.add(
        'Evidencia verificada localmente: ${imagen.formato} · ${imagen.resolucion} · ${imagen.tamanoLegible}.',
      );
    }

    return ResultadoTriaje(
      titulo: '$cultivo · $parte · $sintoma',
      hipotesis: hipotesis,
      verificar: verificar,
      precaucion:
          'Triaje local orientativo (sin modelo remoto de visión). Confirma el diagnóstico con un técnico agrícola antes de aplicar fitosanitarios.',
    );
  }
}
