import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/data/datos_locales.dart';
import '../inspeccion_repo.dart';
import 'inspeccion_historial.dart';
import '../mvi/inspector_controller.dart';
import '../mvi/inspector_intent.dart';
import '../mvi/inspector_state.dart';

/// Vista pasiva (View) en arquitectura MVI para AgroCampo Inspector.
/// Únicamente renderiza el estado recibido y despacha Intents al controlador.
class InspectorScreen extends StatefulWidget {
  final InspectorController? controller;
  final DatosLocales? datos;

  final VoidCallback? onVolverInicio;

  const InspectorScreen(
      {super.key, this.controller, this.datos, this.onVolverInicio});

  @override
  State<InspectorScreen> createState() => _InspectorScreenState();
}

class _InspectorScreenState extends State<InspectorScreen> {
  static const List<String> _tiposHallazgo = [
    'Plaga / Enfermedad',
    'Helada / Granizada',
    'Avance de Cosecha',
    'Riego / Suelo',
  ];

  String? _parcela;
  bool _guardando = false;
  late final InspectorController _controller;
  late final bool _ownsController;
  late final TextEditingController _observacionController;
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? InspectorController();
    _observacionController = TextEditingController(
      text: _controller.value.observacionCampo,
    );

    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        _controller.dispatch(VerificarEstadoPermisosIntent());
      },
    );

    _controller.dispatch(VerificarEstadoPermisosIntent());
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _observacionController.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar(InspectorState state) async {
    final datos = widget.datos;
    final parcela = _parcela;
    if (_guardando || datos == null || parcela == null) return;
    setState(() => _guardando = true);
    try {
      await InspeccionRepo(datos.db).guardar(
        organizacionId: datos.idOrganizacion,
        usuarioId: datos.idUsuario,
        parcelaId: parcela,
        tipo: state.tipoHallazgo,
        observacion: state.observacionCampo,
        foto: state.rutaFoto,
        audio: state.rutaAudio,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'No se pudo guardar la inspección. Revisa los datos y vuelve a intentar.'),
        ));
        setState(() => _guardando = false);
      }
      return;
    }
    if (mounted) Navigator.pop(context, true);
  }

  bool _confirmandoSalida = false;

  Future<void> _volver() async {
    if (_guardando || _confirmandoSalida) return;
    final estado = _controller.value;
    final hayCambios = estado.observacionCampo.trim().isNotEmpty ||
        estado.rutaFoto != null ||
        estado.rutaAudio != null ||
        estado.grabandoAudio;
    if (hayCambios) {
      _confirmandoSalida = true;
      final salir = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('¿Descartar el formulario?'),
          content: const Text('La inspección aún no se ha guardado.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Continuar editando')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Descartar')),
          ],
        ),
      );
      _confirmandoSalida = false;
      if (salir != true || !mounted) return;
    }
    if (!mounted) return;
    Navigator.pop(context, false);
    widget.onVolverInicio?.call();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _volver();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _volver),
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('AgroCampo Inspector'),
              Text(
                'Bitácora AgroTech • Tarija',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
              ),
            ],
          ),
          actions: [
            if (widget.datos != null)
              IconButton(
                tooltip: 'Inspecciones guardadas',
                icon: const Icon(Icons.history),
                onPressed: () async {
                  await Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            InspeccionHistorial(datos: widget.datos!),
                      ));
                  if (mounted && widget.onVolverInicio != null) await _volver();
                },
              ),
            IconButton(
              tooltip: 'Limpiar reporte',
              onPressed: () => _controller.dispatch(LimpiarReporteIntent()),
              icon: const Icon(Icons.cleaning_services_outlined),
            ),
          ],
        ),
        body: ValueListenableBuilder<InspectorState>(
          valueListenable: _controller,
          builder: (context, state, _) {
            if (state.observacionCampo.isEmpty &&
                _observacionController.text.isNotEmpty) {
              _observacionController.clear();
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state.mensajeError != null) ...[
                    _BannerErrorMvi(
                      mensaje: state.mensajeError!,
                      onCerrar: () =>
                          _controller.dispatch(LimpiarErrorIntent()),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (widget.datos != null) ...[
                    DropdownButtonFormField<String>(
                      initialValue: _parcela,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Parcela'),
                      items: [
                        for (final parcela
                            in (widget.datos!.opciones[2] ?? <String, String>{})
                                .entries)
                          DropdownMenuItem(
                              value: parcela.key, child: Text(parcela.value)),
                      ],
                      onChanged: _guardando
                          ? null
                          : (parcela) => setState(() => _parcela = parcela),
                    ),
                    const SizedBox(height: 14),
                  ],
                  _PanelPermisos(
                    state: state,
                    onSolicitarPermisos: () => _controller.dispatch(
                      VerificarYSolicitarPermisosIntent(),
                    ),
                    onAbrirAjustes: () =>
                        _controller.dispatch(AbrirAjustesSistemaIntent()),
                  ),
                  const SizedBox(height: 14),
                  _TarjetaContextoAgroTech(
                    tipoSeleccionado: state.tipoHallazgo,
                    tiposDisponibles: _tiposHallazgo,
                    observacionController: _observacionController,
                    onSeleccionarTipo: (tipo) => _controller.dispatch(
                      SeleccionarTipoHallazgoIntent(tipo),
                    ),
                    onCambiarObservacion: (texto) => _controller.dispatch(
                      ActualizarObservacionIntent(texto),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _ModuloCamara(
                    rutaFoto: state.rutaFoto,
                    permisoCamara: state.permisoCamara,
                    onTomarFoto: () =>
                        _controller.dispatch(CapturarFotoCampoIntent()),
                  ),
                  const SizedBox(height: 14),
                  _ModuloMicrofono(
                    grabandoAudio: state.grabandoAudio,
                    reproduciendoAudio: state.reproduciendoAudio,
                    rutaAudio: state.rutaAudio,
                    permisoMicrofono: state.permisoMicrofono,
                    onToggleGrabacion: () => _controller.dispatch(
                      state.grabandoAudio
                          ? DetenerGrabacionVozIntent()
                          : IniciarGrabacionVozIntent(),
                    ),
                    onReproducirAudio: () =>
                        _controller.dispatch(ReproducirAudioIntent()),
                  ),
                  const SizedBox(height: 20),
                  if (widget.datos != null) ...[
                    FilledButton.icon(
                      onPressed: _guardando ||
                              _parcela == null ||
                              state.observacionCampo.trim().isEmpty ||
                              state.grabandoAudio ||
                              state.reproduciendoAudio
                          ? null
                          : () => _guardar(state),
                      icon: const Icon(Icons.save_outlined),
                      label: Text(
                          _guardando ? 'Guardando…' : 'Guardar inspección'),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                        'Las observaciones se sincronizan con las actividades. La foto y el audio se guardan en el dispositivo.'),
                    const SizedBox(height: 8),
                  ],
                  OutlinedButton.icon(
                    onPressed: () =>
                        _controller.dispatch(LimpiarReporteIntent()),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Limpiar Reporte de Campo'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BannerErrorMvi extends StatelessWidget {
  final String mensaje;
  final VoidCallback onCerrar;

  const _BannerErrorMvi({
    required this.mensaje,
    required this.onCerrar,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.errorContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded, color: colors.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                mensaje,
                style: TextStyle(
                  color: colors.onErrorContainer,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Cerrar alerta',
              onPressed: onCerrar,
              icon: Icon(Icons.close, color: colors.onErrorContainer),
            ),
          ],
        ),
      ),
    );
  }
}

class _PanelPermisos extends StatelessWidget {
  final InspectorState state;
  final VoidCallback onSolicitarPermisos;
  final VoidCallback onAbrirAjustes;

  const _PanelPermisos({
    required this.state,
    required this.onSolicitarPermisos,
    required this.onAbrirAjustes,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.verified_user_outlined),
                SizedBox(width: 8),
                Expanded(
                    child: Text(
                  'Estado de Permisos Nativos',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                )),
              ],
            ),
            const SizedBox(height: 12),
            _SemaforoPermisoItem(
              etiqueta: 'Cámara\n(CAMERA)',
              icono: Icons.camera_alt_outlined,
              estado: state.permisoCamara,
            ),
            const SizedBox(height: 8),
            _SemaforoPermisoItem(
              etiqueta: 'Micrófono\n(RECORD_AUDIO)',
              icono: Icons.mic_none_outlined,
              estado: state.permisoMicrofono,
            ),
            if (!state.todosPermisosConcedidos) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: onSolicitarPermisos,
                    icon: const Icon(Icons.security),
                    label: const Text('Solicitar Permisos'),
                  ),
                  if (state.tienePermisoDenegadoPermanente)
                    OutlinedButton.icon(
                      onPressed: onAbrirAjustes,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Ir a Ajustes del Teléfono'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SemaforoPermisoItem extends StatelessWidget {
  final String etiqueta;
  final IconData icono;
  final EstadoPermiso estado;

  const _SemaforoPermisoItem({
    required this.etiqueta,
    required this.icono,
    required this.estado,
  });

  @override
  Widget build(BuildContext context) {
    final (Color color, String textoEstado) = switch (estado) {
      EstadoPermiso.concedido => (Colors.green.shade700, 'Concedido'),
      EstadoPermiso.denegado => (Colors.orange.shade800, 'Denegado temporal'),
      EstadoPermiso.denegadoPermanente => (
          Colors.red.shade700,
          'Denegado permanente',
        ),
      EstadoPermiso.desconocido => (Colors.grey.shade600, 'Sin verificar'),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(icono, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              etiqueta,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
              child: Text(
            textoEstado,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          )),
        ],
      ),
    );
  }
}

class _TarjetaContextoAgroTech extends StatelessWidget {
  final String tipoSeleccionado;
  final List<String> tiposDisponibles;
  final TextEditingController observacionController;
  final ValueChanged<String> onSeleccionarTipo;
  final ValueChanged<String> onCambiarObservacion;

  const _TarjetaContextoAgroTech({
    required this.tipoSeleccionado,
    required this.tiposDisponibles,
    required this.observacionController,
    required this.onSeleccionarTipo,
    required this.onCambiarObservacion,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.agriculture_outlined),
                SizedBox(width: 8),
                Expanded(
                    child: Text(
                  'Contexto AgroTech de Campo',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                )),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Monitoreo de viñedos, huertos frutícolas y lotes en Tarija',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            const Text(
              'Tipo de hallazgo:',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: tiposDisponibles.map((tipo) {
                return ChoiceChip(
                  label: Text(tipo),
                  selected: tipo == tipoSeleccionado,
                  onSelected: (_) => onSeleccionarTipo(tipo),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: observacionController,
              onChanged: onCambiarObservacion,
              decoration: const InputDecoration(
                labelText: 'Cultivo / Lote u observación breve',
                hintText: 'Ej. Lote 4 - Uva Moscatel, indicios de oídio',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModuloCamara extends StatelessWidget {
  final String? rutaFoto;
  final EstadoPermiso permisoCamara;
  final VoidCallback onTomarFoto;

  const _ModuloCamara({
    required this.rutaFoto,
    required this.permisoCamara,
    required this.onTomarFoto,
  });

  @override
  Widget build(BuildContext context) {
    final archivoExiste = rutaFoto != null && File(rutaFoto!).existsSync();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(Icons.photo_camera_outlined),
                SizedBox(width: 8),
                Expanded(
                    child: Text(
                  'Evidencia Fotográfica (Cámara)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                )),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onTomarFoto,
              icon: const Icon(Icons.camera_alt),
              label: const Text('Tomar Foto de Evidencia'),
            ),
            const SizedBox(height: 12),
            if (archivoExiste) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(rutaFoto!),
                  height: 220,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Archivo capturado: ${rutaFoto!.split(Platform.pathSeparator).last}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .surfaceContainerHighest
                      .withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  permisoCamara == EstadoPermiso.denegadoPermanente
                      ? 'Cámara bloqueada. Habilita el permiso en Ajustes para capturar.'
                      : 'Aún no se ha capturado ninguna fotografía de campo.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ModuloMicrofono extends StatelessWidget {
  final bool grabandoAudio;
  final bool reproduciendoAudio;
  final String? rutaAudio;
  final EstadoPermiso permisoMicrofono;
  final VoidCallback onToggleGrabacion;
  final VoidCallback onReproducirAudio;

  const _ModuloMicrofono({
    required this.grabandoAudio,
    required this.reproduciendoAudio,
    required this.rutaAudio,
    required this.permisoMicrofono,
    required this.onToggleGrabacion,
    required this.onReproducirAudio,
  });

  @override
  Widget build(BuildContext context) {
    final hayAudioGuardado = rutaAudio != null && rutaAudio!.isNotEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(Icons.mic_outlined),
                SizedBox(width: 8),
                Expanded(
                    child: Text(
                  'Nota de Voz Técnica (Micrófono)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                )),
              ],
            ),
            const SizedBox(height: 12),
            if (grabandoAudio) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.red.shade300),
                ),
                child: Row(
                  children: [
                    Icon(Icons.fiber_manual_record,
                        color: Colors.red.shade700, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Grabando nota de voz en curso... Habla al micrófono.',
                        style: TextStyle(
                          color: Colors.red.shade900,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            FilledButton.icon(
              style: grabandoAudio
                  ? FilledButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                      foregroundColor: Colors.white,
                    )
                  : null,
              onPressed: onToggleGrabacion,
              icon: Icon(grabandoAudio ? Icons.stop : Icons.mic),
              label: Text(
                grabandoAudio ? 'Detener Grabación' : 'Grabar Nota de Voz',
              ),
            ),
            if (hayAudioGuardado) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: grabandoAudio ? null : onReproducirAudio,
                icon: Icon(
                  reproduciendoAudio ? Icons.stop_circle : Icons.play_arrow,
                ),
                label: Text(
                  reproduciendoAudio
                      ? 'Detener Reproducción'
                      : 'Reproducir Nota',
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Audio guardado en ruta privada: ${rutaAudio!.split(Platform.pathSeparator).last}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else if (!grabandoAudio) ...[
              const SizedBox(height: 10),
              Text(
                permisoMicrofono == EstadoPermiso.denegadoPermanente
                    ? 'Micrófono bloqueado. Habilita el permiso en Ajustes.'
                    : 'Sin nota de voz registrada todavía.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
