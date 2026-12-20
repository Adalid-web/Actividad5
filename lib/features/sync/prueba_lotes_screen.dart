import 'dart:async';
import 'dart:io';
import 'dart:developer' as developer;
import 'dart:ui' show Canvas, FramePhase, FrameTiming, Paint, Rect, Size;

import 'package:flutter/scheduler.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/widgets/section_heading.dart';
import 'prueba_lotes.dart';

class PruebaLotesScreen extends StatefulWidget {
  const PruebaLotesScreen({super.key});

  @override
  State<PruebaLotesScreen> createState() => _PruebaLotesScreenState();
}

class _PruebaLotesScreenState extends State<PruebaLotesScreen>
    with SingleTickerProviderStateMixin {
  StreamSubscription<ProgresoLote>? _suscripcion;
  bool _procesando = false;
  bool _probandoRed = false;
  String? _errorRed;
  String? _resultadoRed;
  String? _errorLote;
  final _toques = ValueNotifier(0);
  final _avance = ValueNotifier<ProgresoLote?>(null);
  late final _animacion = AnimationController(vsync: this);
  static const _medir = bool.fromEnvironment('MEDIR_LOTE');
  final _cuadros = <FrameTiming>[];
  int? _inicioMedicion;
  int? _finMedicion;
  Timer? _informe;

  @override
  void initState() {
    super.initState();
    if (_medir) SchedulerBinding.instance.addTimingsCallback(_recibirCuadros);
  }

  void _recibirCuadros(List<FrameTiming> cuadros) {
    final inicio = _inicioMedicion;
    if (inicio == null) return;
    for (final cuadro in cuadros) {
      final instante = cuadro.timestampInMicroseconds(FramePhase.vsyncStart);
      if (instante >= inicio && instante <= (_finMedicion ?? instante)) {
        _cuadros.add(cuadro);
      }
    }
  }

  void _resumirCuadros() {
    if (_cuadros.length < 2) {
      debugPrint('Actividad 6 rendimiento: muestra insuficiente.');
      return;
    }
    const presupuesto = 1000000 / 60;
    int instante(FrameTiming cuadro) =>
        cuadro.timestampInMicroseconds(FramePhase.vsyncStart);
    _cuadros.sort((a, b) => instante(a).compareTo(instante(b)));
    final lentosUi = _cuadros
        .where((cuadro) => cuadro.buildDuration.inMicroseconds > presupuesto)
        .length;
    final lentosRaster = _cuadros
        .where((cuadro) => cuadro.rasterDuration.inMicroseconds > presupuesto)
        .length;
    final intervalos = <int>[
      for (var i = 1; i < _cuadros.length; i++)
        instante(_cuadros[i]) - instante(_cuadros[i - 1])
    ];
    final saltos =
        intervalos.where((duracion) => duracion > presupuesto * 1.5).length;
    final lapso = instante(_cuadros.last) - instante(_cuadros.first);
    if (lapso <= 0) return;
    final fps = intervalos.length * 1000000 / lapso;
    debugPrint('Actividad 6 rendimiento: ${fps.toStringAsFixed(1)} FPS, '
        '${_cuadros.length} cuadros, UI >16,67 ms: $lentosUi, '
        'raster >16,67 ms: $lentosRaster, intervalos >25 ms: $saltos.');
    _inicioMedicion = null;
    _cuadros.clear();
  }

  void _iniciar() {
    if (_procesando) return;
    _informe?.cancel();
    _cuadros.clear();
    _inicioMedicion = null;
    _finMedicion = null;
    _animacion.value = 0;
    _avance.value = null;
    _toques.value = 0;
    setState(() {
      _procesando = true;
      _errorLote = null;
    });
    debugPrint('Actividad 6: iniciado el lote de $tamanoLote registros.');
    _suscripcion = procesarLote().listen(
      (progreso) {
        if (!mounted) return;
        if (_medir) _inicioMedicion ??= developer.Timeline.now;
        _avance.value = progreso;
        unawaited(_animacion
            .animateTo(progreso.enviados / progreso.validos,
                duration: intervaloLote)
            .orCancel
            .catchError((Object error) {
          if (error is! TickerCanceled) throw error;
        }));
      },
      onError: (Object error, StackTrace stack) {
        if (mounted) {
          setState(() {
            _procesando = false;
            _errorLote = 'El lote se interrumpió. Puedes procesarlo de nuevo.';
          });
        }
      },
      cancelOnError: true,
      onDone: () {
        if (mounted) setState(() => _procesando = false);
        if (_medir) {
          _finMedicion = developer.Timeline.now + intervaloLote.inMicroseconds;
          _informe = Timer(const Duration(seconds: 2), _resumirCuadros);
        }
        final progreso = _avance.value;
        debugPrint(
            'Actividad 6: lote completado, ${progreso?.invalidos} inválidos.');
      },
    );
  }

  Future<void> _verificarRed({required bool forzarTimeout}) async {
    if (_probandoRed) return;
    setState(() {
      _probandoRed = true;
      _errorRed = null;
      _resultadoRed = null;
    });
    try {
      await probarConexion(forzarTimeout: forzarTimeout);
      if (!mounted) return;
      setState(() => _resultadoRed = 'Reintento completado.');
    } on TimeoutException {
      if (!mounted) return;
      setState(
          () => _errorRed = 'Tiempo de espera agotado. Puedes reintentar.');
    } on SocketException {
      if (!mounted) return;
      setState(() => _errorRed = 'Sin conexión. Puedes reintentar.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorRed = 'No se pudo completar la prueba de red.');
    } finally {
      if (mounted) setState(() => _probandoRed = false);
    }
  }

  @override
  void dispose() {
    unawaited(_suscripcion?.cancel());
    if (_procesando) {
      debugPrint('Actividad 6: vista cerrada, suscripción cancelada.');
    }
    _informe?.cancel();
    if (_medir) {
      SchedulerBinding.instance.removeTimingsCallback(_recibirCuadros);
    }
    _animacion.dispose();
    _toques.dispose();
    _avance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Actividad 6')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SectionHeading(
              title: 'Procesamiento de lotes',
              subtitle: 'Prueba controlada de 5.000 registros de cosecha.'),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: _procesando ? null : _iniciar,
              child: const Text('Simular procesamiento masivo de lotes')),
          if (_procesando || _avance.value != null) ...[
            const SizedBox(height: 16),
            RepaintBoundary(
              child: Semantics(
                label: 'Progreso del procesamiento',
                child: SizedBox(
                  height: 5,
                  child: CustomPaint(
                      painter: _BarraLote(
                          _animacion,
                          Theme.of(context).colorScheme.primary,
                          Theme.of(context).colorScheme.primaryContainer)),
                ),
              ),
            ),
            const SizedBox(height: 8),
            ValueListenableBuilder(
                valueListenable: _avance,
                builder: (context, progreso, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(progreso == null
                            ? 'Validando registros en el isolate…'
                            : '${progreso.enviados} de ${progreso.validos} válidos procesados'),
                        if (progreso != null)
                          Text(
                              '${progreso.invalidos} registros inválidos aislados'),
                        if (!_procesando && progreso != null)
                          Text(
                              'Lote completado · ${progreso.kilos} kg válidos'),
                      ],
                    )),
          ],
          if (_errorLote != null) Text(_errorLote!),
          ValueListenableBuilder(
              valueListenable: _toques,
              builder: (context, toques, _) => OutlinedButton(
                  onPressed: () => _toques.value++,
                  child: Text('Probar respuesta de la pantalla · $toques'))),
          const Divider(height: 32),
          const SectionHeading(
              title: 'Control de red',
              subtitle: 'Escenario controlado de espera agotada.'),
          OutlinedButton(
              onPressed: _probandoRed
                  ? null
                  : () => _verificarRed(forzarTimeout: true),
              child: const Text('Simular timeout de red')),
          if (_probandoRed) const LinearProgressIndicator(),
          if (_errorRed != null) ...[
            Text(_errorRed!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            FilledButton(
                onPressed: () => _verificarRed(forzarTimeout: false),
                child: const Text('Reintentar')),
          ],
          if (_resultadoRed != null) Text(_resultadoRed!),
        ],
      ),
    );
  }
}

class _BarraLote extends CustomPainter {
  _BarraLote(this.progreso, this.color, this.fondo) : super(repaint: progreso);
  final Animation<double> progreso;
  final Color color;
  final Color fondo;

  @override
  void paint(Canvas canvas, Size size) {
    final pincel = Paint()..color = fondo;
    canvas.drawRect(Offset.zero & size, pincel);
    pincel.color = color;
    canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * progreso.value, size.height), pincel);
  }

  @override
  bool shouldRepaint(covariant _BarraLote anterior) =>
      anterior.progreso != progreso ||
      anterior.color != color ||
      anterior.fondo != fondo;
}
