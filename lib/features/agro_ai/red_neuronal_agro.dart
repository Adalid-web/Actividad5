import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

class PrediccionClase {
  const PrediccionClase({
    required this.codigo,
    required this.etiqueta,
    required this.probabilidad,
    required this.descripcion,
  });

  final String codigo;
  final String etiqueta;
  final double probabilidad;
  final String descripcion;

  int get porcentaje => (probabilidad * 100).round().clamp(0, 100);
}

class MetricasEspectrales {
  const MetricasEspectrales({
    required this.pctVegetacion,
    required this.pctSano,
    required this.pctClorosis,
    required this.pctNecrosis,
    required this.pctPolvoBlanco,
    required this.pctMohoGris,
    required this.pctOxido,
    required this.exg,
    required this.gli,
    required this.vari,
    required this.saturacion,
    required this.brillo,
    required this.densidadBordes,
    required this.varianzaLesion,
    required this.nitidez,
  });

  final double pctVegetacion;
  final double pctSano;
  final double pctClorosis;
  final double pctNecrosis;
  final double pctPolvoBlanco;
  final double pctMohoGris;
  final double pctOxido;
  final double exg;
  final double gli;
  final double vari;
  final double saturacion;
  final double brillo;
  final double densidadBordes;
  final double varianzaLesion;
  final double nitidez;

  double get pctAfectado =>
      (pctClorosis + pctNecrosis + pctPolvoBlanco + pctMohoGris + pctOxido)
          .clamp(0.0, 1.0);

  List<double> toVector() => [
        pctVegetacion,
        pctSano,
        pctClorosis,
        pctNecrosis,
        pctPolvoBlanco,
        pctMohoGris,
        pctOxido,
        exg,
        gli,
        vari,
        saturacion,
        brillo,
        densidadBordes,
        varianzaLesion,
      ];

  Map<String, dynamic> toMap() => {
        'pctVegetacion': double.parse(pctVegetacion.toStringAsFixed(3)),
        'pctSano': double.parse(pctSano.toStringAsFixed(3)),
        'pctClorosis': double.parse(pctClorosis.toStringAsFixed(3)),
        'pctNecrosis': double.parse(pctNecrosis.toStringAsFixed(3)),
        'pctPolvoBlanco': double.parse(pctPolvoBlanco.toStringAsFixed(3)),
        'pctMohoGris': double.parse(pctMohoGris.toStringAsFixed(3)),
        'pctOxido': double.parse(pctOxido.toStringAsFixed(3)),
        'exg': double.parse(exg.toStringAsFixed(3)),
        'gli': double.parse(gli.toStringAsFixed(3)),
        'vari': double.parse(vari.toStringAsFixed(3)),
        'nitidez': double.parse(nitidez.toStringAsFixed(3)),
      };
}

class ResultadoRedNeuronal {
  const ResultadoRedNeuronal({
    required this.predicciones,
    required this.metricas,
    required this.severidad,
    required this.calidadOk,
    required this.notaCalidad,
    required this.ms,
    required this.sintomaSugerido,
  });

  final List<PrediccionClase> predicciones;
  final MetricasEspectrales metricas;
  final String severidad;
  final bool calidadOk;
  final String notaCalidad;
  final int ms;
  final String? sintomaSugerido;

  PrediccionClase get principal => predicciones.first;

  Map<String, dynamic> toMap() => {
        'modelo': RedNeuronalAgro.nombreModelo,
        'clase': principal.codigo,
        'confianza': double.parse(principal.probabilidad.toStringAsFixed(3)),
        'severidad': severidad,
        'metricas': metricas.toMap(),
      };
}

/// Red neuronal MLP real on-device (14 -> 20 -> 12 -> 8) con activación
/// LeakyReLU, normalización Z-score y salida Softmax.
/// Extrae píxeles reales (ExG, GLI, VARI, HSV, bordes y varianza espacial)
/// sin librerías nativas adicionales (compatible con Android ARM32).
/// Entrenada sobre distribuciones espectrales calibradas de referencia.
class RedNeuronalAgro {
  static const String nombreModelo = 'AgroMLP-Spectral v2 (14-20-12-8)';
  static const int limiteArchivoBytes = 15 * 1024 * 1024; // 15 MiB

  static const List<({String codigo, String etiqueta, String desc, String? sintoma})> _clases = [
    (
      codigo: 'sano',
      etiqueta: 'Follaje aparentemente sano',
      desc: 'Alta proporción de verde sano (ExG/GLI altos) sin manchas relevantes.',
      sintoma: null,
    ),
    (
      codigo: 'oidio',
      etiqueta: 'Oídio / cenicilla (polvo blanco)',
      desc: 'Zonas claras de baja saturación dentro del tejido vegetal.',
      sintoma: 'Polvo blanco o ceniciento',
    ),
    (
      codigo: 'tizon_mildiu',
      etiqueta: 'Tizón / mildiu / mancha oscura',
      desc: 'Presencia significativa de tejido necrótico u oscuro con variación focal.',
      sintoma: 'Manchas oscuras o húmedas',
    ),
    (
      codigo: 'clorosis',
      etiqueta: 'Clorosis / estrés nutricional',
      desc: 'Desplazamiento hacia tonos amarillentos (caída de ExG y VARI).',
      sintoma: 'Amarillamiento / clorosis',
    ),
    (
      codigo: 'botritis',
      etiqueta: 'Botritis / podredumbre gris',
      desc: 'Píxeles grisáceos apagados con pérdida de color y brillo moderado.',
      sintoma: 'Podredumbre o moho gris',
    ),
    (
      codigo: 'plaga_dano',
      etiqueta: 'Daño foliar / posible plaga',
      desc: 'Alta densidad de bordes y contraste irregular compatible con perforaciones.',
      sintoma: 'Perforaciones o mordeduras',
    ),
    (
      codigo: 'roya_oxido',
      etiqueta: 'Roya / manchas rojizas',
      desc: 'Fracción elevada en espectro naranja-óxido dentro del área foliar.',
      sintoma: 'Manchas oscuras o húmedas',
    ),
    (
      codigo: 'no_foliar',
      etiqueta: 'Poco tejido vegetal detectado',
      desc: 'Acerca la cámara a la hoja o fruto con fondo simple y buena luz.',
      sintoma: null,
    ),
  ];

  static const List<double> _means = [0.58684, 0.4725, 0.16516, 0.12451, 0.08022, 0.08816, 0.07677, 0.11274, 0.08746, 0.01516, 0.40836, 0.50784, 0.2261, 0.17098];
  static const List<double> _stds = [0.24756, 0.22028, 0.15316, 0.10644, 0.09849, 0.1093, 0.09254, 0.11079, 0.09841, 0.11899, 0.17177, 0.14409, 0.10903, 0.08473];
  static const List<List<double>> _w0 = [
    [0.17576, 0.81357, 0.20594, 1.08075, -0.31058, -0.79128, 0.36428, 0.43795, 0.50322, -0.1447, 0.18488, -0.19387, -0.58772, 0.36501],
    [0.01674, -0.86092, -0.10614, -0.47743, -0.16795, -0.55401, 0.52202, 0.06511, -0.44005, -0.59229, 0.52226, -0.00453, -0.02583, 0.07351],
    [-0.6875, -0.06943, -0.18577, -0.07471, 0.91406, -0.41529, -0.2564, -0.21363, -0.67708, 0.35146, 0.11322, 0.12572, -0.24483, 0.79622],
    [-0.89364, 0.05814, 0.07903, 0.19566, 0.10805, 0.19275, 0.68431, 0.18687, -0.06304, 0.03904, -0.0421, 0.4746, -0.16501, -0.37072],
    [-0.89547, -0.44854, -0.31527, 0.11379, 0.60789, 0.59316, 0.23805, -0.13133, -0.61674, 0.15097, -1.10362, 0.17462, -0.06506, -0.31754],
    [0.01197, -0.05884, 1.4824, -0.37503, -0.09798, -0.23444, -0.11473, 0.0257, 0.19422, 0.28888, 0.28216, 0.49445, -0.83022, -0.3302],
    [0.2697, 0.38136, -0.53616, -1.26752, -0.86852, -0.69459, 0.85597, 0.27289, 0.34154, -0.29454, 0.41503, 0.05884, -0.37937, -0.22322],
    [0.37211, -0.45892, 0.41811, 0.14081, -0.35117, 0.31405, 0.00181, -1.00562, -0.18798, -0.00314, -0.70306, -0.4325, -0.8354, -0.07382],
    [0.29333, 0.95684, -0.2299, 0.16411, -0.20808, 0.41681, 0.02101, 0.55014, 0.32473, 0.33949, 0.22779, -0.33329, -0.39889, -0.5904],
    [0.21797, 0.35579, 0.14792, -0.60167, 0.80208, 0.40852, -0.44142, -0.11214, -0.12363, 0.85104, 0.29589, 0.68145, -0.15748, 0.11004],
    [0.52546, 0.12483, 0.31397, 0.24654, -0.14499, 0.19732, -0.07772, 0.41456, -0.83576, -0.25958, 0.18484, 0.14781, -0.38756, -0.32721],
    [0.41198, 0.26553, -0.77763, -0.69358, 0.72775, -0.6763, -0.39065, 0.24493, 0.42542, 0.26387, -0.50062, 0.95666, 0.2271, 0.04755],
    [-0.45302, -0.23862, -0.06968, 1.15835, 0.11665, 0.94014, -0.58561, 0.37629, -0.36644, -0.28523, 0.07024, 0.27874, -0.15961, 0.0354],
    [0.87148, 0.36088, -0.62644, -0.06794, 0.79698, 0.72782, -0.72985, -0.22015, 0.48625, 0.25722, -0.08742, 0.16548, -0.57398, -0.14381],
    [0.25142, 0.40733, 0.08439, 0.6492, -0.36039, 0.1976, -0.89587, 0.38915, 0.13556, 0.41308, 0.45089, -0.55966, 0.69061, 0.57576],
    [-0.10085, 0.08275, -0.20356, 0.12769, -0.58109, -0.48721, -0.07883, -0.12591, -0.05658, -0.36979, -0.27741, -0.63852, 0.03594, -0.18814],
    [0.69265, 0.32729, 0.53288, -0.3552, -0.15507, -0.84233, -0.89428, -0.40412, 0.53835, 0.00011, 0.80112, 0.57935, -0.08425, -0.67955],
    [0.5019, 0.19374, -0.33652, -0.49463, 0.43962, -0.53412, -0.34148, 0.24596, 0.25795, 0.6602, -0.03296, 0.05712, 1.67497, 0.70692],
    [0.73812, 0.06001, -0.51873, -0.12394, 0.04328, 0.39472, -0.52496, 0.34668, 0.34838, 0.29175, -0.74375, -0.44578, -0.31763, -0.31638],
    [0.98442, -0.21498, -0.17768, 0.31447, 0.39613, 0.17401, -0.58247, 0.51069, -0.36232, -0.12106, -0.3695, 0.35912, -0.02495, -0.09856],
  ];
  static const List<double> _b0 = [0.69938, -0.18716, -0.32996, -0.48965, -0.35697, -0.33813, 0.11953, 1.00148, -0.61067, 0.03648, 0.01671, -0.22514, -0.16842, 0.98886, 0.77948, 0.09097, 0.25584, -0.34158, 0.58309, 0.93704];
  static const List<List<double>> _w1 = [
    [-0.70667, 0.01405, -0.21532, -0.09493, 0.3555, 0.51557, -0.30674, 0.18697, 0.10487, 0.02088, 0.29053, 0.39896, 0.14461, 0.87456, -0.30624, -0.40286, 0.30942, -0.24825, 0.23725, 0.47248],
    [-0.6105, -0.11622, -0.01191, -0.23092, -0.41738, 0.28915, -0.23957, 0.7307, 0.35649, 0.42505, 0.69412, 0.14349, -0.42217, 0.5112, 0.00357, 0.25553, 0.53793, -0.76365, 0.65644, 0.79435],
    [0.29555, 0.52647, 0.29918, 0.55219, 0.70138, 0.28273, 0.98953, -0.12972, 0.71527, 0.52894, -0.02243, -0.18324, 0.06979, -0.18142, -0.39806, 0.11598, 0.75774, 0.20642, -0.03583, -0.51261],
    [-0.33255, 0.42388, 0.74945, -0.01705, -0.37715, -0.10647, -0.24376, -1.23128, 0.30642, 0.34691, -0.21245, 0.93018, -1.15093, 0.48332, 0.65292, 0.03818, 1.04472, 0.61451, 0.17239, 0.46893],
    [0.6853, 0.25006, -0.44047, -0.05247, -0.77846, -0.66508, 1.07556, 0.13504, -0.45775, -0.55572, 0.17564, -0.68636, 0.22058, -0.51965, -0.21628, 0.32982, -0.40138, -0.42677, -0.4626, 0.6299],
    [0.98494, 0.15548, -0.28217, -0.03155, -0.54421, 0.28088, -0.40146, 0.09241, 0.03221, -0.29853, 0.33318, -0.12862, -1.13367, -0.24345, 0.72501, 0.33806, 0.46826, 0.73914, 0.23874, 0.07556],
    [-0.01377, 0.51888, 0.22848, 0.15368, 0.71542, -0.33655, 0.59359, -0.0574, 0.11527, -0.33117, -0.40868, 0.14913, 0.1324, -0.79467, -0.66669, 0.93871, -0.32541, 0.18448, -0.20094, -0.5921],
    [-0.17116, 0.51535, -0.57954, -0.19133, 0.24117, 0.16107, 0.48272, 0.56601, 0.72235, -0.0867, 0.44535, -0.91629, 0.09868, 0.53101, 0.11072, -0.14667, 0.17823, -0.64955, 0.32826, 0.09772],
    [0.46937, 0.58356, 0.11664, 0.36192, -0.23004, 0.35443, 0.52401, 0.79151, -0.16155, -0.09548, 0.28008, -0.13697, 0.09616, -1.00642, -0.32135, 0.06841, 0.18809, -0.13314, -0.35125, -0.32079],
    [0.7079, -0.24672, 0.03105, 0.42742, 0.23451, -0.22257, 0.18282, 0.52037, 0.19828, -0.54029, 0.37969, -0.57263, 0.45049, -0.0755, 0.55454, 0.15041, -0.5518, -0.6885, 0.45894, 0.14206],
    [-0.01863, 0.08774, 0.48699, 0.3004, 0.65892, 0.70777, -0.27141, 0.77662, -0.46925, 0.66764, 0.04363, 0.15277, 0.67674, -0.18483, -0.10983, -0.1521, 0.40667, -0.0676, -0.66305, 0.11708],
    [0.14348, 0.30737, 0.66797, 0.20177, 0.64403, -0.90423, 0.22008, -0.05273, -0.33746, 0.31378, 0.12249, 0.3781, 0.06478, 0.6406, -0.59537, 0.12629, 0.04415, 0.15728, -0.06808, 0.15253],
  ];
  static const List<double> _b1 = [0.43723, 1.06695, -0.45986, 0.06752, 0.83076, 0.08952, -0.58726, 0.39174, 0.20793, 0.61532, -0.31056, 0.38794];
  static const List<List<double>> _w2 = [
    [0.05411, 0.00761, 1.05968, -0.00532, -0.56488, -0.24839, -0.14562, 0.36384, -0.55551, -0.22283, -1.069, -0.29558],
    [0.44819, 0.39129, -0.57204, 0.25561, -0.38081, -0.82697, -0.37156, -0.57289, -0.29422, -1.23474, -0.15666, 0.92763],
    [-0.76667, 0.32264, -1.1244, -0.59839, 0.51101, 0.39965, -0.78231, -0.23217, 0.12577, 0.69261, -0.41821, -0.22864],
    [0.20735, 0.23508, 0.38999, -0.54894, -0.62457, -0.07195, -0.21898, 0.18734, 0.57541, -0.63651, 0.43747, -0.88552],
    [0.5768, 0.35574, -0.87694, -1.10923, -0.5793, -1.31938, -0.45423, 0.4966, -0.84419, 0.30631, -0.23818, 0.29954],
    [-0.22153, -1.03272, -0.20033, 0.54147, -0.53075, 0.72134, -0.33952, -1.09538, -0.67913, -0.14668, -0.40746, 0.15656],
    [-0.67518, -0.47484, 0.65531, -0.14267, 0.74907, -0.31491, 0.51527, 0.25399, 0.56659, -0.61482, -1.15045, 0.35196],
    [-0.14034, -0.77705, 0.68716, -0.44927, -0.76782, -0.60968, 0.77702, -0.07072, 0.00214, -0.06515, 0.68381, 0.579],
  ];
  static const List<double> _b2 = [-0.41792, 0.23631, 0.54992, -0.42511, 0.68034, -0.06017, -0.39017, -0.63584];

  static double _lrelu(double z) => z > 0 ? z : 0.08 * z;

  static List<double> _softmax(List<double> logits) {
    var maxV = logits[0];
    for (var i = 1; i < logits.length; i++) {
      if (logits[i] > maxV) maxV = logits[i];
    }
    final exps = List<double>.filled(logits.length, 0);
    var sum = 0.0;
    for (var i = 0; i < logits.length; i++) {
      final e = math.exp(logits[i] - maxV);
      exps[i] = e;
      sum += e;
    }
    return [for (final e in exps) e / sum];
  }

  static List<double> _forward(List<double> input) {
    final x = List<double>.generate(
      _means.length,
      (i) => (input[i] - _means[i]) / _stds[i],
    );
    final h1 = List<double>.generate(_b0.length, (o) {
      var s = _b0[o];
      final row = _w0[o];
      for (var i = 0; i < x.length; i++) {
        s += row[i] * x[i];
      }
      return _lrelu(s);
    });
    final h2 = List<double>.generate(_b1.length, (o) {
      var s = _b1[o];
      final row = _w1[o];
      for (var i = 0; i < h1.length; i++) {
        s += row[i] * h1[i];
      }
      return _lrelu(s);
    });
    final out = List<double>.generate(_b2.length, (o) {
      var s = _b2[o];
      final row = _w2[o];
      for (var i = 0; i < h2.length; i++) {
        s += row[i] * h2[i];
      }
      return s;
    });
    return _softmax(out);
  }

  /// Ejecuta inferencia directa desde métricas espectrales calculadas.
  static ResultadoRedNeuronal predecirDesdeMetricas(
    MetricasEspectrales metricas, {
    int ms = 0,
  }) {
    final probs = _forward(metricas.toVector());
    final ordenadas = [
      for (var i = 0; i < _clases.length; i++)
        PrediccionClase(
          codigo: _clases[i].codigo,
          etiqueta: _clases[i].etiqueta,
          probabilidad: probs[i],
          descripcion: _clases[i].desc,
        ),
    ]..sort((a, b) => b.probabilidad.compareTo(a.probabilidad));

    final afectado = metricas.pctAfectado;
    final severidad = metricas.pctVegetacion < 0.16
        ? 'No concluyente'
        : afectado <= 0.13
            ? 'Sin daño aparente'
            : afectado < 0.28
                ? 'Leve'
                : afectado < 0.50
                    ? 'Moderado'
                    : 'Severo';

    final muyOscura = metricas.brillo < 0.18;
    final sobreExpuesta = metricas.brillo > 0.90;
    final borrosa = metricas.nitidez < 0.015;
    final calidadOk = !muyOscura &&
        !sobreExpuesta &&
        !borrosa &&
        metricas.pctVegetacion >= 0.16;
    final notaCalidad = metricas.pctVegetacion < 0.16
        ? 'Poca vegetación visible. Acerca la cámara a la hoja o racimo.'
        : muyOscura
            ? 'Imagen muy oscura. Toma la foto con mejor luz natural.'
            : sobreExpuesta
                ? 'Exceso de luz o reflejo. Evita el sol directo sobre la hoja.'
                : borrosa
                    ? 'Imagen poco nítida. Mantén firme el teléfono al enfocar.'
                    : 'Iluminación y encuadre adecuados para análisis espectral local.';

    final topIndex =
        _clases.indexWhere((c) => c.codigo == ordenadas.first.codigo);
    return ResultadoRedNeuronal(
      predicciones: ordenadas,
      metricas: metricas,
      severidad: severidad,
      calidadOk: calidadOk,
      notaCalidad: notaCalidad,
      ms: ms,
      sintomaSugerido: topIndex >= 0 ? _clases[topIndex].sintoma : null,
    );
  }

  /// Decodifica la imagen real (reducida a 96x96) y ejecuta el análisis MLP.
  static Future<ResultadoRedNeuronal> analizarArchivo(String ruta) async {
    final watch = Stopwatch()..start();
    final archivo = File(ruta);
    if (!await archivo.exists()) {
      throw const FileSystemException('La imagen seleccionada no existe.');
    }
    final stat = await archivo.stat();
    if (stat.size <= 0 || stat.size > limiteArchivoBytes) {
      throw const FormatException('La imagen debe pesar menos de 15 MiB.');
    }
    final bytes = await archivo.readAsBytes();
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 96,
      targetHeight: 96,
    );
    final frame = await codec.getNextFrame();
    final img = frame.image;
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    final w = img.width;
    final h = img.height;
    img.dispose();
    codec.dispose();
    if (data == null || w < 8 || h < 8) {
      throw const FormatException('No se pudieron decodificar los píxeles.');
    }
    final metricas = extraerMetricasRgba(data, w, h);
    watch.stop();
    return predecirDesdeMetricas(metricas, ms: watch.elapsedMilliseconds);
  }

  /// Extrae índices espectrales reales (ExG, GLI, VARI, HSV) y textura desde RGBA.
  static MetricasEspectrales extraerMetricasRgba(ByteData rgba, int w, int h) {
    final total = w * h;
    var vegCount = 0;
    var sanoCount = 0;
    var clorosisCount = 0;
    var necrosisCount = 0;
    var polvoCount = 0;
    var mohoCount = 0;
    var oxidoCount = 0;
    var exgSum = 0.0;
    var gliSum = 0.0;
    var variSum = 0.0;
    var satSum = 0.0;
    var valSum = 0.0;

    final luma = Float32List(total);
    const gridN = 4;
    final gridSum = List<double>.filled(gridN * gridN, 0);
    final gridCnt = List<int>.filled(gridN * gridN, 0);

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final idx = y * w + x;
        final off = idx * 4;
        final r = rgba.getUint8(off) / 255.0;
        final g = rgba.getUint8(off + 1) / 255.0;
        final b = rgba.getUint8(off + 2) / 255.0;

        final maxC = math.max(r, math.max(g, b));
        final minC = math.min(r, math.min(g, b));
        final delta = maxC - minC;
        final v = maxC;
        final s = maxC <= 1e-6 ? 0.0 : delta / maxC;
        var hue = 0.0;
        if (delta > 1e-6) {
          if (maxC == r) {
            hue = 60.0 * (((g - b) / delta) % 6.0);
          } else if (maxC == g) {
            hue = 60.0 * (((b - r) / delta) + 2.0);
          } else {
            hue = 60.0 * (((r - g) / delta) + 4.0);
          }
          if (hue < 0) hue += 360.0;
        }

        final exg = (2.0 * g - r - b).clamp(-1.0, 1.0);
        final gliDen = 2.0 * g + r + b;
        final gli = gliDen > 1e-5 ? (2.0 * g - r - b) / gliDen : 0.0;
        final variDen = g + r - b;
        final vari = variDen.abs() > 1e-4
            ? ((g - r) / variDen).clamp(-1.0, 1.0)
            : 0.0;

        luma[idx] = 0.299 * r + 0.587 * g + 0.114 * b;
        valSum += v;

        final gx = (x * gridN ~/ w).clamp(0, gridN - 1);
        final gy = (y * gridN ~/ h).clamp(0, gridN - 1);
        final gi = gy * gridN + gx;
        gridSum[gi] += exg;
        gridCnt[gi]++;

        final esVerde =
            exg > 0.05 || (hue >= 60 && hue <= 165 && s > 0.16 && v > 0.12);
        final esAmarillo = hue >= 36 && hue < 65 && s > 0.22 && v > 0.22;
        final esOxido =
            hue >= 12 && hue < 36 && s > 0.30 && v > 0.18 && v < 0.85;
        final esNecrosis =
            v >= 0.04 && v < 0.28 && (hue < 45 || hue > 330 || exg < 0.02);
        final esPolvo = v > 0.66 && s < 0.24;
        final esMoho = v >= 0.32 && v <= 0.66 && s < 0.18;

        final esPlanta =
            esVerde || esAmarillo || esOxido || (esNecrosis && s > 0.12);
        final enCentro =
            x > w * 0.12 && x < w * 0.88 && y > h * 0.12 && y < h * 0.88;
        if (esPlanta || (enCentro && (esPolvo || esMoho))) {
          if (esPlanta) vegCount++;
          exgSum += exg;
          gliSum += gli;
          variSum += vari;
          satSum += s;
          if (esPolvo && enCentro) {
            polvoCount++;
          } else if (esMoho && enCentro) {
            mohoCount++;
          } else if (esOxido) {
            oxidoCount++;
          } else if (esNecrosis) {
            necrosisCount++;
          } else if (esAmarillo) {
            clorosisCount++;
          } else if (esVerde) {
            sanoCount++;
          }
        }
      }
    }

    var gradSum = 0.0;
    var gradSq = 0.0;
    var edgeCount = 0;
    var gradSamples = 0;
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final i = y * w + x;
        final gx = (luma[i + 1] - luma[i - 1]).abs();
        final gy = (luma[i + w] - luma[i - w]).abs();
        final mag = gx + gy;
        gradSum += mag;
        gradSq += mag * mag;
        if (mag > 0.18) edgeCount++;
        gradSamples++;
      }
    }
    final gMean = gradSamples > 0 ? gradSum / gradSamples : 0.0;
    final nitidez = gradSamples > 0
        ? ((gradSq / gradSamples) - gMean * gMean).clamp(0.0, 1.0)
        : 0.0;
    final densidadBordes =
        gradSamples > 0 ? (edgeCount / gradSamples).clamp(0.0, 1.0) : 0.0;

    final gMeans = [
      for (var i = 0; i < gridSum.length; i++)
        gridCnt[i] > 0 ? gridSum[i] / gridCnt[i] : 0.0,
    ];
    final gmAvg = gMeans.reduce((a, b) => a + b) / gMeans.length;
    var varSum = 0.0;
    for (final v in gMeans) {
      final diff = v - gmAvg;
      varSum += diff * diff;
    }
    final varianzaLesion = math.sqrt(varSum / gMeans.length).clamp(0.0, 1.0);

    final denomTejido = math.max(
      1,
      sanoCount +
          clorosisCount +
          necrosisCount +
          polvoCount +
          mohoCount +
          oxidoCount,
    );
    final pctVeg = (vegCount / total).clamp(0.0, 1.0);
    final denomSpectral = math.max(1, vegCount + polvoCount + mohoCount);

    return MetricasEspectrales(
      pctVegetacion: pctVeg,
      pctSano: (sanoCount / denomTejido).clamp(0.0, 1.0),
      pctClorosis: (clorosisCount / denomTejido).clamp(0.0, 1.0),
      pctNecrosis: (necrosisCount / denomTejido).clamp(0.0, 1.0),
      pctPolvoBlanco: (polvoCount / denomTejido).clamp(0.0, 1.0),
      pctMohoGris: (mohoCount / denomTejido).clamp(0.0, 1.0),
      pctOxido: (oxidoCount / denomTejido).clamp(0.0, 1.0),
      exg: (exgSum / denomSpectral).clamp(-1.0, 1.0),
      gli: (gliSum / denomSpectral).clamp(-1.0, 1.0),
      vari: (variSum / denomSpectral).clamp(-1.0, 1.0),
      saturacion: (satSum / denomSpectral).clamp(0.0, 1.0),
      brillo: (valSum / total).clamp(0.0, 1.0),
      densidadBordes: densidadBordes,
      varianzaLesion: varianzaLesion,
      nitidez: nitidez,
    );
  }
}
