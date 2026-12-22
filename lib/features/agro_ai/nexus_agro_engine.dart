import '../../core/data/datos_locales.dart';
import '../../core/database/inventory_repository.dart';

/// Modos de ejecución inspirados en `MODES` de Nexus AI 4.0 (`models.py`).
enum ModoIa {
  auto('Auto', 'Selecciona el enfoque ideal según la consulta.'),
  rapido('ECO', 'Respuesta breve y directa al grano.'),
  detallado('Balanceado', 'Análisis completo con pasos prácticos.'),
  equipo('Equipo', 'Coordina múltiples especialistas agrícolas.');

  const ModoIa(this.etiqueta, this.descripcion);
  final String etiqueta;
  final String descripcion;
}

/// Intenciones clasificadas de forma determinista antes de invocar modelos
/// remotos (patrón `routing.py` / `conversation.py` de Nexus AI 4.0).
enum IntencionIa {
  saludo,
  ayuda,
  calculo,
  dosis,
  resumen,
  inventario,
  proyeccion,
  productores,
  parcelas,
  lotes,
  actividades,
  sincronizacion,
  plagas,
  riegoSuelo,
  fertilizacion,
  clima,
  diagnostico,
  consultaGeneral,
}

/// Registro verificable de la ejecución de cada especialista (`activity` en
/// Nexus AI 4.0).
class ActividadAgente {
  const ActividadAgente({
    required this.nombre,
    required this.estado,
    required this.tarea,
    required this.ms,
    required this.resumen,
  });

  final String nombre;
  final String estado; // completado | omitido | error
  final String tarea;
  final int ms;
  final String resumen;
}

class AlertaInsumoSnapshot {
  const AlertaInsumoSnapshot({
    required this.nombre,
    required this.saldo,
    required this.minimo,
    required this.unidad,
  });

  final String nombre;
  final double saldo;
  final double minimo;
  final String unidad;
}

class ActividadResumenSnapshot {
  const ActividadResumenSnapshot({
    required this.titulo,
    required this.estado,
    required this.fecha,
    this.parcela = '',
  });

  final String titulo;
  final String estado;
  final DateTime fecha;
  final String parcela;
}

class LoteResumenSnapshot {
  const LoteResumenSnapshot({
    required this.cultivo,
    required this.variedad,
    required this.parcela,
    required this.estado,
  });

  final String cultivo;
  final String variedad;
  final String parcela;
  final String estado;
}

class ProyeccionInsumoSnapshot {
  const ProyeccionInsumoSnapshot({
    required this.nombre,
    required this.unidad,
    required this.estimado14Dias,
    required this.saldoActual,
  });

  final String nombre;
  final String unidad;
  final double estimado14Dias;
  final double saldoActual;

  bool get riesgoFaltante => saldoActual < estimado14Dias;
}

/// Foto instantánea de los datos locales reales de la organización activa.
class DatosSnapshot {
  const DatosSnapshot({
    this.organizacion = '',
    this.productores = 0,
    this.comunidades = const [],
    this.parcelas = 0,
    this.hectareasTotales = 0,
    this.lotes = const [],
    this.insumos = 0,
    this.alertas = const [],
    this.proyecciones = const [],
    this.actividades = const [],
    this.movimientos = 0,
    this.pendientesSync = 0,
    this.conflictosSync = 0,
    this.hayDatosLocales = false,
  });

  final String organizacion;
  final int productores;
  final List<String> comunidades;
  final int parcelas;
  final double hectareasTotales;
  final List<LoteResumenSnapshot> lotes;
  final int insumos;
  final List<AlertaInsumoSnapshot> alertas;
  final List<ProyeccionInsumoSnapshot> proyecciones;
  final List<ActividadResumenSnapshot> actividades;
  final int movimientos;
  final int pendientesSync;
  final int conflictosSync;
  final bool hayDatosLocales;

  int get actividadesVencidas {
    final ahora = DateTime.now();
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    return actividades
        .where((a) =>
            (a.estado == 'pendiente' || a.estado == 'en_progreso') &&
            a.fecha.isBefore(hoy))
        .length;
  }

  int get actividadesHoy {
    final ahora = DateTime.now();
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    final manana = DateTime(hoy.year, hoy.month, hoy.day + 1);
    return actividades
        .where((a) =>
            (a.estado == 'pendiente' || a.estado == 'en_progreso') &&
            !a.fecha.isBefore(hoy) &&
            a.fecha.isBefore(manana))
        .length;
  }

  int get actividadesProximas {
    final ahora = DateTime.now();
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    final manana = DateTime(hoy.year, hoy.month, hoy.day + 1);
    final fin = DateTime(hoy.year, hoy.month, hoy.day + 7);
    return actividades
        .where((a) =>
            (a.estado == 'pendiente' || a.estado == 'en_progreso') &&
            !a.fecha.isBefore(manana) &&
            a.fecha.isBefore(fin))
        .length;
  }

  int get actividadesCompletadas =>
      actividades.where((a) => a.estado == 'completada').length;

  /// Construye una foto actualizada desde la base SQLite de `DatosLocales`.
  static Future<DatosSnapshot> desdeLocal(DatosLocales? datos) async {
    if (datos == null) return const DatosSnapshot();

    final productoresItems = datos.modulos[1]?.items ?? const [];
    final comunidadesSet = <String>{};
    for (final p in productoresItems) {
      final c = p.subtitle.trim();
      if (c.isNotEmpty) comunidadesSet.add(c);
    }

    final parcelasItems = datos.modulos[2]?.items ?? const [];
    var haTotal = 0.0;
    for (final p in parcelasItems) {
      final raw = p.campos['superficie_ha'];
      if (raw is num && raw.isFinite) {
        haTotal += raw.toDouble();
      } else if (raw != null) {
        haTotal += double.tryParse(raw.toString()) ?? 0;
      }
    }

    final lotesItems = datos.modulos[3]?.items ?? const [];
    final lotes = lotesItems
        .map((l) => LoteResumenSnapshot(
              cultivo: l.title,
              variedad: l.subtitle.isNotEmpty
                  ? (l.campos['variedad']?.toString() ?? '')
                  : '',
              parcela: l.subtitle,
              estado: l.campos['estado_cultivo']?.toString() ?? 'planificado',
            ))
        .toList();

    final insumosItems = datos.modulos[4]?.items ?? const [];
    final movimientosItems = datos.modulos[6]?.items ?? const [];
    final actividadesItems = datos.modulos[5]?.items ?? const [];
    final actividades = <ActividadResumenSnapshot>[];
    for (final a in actividadesItems) {
      final rawFecha = a.campos['fecha_programada']?.toString();
      final fecha = rawFecha == null
          ? DateTime.now()
          : (DateTime.tryParse(rawFecha)?.toLocal() ?? DateTime.now());
      actividades.add(ActividadResumenSnapshot(
        titulo: a.title,
        estado: a.campos['estado_actividad']?.toString() ?? 'pendiente',
        fecha: fecha,
        parcela: a.subtitle,
      ));
    }
    actividades.sort((a, b) => a.fecha.compareTo(b.fecha));

    final alertas = datos.alertas
        .map((a) => AlertaInsumoSnapshot(
              nombre: a.nombre,
              saldo: a.saldo,
              minimo: a.minimo,
              unidad: a.unidad,
            ))
        .toList();

    // Proyección mediana de 8 semanas (sin duplicar lógica SQL).
    final proyecciones = <ProyeccionInsumoSnapshot>[];
    try {
      final filas = await datos.consultar(
        "SELECT m.insumo_id, i.nombre, u.abreviatura, m.cantidad, "
        "m.fecha_actualizacion FROM movimientos_inventario m "
        "JOIN insumos_agricolas i ON i.id=m.insumo_id AND i.organizacion_id=m.organizacion_id "
        "JOIN unidades_medida u ON u.id=i.unidad_medida_id AND u.organizacion_id=i.organizacion_id "
        "WHERE m.organizacion_id=? AND m.tipo_movimiento='salida' AND i.eliminado=0 "
        "AND NOT EXISTS (SELECT 1 FROM movimientos_inventario r WHERE "
        "r.organizacion_id=m.organizacion_id AND r.movimiento_revertido_id=m.id)",
      );
      final hoy = DateTime.now().toUtc();
      final semanas = <String, List<double>>{};
      final nombres = <String, String>{};
      final unidades = <String, String>{};
      for (final fila in filas) {
        final rawFecha = fila.read<String>('fecha_actualizacion');
        final fecha = DateTime.tryParse(rawFecha);
        if (fecha == null || fecha.isAfter(hoy)) continue;
        final dias = hoy.difference(fecha).inDays;
        if (dias >= 56) continue;
        final id = fila.read<String>('insumo_id');
        final valores = semanas.putIfAbsent(id, () => List.filled(8, 0));
        valores[dias ~/ 7] += fila.read<double>('cantidad');
        nombres[id] = fila.read<String>('nombre');
        unidades[id] = fila.read<String>('abreviatura');
      }
      for (final entry in semanas.entries) {
        final activas = entry.value.where((v) => v > 0).length;
        if (activas < 4) continue;
        final ordenadas = [...entry.value]..sort();
        final estimacion = ordenadas[3] + ordenadas[4];
        final saldo = await InventoryDao(datos.db)
            .saldo(datos.idOrganizacion, entry.key);
        proyecciones.add(ProyeccionInsumoSnapshot(
          nombre: nombres[entry.key]!,
          unidad: unidades[entry.key]!,
          estimado14Dias: estimacion,
          saldoActual: saldo,
        ));
      }
    } catch (_) {
      // Si la tabla no tiene datos o falla una consulta auxiliar, seguimos con
      // el resto de información local verificada.
    }

    return DatosSnapshot(
      organizacion: datos.organizacion,
      productores: productoresItems.length,
      comunidades: comunidadesSet.toList()..sort(),
      parcelas: parcelasItems.length,
      hectareasTotales: haTotal,
      lotes: lotes,
      insumos: insumosItems.length,
      alertas: alertas,
      proyecciones: proyecciones,
      actividades: actividades,
      movimientos: movimientosItems.length,
      pendientesSync: datos.pendientes,
      conflictosSync: datos.conflictos,
      hayDatosLocales: true,
    );
  }
}

class RespuestaIa {
  const RespuestaIa({
    required this.texto,
    required this.especialista,
    required this.intencion,
    required this.modo,
    required this.origen,
    required this.ms,
    this.actividades = const [],
    this.sugerencias = const [],
  });

  final String texto;
  final String especialista;
  final IntencionIa intencion;
  final ModoIa modo;
  final String origen; // Local · Nexus | Remoto
  final int ms;
  final List<ActividadAgente> actividades;
  final List<String> sugerencias;
}

class RecomendacionDinamica {
  const RecomendacionDinamica({
    required this.titulo,
    required this.detalle,
    required this.prioridad, // alta | media | info
    required this.consultaSugerida,
  });

  final String titulo;
  final String detalle;
  final String prioridad;
  final String consultaSugerida;
}

class _FichaCultivo {
  const _FichaCultivo({
    required this.patron,
    required this.nombre,
    required this.riesgos,
    required this.riego,
    required this.revisiones,
    required this.nutricion,
  });

  final String patron;
  final String nombre;
  final List<String> riesgos;
  final String riego;
  final List<String> revisiones;
  final String nutricion;
}

/// Motor local determinista inspirado en Nexus AI 4.0:
/// - Normalización y clasificación de intención previa a cualquier modelo remoto.
/// - Calculadora aritmética exacta y cálculo de dosis agrícolas sin `eval`.
/// - Coordinación de especialistas con registro de tiempos (`ActividadAgente`).
/// - Filtro anti-repetición adaptado de `models.py`.
/// - Guardas contra respuestas engañosas sobre imágenes o archivos.
class NexusAgroEngine {
  static const String version = 'Nexus Agro 4.0 · Local';

  static const List<String> consultasRapidas = [
    'Resumen de finca',
    'Alertas de stock',
    'Actividades hoy',
    'Mis cultivos',
    'Dosis 2.5 kg/ha en 3 ha',
    'Plagas en vid',
    'Riego y suelo',
    'Estado de sincronización',
  ];

  static const List<_FichaCultivo> _cultivos = [
    _FichaCultivo(
      patron: r'\b(vid|uva|vinedo|parral|moscatel)\b',
      nombre: 'Vid / Uva',
      riesgos: [
        'Oídio (polvo blanco/ceniciento en hojas y bayas jóvenes).',
        'Mildiu (manchas aceitosas en el haz y pelusa blanca en el envés tras lluvias).',
        'Botritis / podredumbre gris en racimos apretados con humedad alta.',
        'Arañuela roja y trips en brotes tiernos con calor seco.',
      ],
      riego:
          'Evitar encharcamientos y mojar racimos al final del día. Priorizar riego dirigido al suelo en floración y cuajado; reducir ligeramente cerca de cosecha para mejorar calidad.',
      revisiones: [
        'Revisar haz y envés de hojas del tercio medio e interior del dosel.',
        'Comprobar aireación del racimo y presencia de rocío retenido.',
        'Anotar porcentaje de plantas afectadas y si el síntoma está en bordes o en foco.',
      ],
      nutricion:
          'Vigilar clorosis férrica (amarillamiento entre venas en hojas jóvenes) en suelos alcalinos. Ajustar nitrógeno según vigor del brote para no favorecer exceso de follaje.',
    ),
    _FichaCultivo(
      patron: r'\b(maiz|choclo)\b',
      nombre: 'Maíz',
      riesgos: [
        'Gusano cogollero (hojas rasgadas o perforadas con excremento en el cogollo).',
        'Pulgón y chicharrita en periodos secos.',
        'Roya o tizón foliar en condiciones de humedad prolongada.',
      ],
      riego:
          'Etapas críticas de humedad: germinación, floración (espigamiento) y llenado de grano. El estrés hídrico en floración reduce fuertemente el rendimiento.',
      revisiones: [
        'Inspeccionar el cogollo de al menos 20 plantas en zigzag por lote.',
        'Verificar uniformidad de emergencia y color verde del tallo.',
        'Buscar galerías o daño en raíz si hay plantas volcadas.',
      ],
      nutricion:
          'Hojas inferiores en "V" amarillenta suelen apuntar a falta de nitrógeno; tonos violáceos en plántula a baja disponibilidad de fósforo o frío.',
    ),
    _FichaCultivo(
      patron: r'\b(papa|patata)\b',
      nombre: 'Papa',
      riesgos: [
        'Tizón tardío (manchas húmedas oscuras con borde pálido tras neblina o lluvia).',
        'Polilla de la papa y gorgojo de los Andes.',
        'Pulgón y mosca blanca (vectores de virus).',
      ],
      riego:
          'Mantener humedad uniforme desde estolonización hasta llenado de tubérculo. Evitar ciclos bruscos de sequía y riego abundante para reducir rajaduras.',
      revisiones: [
        'Revisar hojas bajas y bordes húmedos del lote al amanecer.',
        'Confirmar altura y cierre del aporque para proteger tubérculos.',
        'Revisar tallo en cuello por manchas negras o pudrición.',
      ],
      nutricion:
          'Demanda alta de potasio para llenado y calidad del tubérculo; evitar exceso de nitrógeno tardío que prolonga el follaje y aumenta sensibilidad a hongos.',
    ),
    _FichaCultivo(
      patron: r'\b(tomate|jitomate)\b',
      nombre: 'Tomate',
      riesgos: [
        'Tizón temprano (manchas con anillos concéntricos en hojas viejas).',
        'Mosca blanca, trips y minador de hoja.',
        'Polilla del tomate (Tuta absoluta) en hojas y frutos.',
        'Podredumbre apical del fruto asociada a riego irregular y déficit de calcio.',
      ],
      riego:
          'Riego frecuente y constante en la base sin mojar follaje. Evitar fluctuaciones extremas para prevenir rajado de fruto y pudrición apical.',
      revisiones: [
        'Revisar envés de hojas jóvenes y trampas cromáticas si existen.',
        'Observar frutos verdes y maduros en la zona del cáliz.',
        'Asegurar tutorado y ventilación entre hileras.',
      ],
      nutricion:
          'Equilibrar potasio y calcio durante cuajado y engorde; verificar que la conductividad del suelo no bloquee la absorción por salinidad.',
    ),
    _FichaCultivo(
      patron: r'\b(durazno|duraznero|melocoton|frutal|manzana|ciruela)\b',
      nombre: 'Frutales / Durazno',
      riesgos: [
        'Torque o cloca (hojas abullonadas, deformadas y rojizas en brotación).',
        'Monilia (podredumbre parda en flor y fruto).',
        'Cochinilla, pulgón y mosca de la fruta.',
      ],
      riego:
          'Priorizar humedad profunda en brotación, floración y engorde de fruto. Evitar saturación prolongada junto al cuello del árbol.',
      revisiones: [
        'Inspeccionar brotes nuevos, heridas de poda y frutos momificados.',
        'Comprobar trampas de monitoreo y daños por helada tardía en yemas.',
      ],
      nutricion:
          'Aportar materia orgánica en banda y revisar posibles carencias de zinc o hierro en brotes apicales.',
    ),
    _FichaCultivo(
      patron: r'\b(cebolla|ajo|aji|pimiento|hortaliza|lechuga|zanahoria)\b',
      nombre: 'Hortalizas',
      riesgos: [
        'Trips (plateado y raspado fino en hojas).',
        'Mildiu y manchas foliares en alta humedad.',
        'Pudriciones de cuello y raíz en suelos compactados.',
      ],
      riego:
          'Riegos cortos y bien drenados ajustados a raíces superficiales. Evitar mojar la corona en la tarde para reducir hongos.',
      revisiones: [
        'Revisar la base de la planta y la aireación superficial del suelo.',
        'Comprobar si el amarillamiento afecta una franja (riego) o plantas aisladas (plaga/raíz).',
      ],
      nutricion:
          'Incorporar compost maduro bien descompuesto y fraccionar fertilización según etapa vegetativa.',
    ),
  ];

  /// Normaliza texto en español: minúsculas y sin diacríticos.
  static String normalizar(String texto) {
    const origen = 'áéíóúàèìòùäëïöüâêîôûñçÁÉÍÓÚÀÈÌÒÙÄËÏÖÜÂÊÎÔÛÑÇ';
    const destino = 'aeiouaeiouaeiouaeiouncaeiouaeiouaeiouaeiounc';
    final buf = StringBuffer();
    final lower = texto.toLowerCase();
    for (var i = 0; i < lower.length; i++) {
      final ch = lower[i];
      final idx = origen.indexOf(ch);
      buf.write(idx >= 0 ? destino[idx] : ch);
    }
    return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Clasifica la intención de la consulta (determinista, sin red).
  static IntencionIa clasificar(String texto) {
    final q = normalizar(texto).replaceAll(RegExp(r'^[¡¿]+|[!?.]+$'), '');
    if (q.isEmpty) return IntencionIa.ayuda;

    if (RegExp(r'^(hola|buenas|buen dia|buenos dias|buenas tardes|buenas noches|hey|hi|hello)\b')
        .hasMatch(q) &&
        q.split(' ').length <= 5) {
      return IntencionIa.saludo;
    }
    if (RegExp(r'\b(que puedes hacer|ayuda|comandos|opciones|como funcionas|menu|capacidades)\b')
        .hasMatch(q)) {
      return IntencionIa.ayuda;
    }
    if (RegExp(r'\b(dosis|hectarea|ha\b|mezcla|dilucion|caldo|regla de tres|porcentaje de)\b')
            .hasMatch(q) &&
        RegExp(r'\d').hasMatch(q)) {
      return IntencionIa.dosis;
    }
    if (_extraerExpresionMatematica(q) != null) {
      return IntencionIa.calculo;
    }
    if (RegExp(r'\b(resumen|informe|panorama|reporte|estado general|diagnostico general|todo)\b')
        .hasMatch(q)) {
      return IntencionIa.resumen;
    }
    if (RegExp(r'\b(proyeccion|consumo|duracion|faltante|14 dias|semanas|cuanto alcanza|reponer)\b')
        .hasMatch(q)) {
      return IntencionIa.proyeccion;
    }
    if (RegExp(r'\b(inventario|stock|insumo|insumos|alerta|alertas|minimo|bajo|agotado|saldo)\b')
        .hasMatch(q)) {
      return IntencionIa.inventario;
    }
    if (RegExp(r'\b(sincroniz|pendiente|pendientes|conflicto|conflictos|cola|subir|offline|internet)\b')
        .hasMatch(q)) {
      return IntencionIa.sincronizacion;
    }
    if (RegExp(r'\b(productor|productores|comunidad|comunidades|socio|socios)\b')
        .hasMatch(q)) {
      return IntencionIa.productores;
    }
    if (RegExp(r'\b(parcela|parcelas|superficie|hectareas totales|terreno|finca)\b')
        .hasMatch(q)) {
      return IntencionIa.parcelas;
    }
    if (RegExp(r'\b(lote|lotes|cultivo|cultivos|siembra|cosecha|variedad|variedades)\b')
        .hasMatch(q) &&
        !RegExp(r'\b(plaga|hongo|mancha|enfermedad|oidio|mildiu|riego|fertiliz)\b')
            .hasMatch(q)) {
      return IntencionIa.lotes;
    }
    if (RegExp(r'\b(actividad|actividades|agenda|planificacion|vencida|vencidas|tarea|tareas|hoy|proxim|calendario)\b')
        .hasMatch(q)) {
      return IntencionIa.actividades;
    }
    if (RegExp(r'\b(plaga|plagas|enfermedad|hongo|oidio|mildiu|botritis|tizon|pulgon|arana|aranuela|mosca|trips|cogollero|polilla|cochinilla|roya|torque|monilia|gusano|insecto|bicho|mancha|manchas|polvo blanco)\b')
        .hasMatch(q)) {
      return IntencionIa.plagas;
    }
    if (RegExp(r'\b(riego|regar|agua|humedad|sequia|drenaje|suelo|tierra|ph|compact|encharc|marchit)\b')
        .hasMatch(q)) {
      return IntencionIa.riegoSuelo;
    }
    if (RegExp(r'\b(fertiliz|abono|compost|nutri|nitrogeno|fosforo|potasio|calcio|hierro|clorosis|amarill|urea)\b')
        .hasMatch(q)) {
      return IntencionIa.fertilizacion;
    }
    if (RegExp(r'\b(helada|graniz|lluvia|clima|viento|temperatura|calor|frio)\b')
        .hasMatch(q)) {
      return IntencionIa.clima;
    }
    if (RegExp(r'\b(imagen|foto|diagnost|sintoma|hoja|fruto|tallo|raiz|inspeccion)\b')
        .hasMatch(q)) {
      return IntencionIa.diagnostico;
    }
    return IntencionIa.consultaGeneral;
  }

  /// Ejecuta la consulta localmente coordinando especialistas según el modo.
  static RespuestaIa responder(
    String consulta, {
    required DatosSnapshot datos,
    ModoIa modo = ModoIa.auto,
  }) {
    final totalWatch = Stopwatch()..start();
    final limpia = consulta.trim();
    final intencion = clasificar(limpia);
    final q = normalizar(limpia);

    final usarEquipo = modo == ModoIa.equipo ||
        (modo == ModoIa.auto &&
            (intencion == IntencionIa.resumen || _esMultitema(q)));

    final actividades = <ActividadAgente>[];
    String texto;
    String especialista;
    List<String> sugerencias = const [];

    if (usarEquipo &&
        intencion != IntencionIa.saludo &&
        intencion != IntencionIa.calculo &&
        intencion != IntencionIa.dosis) {
      final (resp, specs) = _coordinarEquipo(limpia, q, intencion, datos, modo);
      texto = resp;
      especialista = 'Coordinador Agrícola (${specs.length} especialistas)';
      actividades.addAll(specs);
      sugerencias = _sugerenciasPara(intencion, datos);
    } else {
      final stepWatch = Stopwatch()..start();
      final (spec, body, next) = _ejecutarEspecialista(
        limpia,
        q,
        intencion,
        datos,
        modo == ModoIa.rapido,
      );
      stepWatch.stop();
      especialista = spec;
      texto = _limpiarRepeticion(body);
      sugerencias = next;
      actividades.add(ActividadAgente(
        nombre: spec,
        estado: 'completado',
        tarea: _descripcionTarea(intencion),
        ms: stepWatch.elapsedMilliseconds,
        resumen: 'Análisis local verificado sin conexión.',
      ));
    }

    totalWatch.stop();
    return RespuestaIa(
      texto: texto,
      especialista: especialista,
      intencion: intencion,
      modo: modo,
      origen: 'Local · Nexus',
      ms: totalWatch.elapsedMilliseconds,
      actividades: actividades,
      sugerencias: sugerencias,
    );
  }

  /// Genera recomendaciones dinámicas basadas en los datos REALES locales.
  static List<RecomendacionDinamica> recomendacionesReales(
      DatosSnapshot datos) {
    final recs = <RecomendacionDinamica>[];

    if (datos.alertas.isNotEmpty) {
      final criticos = datos.alertas.take(2).map((a) => a.nombre).join(', ');
      recs.add(RecomendacionDinamica(
        titulo: '${datos.alertas.length} insumo(s) en stock crítico',
        detalle:
            'Reponer pronto: $criticos. Verifica saldos antes de programar nuevas aplicaciones.',
        prioridad: 'alta',
        consultaSugerida: 'Alertas de stock',
      ));
    }

    final enRiesgo =
        datos.proyecciones.where((p) => p.riesgoFaltante).toList();
    if (enRiesgo.isNotEmpty) {
      final nombres = enRiesgo.take(2).map((p) => p.nombre).join(', ');
      recs.add(RecomendacionDinamica(
        titulo: 'Posible faltante en 14 días',
        detalle:
            'Según el consumo de las últimas 8 semanas, $nombres podría no cubrir la próxima quincena.',
        prioridad: 'alta',
        consultaSugerida: 'Proyección de consumo',
      ));
    }

    if (datos.actividadesVencidas > 0) {
      recs.add(RecomendacionDinamica(
        titulo: '${datos.actividadesVencidas} actividad(es) vencida(s)',
        detalle:
            'Reprograma o marca como completadas las labores atrasadas para mantener la planificación real.',
        prioridad: 'alta',
        consultaSugerida: 'Actividades pendientes',
      ));
    } else if (datos.actividadesHoy > 0) {
      recs.add(RecomendacionDinamica(
        titulo: '${datos.actividadesHoy} actividad(es) para hoy',
        detalle: 'Registra observaciones y fechas al finalizar cada labor.',
        prioridad: 'media',
        consultaSugerida: 'Actividades hoy',
      ));
    }

    if (datos.conflictosSync > 0) {
      recs.add(RecomendacionDinamica(
        titulo: '${datos.conflictosSync} conflicto(s) de sincronización',
        detalle: 'Revisa Sincronización antes de seguir editando registros.',
        prioridad: 'alta',
        consultaSugerida: 'Estado de sincronización',
      ));
    } else if (datos.pendientesSync > 0) {
      recs.add(RecomendacionDinamica(
        titulo: '${datos.pendientesSync} cambio(s) pendiente(s) de subida',
        detalle:
            'Tus registros están guardados en el dispositivo. Se enviarán al volver la conexión.',
        prioridad: 'info',
        consultaSugerida: 'Estado de sincronización',
      ));
    }

    final cultivosUnicos = <String>{
      for (final l in datos.lotes) l.cultivo.trim()
    }..removeWhere((e) => e.isEmpty);
    if (cultivosUnicos.isNotEmpty) {
      final primero = cultivosUnicos.first;
      final ficha = _buscarCultivo(normalizar(primero));
      if (ficha != null) {
        recs.add(RecomendacionDinamica(
          titulo: 'Seguimiento para ${ficha.nombre}',
          detalle: ficha.revisiones.first,
          prioridad: 'info',
          consultaSugerida: 'Plagas en ${ficha.nombre.split(' ').first.toLowerCase()}',
        ));
      } else {
        recs.add(RecomendacionDinamica(
          titulo: 'Lotes activos: ${cultivosUnicos.take(3).join(", ")}',
          detalle:
              'Realiza inspecciones periódicas en campo y adjunta fotos si detectas síntomas.',
          prioridad: 'info',
          consultaSugerida: 'Mis cultivos',
        ));
      }
    }

    if (recs.isEmpty) {
      recs.add(const RecomendacionDinamica(
        titulo: 'Sin alertas críticas registradas',
        detalle:
            'Usa el asistente para consultar plagas, riego, cálculo de dosis o registrar una inspección de campo.',
        prioridad: 'info',
        consultaSugerida: 'Resumen de finca',
      ));
    }

    return recs;
  }

  /// Detector simple de repetición en texto (adaptado de `repeated()` en
  /// Nexus AI 4.0 `models.py`).
  static bool esRepetitivo(String texto) {
    final lineas = texto
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'^\s*[-*•#\d.) ]+'), '').trim())
        .where((l) => l.length > 22)
        .map((l) => l.toLowerCase())
        .toList();
    return lineas.toSet().length < lineas.length;
  }

  static String _limpiarRepeticion(String texto) {
    final vistos = <String>{};
    final salida = <String>[];
    for (final linea in texto.split('\n')) {
      final clave = linea
          .replaceFirst(RegExp(r'^\s*[-*•#\d.) ]+'), '')
          .trim()
          .toLowerCase();
      if (clave.length > 24 && !vistos.add(clave)) continue;
      salida.add(linea);
    }
    return salida.join('\n').trim();
  }

  /// Guardas inspiradas en `checked_text()` de Nexus AI 4.0 (`routing.py`):
  /// evita afirmar acciones de servidor no verificadas o diagnósticos
  /// definitivos de imagen sin modelo remoto.
  static String validarSalidaRemota(String texto) {
    if (RegExp(
      r'(?:he guardado en el servidor|subido a la nube|archivo \.zip creado|sandbox:)',
      caseSensitive: false,
    ).hasMatch(texto)) {
      return '$texto\n\nNota local: verifica los archivos y registros guardados directamente en el dispositivo.';
    }
    return texto;
  }

  static bool _esMultitema(String q) {
    var temas = 0;
    if (RegExp(r'inventario|stock|insumo|alerta|faltante').hasMatch(q)) temas++;
    if (RegExp(r'actividad|agenda|vencid|hoy|planific').hasMatch(q)) temas++;
    if (RegExp(r'parcela|lote|cultivo|productor').hasMatch(q)) temas++;
    if (RegExp(r'plaga|enfermedad|oidio|mildiu|hongo|mancha|sintoma').hasMatch(q)) {
      temas++;
    }
    if (RegExp(r'riego|suelo|agua|humedad|fertiliz|abono').hasMatch(q)) temas++;
    if (RegExp(r'sincroniz|pendiente|conflicto').hasMatch(q)) temas++;
    return temas >= 2;
  }

  static (String, List<ActividadAgente>) _coordinarEquipo(
    String consulta,
    String q,
    IntencionIa intencion,
    DatosSnapshot datos,
    ModoIa modo,
  ) {
    final plan = <IntencionIa>[];
    if (intencion == IntencionIa.resumen) {
      plan.addAll([
        IntencionIa.parcelas,
        IntencionIa.inventario,
        IntencionIa.actividades,
        IntencionIa.sincronizacion,
      ]);
    } else {
      if (RegExp(r'inventario|stock|insumo|alerta|faltante').hasMatch(q)) {
        plan.add(IntencionIa.inventario);
      }
      if (RegExp(r'actividad|agenda|vencid|hoy|planific').hasMatch(q)) {
        plan.add(IntencionIa.actividades);
      }
      if (RegExp(r'parcela|lote|cultivo|productor').hasMatch(q)) {
        plan.add(IntencionIa.lotes);
      }
      if (RegExp(r'plaga|enfermedad|oidio|mildiu|hongo|mancha|sintoma')
          .hasMatch(q)) {
        plan.add(IntencionIa.plagas);
      }
      if (RegExp(r'riego|suelo|agua|humedad').hasMatch(q)) {
        plan.add(IntencionIa.riegoSuelo);
      }
      if (RegExp(r'fertiliz|abono|nutri|clorosis|amarill').hasMatch(q)) {
        plan.add(IntencionIa.fertilizacion);
      }
      if (RegExp(r'sincroniz|pendiente|conflicto').hasMatch(q)) {
        plan.add(IntencionIa.sincronizacion);
      }
      if (plan.isEmpty) {
        plan.add(intencion);
        if (datos.alertas.isNotEmpty) plan.add(IntencionIa.inventario);
        if (datos.actividadesVencidas > 0 || datos.actividadesHoy > 0) {
          plan.add(IntencionIa.actividades);
        }
      }
    }

    final secciones = <String>[];
    final actividades = <ActividadAgente>[];
    for (final item in plan.take(4)) {
      final w = Stopwatch()..start();
      final (spec, body, _) =
          _ejecutarEspecialista(consulta, q, item, datos, false);
      w.stop();
      actividades.add(ActividadAgente(
        nombre: spec,
        estado: 'completado',
        tarea: _descripcionTarea(item),
        ms: w.elapsedMilliseconds,
        resumen: 'Informe consolidado por el coordinador.',
      ));
      secciones.add('▸ $spec\n$body');
    }

    final encabezado = intencion == IntencionIa.resumen
        ? 'Informe consolidado${datos.organizacion.isNotEmpty ? " · ${datos.organizacion}" : ""}'
        : 'Análisis en equipo (${actividades.length} especialistas)';

    final salida = _limpiarRepeticion(
      '$encabezado\n\n${secciones.join("\n\n")}',
    );
    return (salida, actividades);
  }

  static (String, String, List<String>) _ejecutarEspecialista(
    String consulta,
    String q,
    IntencionIa intencion,
    DatosSnapshot datos,
    bool breve,
  ) {
    switch (intencion) {
      case IntencionIa.saludo:
        final resumenRapido = datos.hayDatosLocales
            ? 'Tienes ${datos.parcelas} parcela(s), ${datos.lotes.length} lote(s), '
                '${datos.alertas.length} alerta(s) de stock y ${datos.actividadesHoy} tarea(s) para hoy.'
            : 'Estoy listo para ayudarte con consultas agrícolas, cálculos de dosis y triaje de síntomas.';
        return (
          'Coordinador Agrícola',
          '¡Hola! Soy el motor local de AgroSmart IA.\n$resumenRapido',
          const [
            'Resumen de finca',
            'Alertas de stock',
            'Plagas en vid',
            'Dosis 2.5 kg/ha en 3 ha',
          ],
        );

      case IntencionIa.ayuda:
        return (
          'Coordinador Agrícola',
          'Puedo ayudarte sin conexión con:\n'
              '• Datos reales de tu organización: resumen, productores, parcelas, lotes, actividades y sincronización.\n'
              '• Inventario: alertas de stock mínimo y proyección de consumo de 8 semanas.\n'
              '• Sanidad vegetal, riego y nutrición para vid, maíz, papa, tomate, durazno y hortalizas.\n'
              '• Cálculos exactos: "250 / 4" o "dosis 2.5 kg/ha en 3.2 ha".\n'
              '• Triaje visual con foto local en la sección Diagnóstico por imagen.\n\n'
              'Nota: el análisis automático de píxeles con modelo de visión requiere conexión a un proveedor configurado.',
          consultasRapidas.take(4).toList(),
        );

      case IntencionIa.calculo:
        final calc = _evaluarCalculo(q);
        return (
          'Cálculo y Dosis',
          calc ??
              'No pude interpretar la operación. Prueba algo como: "12 * 4.5" o "dosis 2 kg/ha en 3 ha".',
          const ['Dosis 2.5 kg/ha en 3 ha', 'Alertas de stock'],
        );

      case IntencionIa.dosis:
        return (
          'Cálculo y Dosis',
          _calcularDosis(q),
          const ['Resumen de finca', 'Alertas de stock'],
        );

      case IntencionIa.inventario:
        return (
          'Analista de Inventario',
          _responderInventario(datos, breve),
          const ['Proyección de consumo', 'Resumen de finca'],
        );

      case IntencionIa.proyeccion:
        return (
          'Analista de Inventario',
          _responderProyeccion(datos),
          const ['Alertas de stock', 'Actividades hoy'],
        );

      case IntencionIa.productores:
        return (
          'Catastro y Cultivos',
          _responderProductores(datos, breve),
          const ['Mis parcelas', 'Mis cultivos'],
        );

      case IntencionIa.parcelas:
        return (
          'Catastro y Cultivos',
          _responderParcelas(datos, breve),
          const ['Mis cultivos', 'Productores'],
        );

      case IntencionIa.lotes:
        return (
          'Catastro y Cultivos',
          _responderLotes(datos, breve),
          const ['Actividades hoy', 'Plagas en vid'],
        );

      case IntencionIa.actividades:
        return (
          'Planificador de Campo',
          _responderActividades(datos, breve),
          const ['Alertas de stock', 'Resumen de finca'],
        );

      case IntencionIa.sincronizacion:
        return (
          'Sincronización Local',
          _responderSincronizacion(datos),
          const ['Resumen de finca', 'Alertas de stock'],
        );

      case IntencionIa.plagas:
        return (
          'Sanidad Vegetal',
          _responderPlagas(q, datos, breve),
          const ['Riego y suelo', 'Fertilización'],
        );

      case IntencionIa.riegoSuelo:
        return (
          'Riego y Suelo',
          _responderRiegoSuelo(q, datos, breve),
          const ['Fertilización', 'Plagas en vid'],
        );

      case IntencionIa.fertilizacion:
        return (
          'Riego y Suelo',
          _responderFertilizacion(q, datos, breve),
          const ['Alertas de stock', 'Riego y suelo'],
        );

      case IntencionIa.clima:
        return (
          'Planificador de Campo',
          _responderClima(q, breve),
          const ['Actividades hoy', 'Riego y suelo'],
        );

      case IntencionIa.diagnostico:
        return (
          'Sanidad Vegetal',
          'Para evaluar un síntoma sin conexión:\n'
              '1. Baja a la tarjeta "Diagnóstico e inspección de imagen" y adjunta una foto real (cámara o galería).\n'
              '2. Elige el cultivo, la parte afectada y los síntomas visibles para obtener hipótesis diferenciales.\n'
              '3. Guarda la evidencia en el Inspector de campo para consulta técnica.\n\n'
              'Importante: en modo sin internet no se ejecuta una red neuronal sobre los píxeles; se verifica el archivo local y se aplica la guía técnica.',
          const ['Plagas en vid', 'Riego y suelo'],
        );

      case IntencionIa.resumen:
        final (txt, _) =
            _coordinarEquipo(consulta, q, intencion, datos, ModoIa.equipo);
        return (
          'Coordinador Agrícola',
          txt,
          const ['Alertas de stock', 'Actividades hoy'],
        );

      case IntencionIa.consultaGeneral:
        final ficha = _buscarCultivo(q);
        if (ficha != null) {
          return (
            'Sanidad Vegetal',
            _resumenFicha(ficha, breve),
            [
              'Plagas en ${ficha.nombre.split(' ').first.toLowerCase()}',
              'Riego y suelo',
            ],
          );
        }
        return (
          'Coordinador Agrícola',
          _respuestaContextual(consulta, datos, breve),
          const [
            'Resumen de finca',
            'Alertas de stock',
            'Actividades hoy',
            'Qué puedes hacer',
          ],
        );
    }
  }

  static String _responderInventario(DatosSnapshot datos, bool breve) {
    if (!datos.hayDatosLocales) {
      return 'No hay una base local cargada. Consulta la tarjeta Alertas de inventario para revisar existencias.';
    }
    final buf = StringBuffer();
    buf.write(
        'Insumos registrados: ${datos.insumos}. Movimientos: ${datos.movimientos}.');
    if (datos.alertas.isEmpty) {
      buf.write('\nSin alertas bajo el mínimo registrado.');
    } else {
      buf.write('\nAlertas críticas (${datos.alertas.length}):');
      final limite = breve ? 3 : 10;
      for (final a in datos.alertas.take(limite)) {
        buf.write(
            '\n• ${a.nombre}: saldo ${_fmt(a.saldo)} ${a.unidad} (mínimo ${_fmt(a.minimo)} ${a.unidad}).');
      }
      if (datos.alertas.length > limite) {
        buf.write('\n• ... y ${datos.alertas.length - limite} insumo(s) más.');
      }
    }
    return buf.toString();
  }

  static String _responderProyeccion(DatosSnapshot datos) {
    if (datos.proyecciones.isEmpty) {
      return 'Aún no hay suficientes datos para proyectar consumo.\nSe requieren salidas registradas en al menos 4 de las últimas 8 semanas.';
    }
    final buf = StringBuffer('Proyección de consumo a 14 días (mediana de 8 semanas):');
    for (final p in datos.proyecciones) {
      final estado = p.riesgoFaltante
          ? 'Posible faltante (${_fmt(p.estimado14Dias - p.saldoActual)} ${p.unidad}).'
          : 'Saldo suficiente.';
      buf.write(
          '\n• ${p.nombre}: requiere ~${_fmt(p.estimado14Dias)} ${p.unidad} · saldo ${_fmt(p.saldoActual)} ${p.unidad}. $estado');
    }
    return buf.toString();
  }

  static String _responderProductores(DatosSnapshot datos, bool breve) {
    if (!datos.hayDatosLocales) {
      return 'Conecta una base local para consultar productores registrados.';
    }
    final comunidades = datos.comunidades.isEmpty
        ? 'sin comunidades cargadas'
        : datos.comunidades.take(breve ? 3 : 8).join(', ');
    return 'Productores registrados: ${datos.productores}.\nComunidades: $comunidades.';
  }

  static String _responderParcelas(DatosSnapshot datos, bool breve) {
    if (!datos.hayDatosLocales) {
      return 'No hay datos locales de parcelas disponibles.';
    }
    return 'Parcelas activas: ${datos.parcelas} · Superficie total: ${_fmt(datos.hectareasTotales)} ha.'
        '${breve ? "" : "\nLotes asociados: ${datos.lotes.length}. Productores: ${datos.productores}."}';
  }

  static String _responderLotes(DatosSnapshot datos, bool breve) {
    if (!datos.hayDatosLocales) {
      return 'No hay datos locales de lotes disponibles.';
    }
    if (datos.lotes.isEmpty) {
      return 'Aún no hay lotes de cultivo registrados en esta organización.';
    }
    final porCultivo = <String, int>{};
    for (final l in datos.lotes) {
      final nombre = l.cultivo.trim().isEmpty ? 'Sin cultivo' : l.cultivo.trim();
      porCultivo[nombre] = (porCultivo[nombre] ?? 0) + 1;
    }
    final buf = StringBuffer('Lotes registrados: ${datos.lotes.length}.');
    for (final entry in porCultivo.entries.take(breve ? 4 : 10)) {
      buf.write('\n• ${entry.key}: ${entry.value} lote(s).');
    }
    if (!breve) {
      buf.write('\nÚltimos registrados:');
      for (final l in datos.lotes.take(4)) {
        final extra = [
          if (l.variedad.isNotEmpty) l.variedad,
          if (l.parcela.isNotEmpty) l.parcela,
          l.estado,
        ].join(' · ');
        buf.write('\n• ${l.cultivo} ($extra)');
      }
    }
    return buf.toString();
  }

  static String _responderActividades(DatosSnapshot datos, bool breve) {
    if (!datos.hayDatosLocales) {
      return 'No hay datos locales de actividades disponibles.';
    }
    final buf = StringBuffer(
      'Actividades: ${datos.actividades.length} total · '
      '${datos.actividadesVencidas} vencida(s) · '
      '${datos.actividadesHoy} hoy · '
      '${datos.actividadesProximas} próximos 6 días · '
      '${datos.actividadesCompletadas} completada(s).',
    );
    final pendientes = datos.actividades
        .where((a) => a.estado == 'pendiente' || a.estado == 'en_progreso')
        .take(breve ? 2 : 5)
        .toList();
    if (pendientes.isNotEmpty) {
      buf.write('\nPróximas o atrasadas:');
      for (final a in pendientes) {
        final f = '${a.fecha.day.toString().padLeft(2, '0')}/${a.fecha.month.toString().padLeft(2, '0')}';
        buf.write(
            '\n• [$f] ${a.titulo}${a.parcela.isNotEmpty ? " (${a.parcela})" : ""}');
      }
    } else if (datos.actividades.isEmpty) {
      buf.write('\nNo hay labores registradas todavía.');
    }
    return buf.toString();
  }

  static String _responderSincronizacion(DatosSnapshot datos) {
    if (!datos.hayDatosLocales) {
      return 'Sin conexión activa. Los registros nuevos permanecen en el dispositivo.';
    }
    final estado = datos.conflictosSync > 0
        ? 'Atención: ${datos.conflictosSync} conflicto(s) requieren revisión manual.'
        : datos.pendientesSync > 0
            ? 'Tienes ${datos.pendientesSync} cambio(s) en cola listos para subir cuando haya red y servidor configurado.'
            : 'Cola local al día (0 pendientes, 0 conflictos).';
    return 'Estado de sincronización local:\n• Pendientes: ${datos.pendientesSync}\n• Conflictos: ${datos.conflictosSync}\n$estado';
  }

  static String _responderPlagas(String q, DatosSnapshot datos, bool breve) {
    final ficha = _buscarCultivo(q) ??
        datos.lotes
            .map((l) => _buscarCultivo(normalizar(l.cultivo)))
            .whereType<_FichaCultivo>()
            .firstOrNull;
    if (ficha != null) {
      final buf = StringBuffer('Sanidad vegetal · ${ficha.nombre}\nRiesgos frecuentes:');
      for (final r in ficha.riesgos.take(breve ? 2 : 4)) {
        buf.write('\n• $r');
      }
      if (!breve) {
        buf.write('\nQué revisar en campo:');
        for (final rev in ficha.revisiones) {
          buf.write('\n• $rev');
        }
      }
      buf.write(
          '\nConfirma siempre con un técnico agrícola antes de aplicar productos fitosanitarios.');
      return buf.toString();
    }
    return 'Para orientar el manejo de plagas, indícame el cultivo (vid, maíz, papa, tomate, durazno u hortalizas) y qué observas.\n'
        'Pasos base en campo:\n'
        '• Revisa haz y envés de hojas en al menos 15-20 plantas en zigzag.\n'
        '• Anota si el daño está en foco aislado o distribuido por el lote.\n'
        '• Registra fecha, humedad/lluvias recientes y toma foto en el Inspector.';
  }

  static String _responderRiegoSuelo(
      String q, DatosSnapshot datos, bool breve) {
    final ficha = _buscarCultivo(q) ??
        datos.lotes
            .map((l) => _buscarCultivo(normalizar(l.cultivo)))
            .whereType<_FichaCultivo>()
            .firstOrNull;
    final consejoCultivo = ficha != null
        ? '\n• ${ficha.nombre}: ${ficha.riego}'
        : '';
    return 'Guía práctica de riego y suelo:$consejoCultivo\n'
        '• Prueba de campo rápida: toma un puñado de tierra a 15-20 cm; si se deshace al instante falta humedad, si deja agua libre hay exceso.\n'
        '• Riega temprano en la mañana para reducir evaporación y humedad nocturna en follaje.'
        '${breve ? "" : "\n• Vigila zonas bajas con compactación o mal drenaje: suelen presentar raíces débiles y amarillamiento antes que el resto del lote."}';
  }

  static String _responderFertilizacion(
      String q, DatosSnapshot datos, bool breve) {
    final ficha = _buscarCultivo(q) ??
        datos.lotes
            .map((l) => _buscarCultivo(normalizar(l.cultivo)))
            .whereType<_FichaCultivo>()
            .firstOrNull;
    final extra = ficha != null ? '\n• ${ficha.nombre}: ${ficha.nutricion}' : '';
    final stock = datos.alertas.isNotEmpty
        ? '\nNota de inventario: tienes ${datos.alertas.length} insumo(s) bajo el mínimo.'
        : '';
    return 'Orientación de nutrición y fertilización:$extra\n'
        '• Hojas viejas amarillas suelen sugerir carencia móvil (N, K, Mg); hojas nuevas amarillas con nervios verdes sugieren hierro o zinc.\n'
        '• Evita sobre-fertilizar con nitrógeno antes de lluvias fuertes para no favorecer hongos.'
        '${breve ? "" : "\n• Ajusta cualquier plan de abonado a un análisis de suelo local y registra cada aplicación como movimiento de inventario."}$stock';
  }

  static String _responderClima(String q, bool breve) {
    if (q.contains('helada')) {
      return 'Prevención básica de heladas:\n'
          '• Identifica los sectores más bajos del terreno (bolsas de aire frío).\n'
          '• Mantener el suelo húmedo y libre de maleza alta ayuda a retener calor.\n'
          '• Tras una helada, espera 24-48 horas para evaluar daño real en brotes y regístralo en el Inspector.';
    }
    if (q.contains('graniz')) {
      return 'Manejo tras granizada:\n'
          '• Registra fecha, parcela afectada y porcentaje aproximado de daño con fotos.\n'
          '• Retira frutos/ramas severamente partidos para reducir entrada de hongos.\n'
          '• Consulta al técnico sobre un tratamiento preventivo cicatriza/fungicida según el cultivo.';
    }
    return 'Monitoreo climático local:\n'
        '• Anota lluvias, vientos fuertes o cambios bruscos de temperatura junto con las actividades.\n'
        '• Después de lluvias prolongadas o neblina, prioriza inspección de hongos foliares.'
        '${breve ? "" : "\n• En calor seco intenso, incrementa la vigilancia de arañuela, trips y estrés hídrico."}';
  }

  static String _resumenFicha(_FichaCultivo ficha, bool breve) {
    final buf = StringBuffer('Guía rápida · ${ficha.nombre}');
    buf.write('\n• Riesgo clave: ${ficha.riesgos.first}');
    buf.write('\n• Riego: ${ficha.riego}');
    if (!breve) {
      buf.write('\n• Nutrición: ${ficha.nutricion}');
    }
    return buf.toString();
  }

  static String _respuestaContextual(
      String consulta, DatosSnapshot datos, bool breve) {
    final ctx = datos.hayDatosLocales
        ? 'Datos locales actuales: ${datos.parcelas} parcela(s), ${datos.lotes.length} lote(s), '
            '${datos.alertas.length} alerta(s) de stock, ${datos.actividadesVencidas} tarea(s) vencida(s).'
        : 'Sin base local vinculada en esta vista.';
    return 'Consulta registrada: "$consulta".\n$ctx\n'
        'No tengo una regla exacta para esa pregunta sin conexión. '
        'Puedes preguntarme por: inventario, proyección, parcelas, lotes, actividades, sincronización, plagas por cultivo, riego, fertilización o cálculo de dosis.'
        '${breve ? "" : "\nSi necesitas respuesta libre con un modelo generativo o análisis automático de imágenes, conéctate a internet con el servidor configurado."}';
  }

  static _FichaCultivo? _buscarCultivo(String q) {
    for (final c in _cultivos) {
      if (RegExp(c.patron).hasMatch(q)) return c;
    }
    return null;
  }

  static List<String> _sugerenciasPara(
      IntencionIa intencion, DatosSnapshot datos) {
    return switch (intencion) {
      IntencionIa.resumen => const ['Alertas de stock', 'Actividades hoy'],
      IntencionIa.inventario => const ['Proyección de consumo', 'Dosis 2.5 kg/ha en 3 ha'],
      IntencionIa.plagas => const ['Riego y suelo', 'Diagnóstico por imagen'],
      _ => datos.alertas.isNotEmpty
          ? const ['Alertas de stock', 'Resumen de finca']
          : const ['Resumen de finca', 'Mis cultivos'],
    };
  }

  static String _descripcionTarea(IntencionIa intencion) => switch (intencion) {
        IntencionIa.calculo || IntencionIa.dosis => 'Cálculo numérico exacto.',
        IntencionIa.inventario => 'Revisión de saldos y stock mínimo.',
        IntencionIa.proyeccion => 'Proyección mediana de 8 semanas.',
        IntencionIa.productores => 'Consulta de productores locales.',
        IntencionIa.parcelas => 'Consulta de superficie y parcelas.',
        IntencionIa.lotes => 'Consulta de lotes y cultivos.',
        IntencionIa.actividades => 'Revisión de agenda y vencimientos.',
        IntencionIa.sincronizacion => 'Verificación de cola offline.',
        IntencionIa.plagas => 'Revisión fitosanitaria local.',
        IntencionIa.riegoSuelo => 'Guía de humedad y drenaje.',
        IntencionIa.fertilizacion => 'Guía de nutrición vegetal.',
        IntencionIa.clima => 'Recomendación por evento climático.',
        IntencionIa.diagnostico => 'Orientación de triaje en campo.',
        IntencionIa.resumen => 'Consolidación general de la organización.',
        IntencionIa.saludo ||
        IntencionIa.ayuda ||
        IntencionIa.consultaGeneral =>
          'Enrutamiento y síntesis local.',
      };

  static String _calcularDosis(String q) {
    final nums = RegExp(r'\d+(?:[.,]\d+)?')
        .allMatches(q)
        .map((m) => double.tryParse(m.group(0)!.replaceAll(',', '.')))
        .whereType<double>()
        .toList();

    // Patrón dosis por ha y superficie: "dosis 2.5 kg/ha en 3.2 ha"
    final dosisMatch = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*(kg|g|gr|l|lt|ml|cc|saco|sacos|bolsa|bolsas)?\s*(?:/|por)\s*(?:ha|hectarea)\D{0,20}(\d+(?:[.,]\d+)?)\s*(?:ha|hectarea)?',
    ).firstMatch(q);
    if (dosisMatch != null) {
      final dosis = double.parse(dosisMatch.group(1)!.replaceAll(',', '.'));
      final unidad = dosisMatch.group(2) ?? 'unidades';
      final area = double.parse(dosisMatch.group(3)!.replaceAll(',', '.'));
      final total = dosis * area;
      final extra = (unidad == 'kg' || unidad == 'l' || unidad == 'lt')
          ? '\n• Equivale a ${_fmt(total * 1000)} ${unidad == "kg" ? "g" : "ml"} totales.'
          : '';
      return 'Cálculo de dosis exacto:\n'
          '• Dosis: ${_fmt(dosis)} $unidad/ha × ${_fmt(area)} ha = ${_fmt(total)} $unidad.$extra\n'
          'Verifica siempre la etiqueta comercial del producto y la calibración del equipo antes de aplicar.';
    }

    if (nums.length >= 2) {
      final a = nums[0];
      final b = nums[1];
      if (q.contains('porcentaje') || q.contains('%')) {
        final pct = a * b / 100;
        return 'Cálculo de porcentaje:\n• ${_fmt(a)}% de ${_fmt(b)} = ${_fmt(pct)}.';
      }
      final producto = a * b;
      return 'Estimación rápida con tus valores (${_fmt(a)} y ${_fmt(b)}):\n'
          '• Producto (dosis × superficie): ${_fmt(producto)}.\n'
          'Para especificar unidades escribe, por ejemplo: "dosis 2.5 kg/ha en 3 ha".';
    }

    return 'Para calcular una dosis escribe, por ejemplo:\n• "dosis 2.5 kg/ha en 3.2 ha"\n• "dosis 200 l/ha en 1.5 ha"';
  }

  static String? _extraerExpresionMatematica(String q) {
    final limpio = q
        .replaceFirst(
          RegExp(r'^(?:calcula|calcular|resuelve|cuanto es|total|solve)\s+'),
          '',
        )
        .replaceAll(',', '.')
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAllMapped(RegExp(r'(\d)\s*x\s*(\d)'), (m) => '${m[1]}*${m[2]}')
        .trim();
    if (RegExp(r'^-?\d+(?:\.\d+)?(?:\s*[+\-*/()]\s*-?\d+(?:\.\d+)?)+$')
            .hasMatch(limpio) ||
        RegExp(r'^[\d.\s+\-*/()]+$').hasMatch(limpio) &&
            RegExp(r'[+\-*/]').hasMatch(limpio)) {
      return limpio;
    }
    return null;
  }

  static String? _evaluarCalculo(String q) {
    final expr = _extraerExpresionMatematica(q);
    if (expr == null) return null;
    try {
      final resultado = _MathParser(expr).parse();
      if (!resultado.isFinite) {
        return 'La división por cero no está definida.';
      }
      return 'Resultado exacto:\n• $expr = ${_fmt(resultado)}';
    } catch (_) {
      return null;
    }
  }

  static String _fmt(double v) {
    if (v == v.roundToDouble() && v.abs() < 1e12) {
      return v.toInt().toString();
    }
    final s = v.toStringAsFixed(2);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}

/// Evaluador aritmético recursivo seguro (+, -, *, /, paréntesis).
class _MathParser {
  _MathParser(this.input);
  final String input;
  int _pos = 0;

  double parse() {
    final value = _parseExpr();
    _skipWs();
    if (_pos < input.length) {
      throw const FormatException('Expresión inválida');
    }
    return value;
  }

  void _skipWs() {
    while (_pos < input.length && input[_pos] == ' ') {
      _pos++;
    }
  }

  double _parseExpr() {
    var left = _parseTerm();
    while (true) {
      _skipWs();
      if (_pos < input.length && (input[_pos] == '+' || input[_pos] == '-')) {
        final op = input[_pos++];
        final right = _parseTerm();
        left = op == '+' ? left + right : left - right;
      } else {
        break;
      }
    }
    return left;
  }

  double _parseTerm() {
    var left = _parseFactor();
    while (true) {
      _skipWs();
      if (_pos < input.length && (input[_pos] == '*' || input[_pos] == '/')) {
        final op = input[_pos++];
        final right = _parseFactor();
        left = op == '*' ? left * right : (right == 0 ? double.nan : left / right);
      } else {
        break;
      }
    }
    return left;
  }

  double _parseFactor() {
    _skipWs();
    if (_pos >= input.length) throw const FormatException('Expresión incompleta');
    if (input[_pos] == '-') {
      _pos++;
      return -_parseFactor();
    }
    if (input[_pos] == '+') {
      _pos++;
      return _parseFactor();
    }
    if (input[_pos] == '(') {
      _pos++;
      final val = _parseExpr();
      _skipWs();
      if (_pos >= input.length || input[_pos] != ')') {
        throw const FormatException('Paréntesis sin cerrar');
      }
      _pos++;
      return val;
    }
    final start = _pos;
    while (_pos < input.length &&
        (input.codeUnitAt(_pos) >= 48 && input.codeUnitAt(_pos) <= 57 ||
            input[_pos] == '.')) {
      _pos++;
    }
    if (start == _pos) {
      throw const FormatException('Número esperado');
    }
    final parsed = double.tryParse(input.substring(start, _pos));
    if (parsed == null) throw const FormatException('Número inválido');
    return parsed;
  }
}
