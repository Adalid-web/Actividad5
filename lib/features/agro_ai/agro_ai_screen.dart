import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/api_agrosmart.dart';
import '../../core/data/datos_locales.dart';
import '../../core/database/database_ids.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/agro_ui_components.dart';
import '../../core/widgets/section_heading.dart';
import '../inspector/ui/inspector_screen.dart';
import 'ia_chat_repo.dart';
import 'nexus_agro_engine.dart';
import 'proyeccion_insumos.dart';
import 'red_neuronal_agro.dart';
import 'triaje_campo.dart';

typedef AnalizarIa = Future<String> Function(String consulta, String? imagen);

typedef InventoryAlertsLoader = Future<List<InventoryAlertView>> Function();

class InventoryAlertView {
  const InventoryAlertView({
    required this.name,
    required this.available,
    required this.minimum,
    required this.unit,
  });

  final String name;
  final double available;
  final double minimum;
  final String unit;
}

class AgroAiScreen extends StatefulWidget {
  const AgroAiScreen({
    required this.loadInventoryAlerts,
    required this.dataRevision,
    this.analizar,
    this.datos,
    super.key,
  });

  final InventoryAlertsLoader loadInventoryAlerts;
  final int dataRevision;
  final AnalizarIa? analizar;
  final DatosLocales? datos;

  @override
  State<AgroAiScreen> createState() => _AgroAiScreenState();
}

class _AgroAiScreenState extends State<AgroAiScreen> {
  late Future<List<InventoryAlertView>> _alertsFuture;
  late Future<DatosSnapshot> _snapshotFuture;
  late int _lastDataRevision;

  final TextEditingController _questionController = TextEditingController();
  final List<MensajeIa> _mensajes = [];
  final Set<String> _trazasAbiertas = {};
  List<String> _sugerenciasActivas = NexusAgroEngine.consultasRapidas.take(4).toList();

  IaChatRepo? _chatRepo;
  ModoIa _modo = ModoIa.auto;
  bool _usarRemoto = true;
  bool _consultando = false;
  bool _cargandoHistorial = false;
  bool _showImageSimulation = false;
  String? _statusNotice;

  // Estado del triaje de campo con imagen local real + red neuronal MLP
  InfoImagenLocal? _imagenLocal;
  ResultadoRedNeuronal? _resultadoNn;
  String _triajeCultivo = TriajeCampo.cultivos.first;
  String _triajeParte = TriajeCampo.partes.first;
  String _triajeSintoma = TriajeCampo.sintomas.first;
  ResultadoTriaje? _resultadoTriaje;
  bool _inspeccionandoImagen = false;

  @override
  void initState() {
    super.initState();
    _lastDataRevision = widget.dataRevision;
    _alertsFuture = widget.loadInventoryAlerts();
    _snapshotFuture = DatosSnapshot.desdeLocal(widget.datos);
    if (widget.datos != null) {
      _chatRepo = IaChatRepo(widget.datos!);
      _cargarHistorial();
    }
  }

  @override
  void didUpdateWidget(covariant AgroAiScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.datos != widget.datos) {
      _chatRepo = widget.datos != null ? IaChatRepo(widget.datos!) : null;
      _cargarHistorial();
    }
    if (_lastDataRevision != widget.dataRevision) {
      _lastDataRevision = widget.dataRevision;
      _alertsFuture = widget.loadInventoryAlerts();
      _snapshotFuture = DatosSnapshot.desdeLocal(widget.datos);
    }
  }

  @override
  void dispose() {
    _questionController.dispose();
    super.dispose();
  }

  bool get _remotoDisponible => widget.analizar != null;
  bool get _enviarARemoto => _remotoDisponible && _usarRemoto;

  Future<void> _cargarHistorial() async {
    final repo = _chatRepo;
    if (repo == null) return;
    setState(() => _cargandoHistorial = true);
    try {
      final guardados = await repo.listar(limite: 40);
      if (mounted) {
        setState(() {
          _mensajes
            ..clear()
            ..addAll(guardados);
        });
      }
    } catch (_) {
      // Si el almacenamiento local no responde, el chat sigue funcionando en memoria.
    } finally {
      if (mounted) setState(() => _cargandoHistorial = false);
    }
  }

  Future<void> _guardarMensaje(MensajeIa m) async {
    final repo = _chatRepo;
    if (repo == null) return;
    try {
      await repo.guardar(m);
    } catch (_) {
      // No bloquear la interacción si falla la persistencia auxiliar.
    }
  }

  Future<void> _limpiarHistorial() async {
    setState(() {
      _mensajes.clear();
      _trazasAbiertas.clear();
      _statusNotice = null;
      _sugerenciasActivas = NexusAgroEngine.consultasRapidas.take(4).toList();
    });
    final repo = _chatRepo;
    if (repo != null) {
      try {
        await repo.limpiar();
      } catch (_) {}
    }
  }

  Future<void> _consultarRapido(String texto) async {
    _questionController.text = texto;
    await _enviarConsulta(forzarLocal: !_enviarARemoto);
  }

  Future<void> _enviarConsulta({String? imagen, bool forzarLocal = false}) async {
    if (_consultando) return;
    final raw = _questionController.text.trim();
    if (raw.length > 2000) {
      setState(() =>
          _statusNotice = 'Reduce la consulta a un máximo de 2000 caracteres.');
      return;
    }
    if (raw.isEmpty && imagen == null) {
      setState(() => _statusNotice =
          'Escribe una consulta sobre inventario, parcelas, cultivos, dosis o plagas.');
      return;
    }
    final usarApiRemota = !forzarLocal && _enviarARemoto;
    if (usarApiRemota && raw.length < 3 && imagen == null) {
      setState(() =>
          _statusNotice = 'Escribe una consulta de al menos tres caracteres.');
      return;
    }

    final pregunta = raw.length < 3 && imagen != null
        ? 'Describe la imagen y sugiere qué revisar en campo.'
        : raw;

    setState(() {
      _consultando = true;
      _statusNotice = null;
    });

    final ahoraIso = DateTime.now().toUtc().toIso8601String();
    final msgUsuario = MensajeIa(
      id: newUuidV4(),
      rol: 'usuario',
      contenido: pregunta,
      especialista: 'Tú',
      modo: _modo.etiqueta,
      origen: usarApiRemota ? 'Remoto' : 'Local',
      fechaUtc: ahoraIso,
      imagenRuta: imagen,
    );

    setState(() {
      _mensajes.add(msgUsuario);
      _questionController.clear();
    });
    await _guardarMensaje(msgUsuario);

    if (usarApiRemota) {
      final watch = Stopwatch()..start();
      try {
        final salida = await widget.analizar!(pregunta, imagen);
        watch.stop();
        final validada = NexusAgroEngine.validarSalidaRemota(salida);
        final msgIa = MensajeIa(
          id: newUuidV4(),
          rol: 'asistente',
          contenido: validada,
          especialista: 'Proveedor remoto',
          modo: _modo.etiqueta,
          origen: 'Remoto',
          fechaUtc: DateTime.now().toUtc().toIso8601String(),
          latenciaMs: watch.elapsedMilliseconds,
          actividades: [
            ActividadAgente(
              nombre: 'Proveedor remoto',
              estado: 'completado',
              tarea: imagen != null
                  ? 'Análisis de consulta e imagen.'
                  : 'Consulta generativa.',
              ms: watch.elapsedMilliseconds,
              resumen: 'Respuesta recibida y verificada localmente.',
            ),
          ],
        );
        if (mounted) {
          setState(() => _mensajes.add(msgIa));
          await _guardarMensaje(msgIa);
        }
      } catch (error) {
        final mensaje = error is ErrorApiRemota
            ? error.toString()
            : 'No se pudo completar la consulta. Revisa la conexión y reintenta.';
        if (mounted) {
          setState(() => _statusNotice = mensaje);
        }
      } finally {
        if (mounted) setState(() => _consultando = false);
      }
      return;
    }

    // Ruta determinista 100% local inspirada en Nexus AI 4.0
    try {
      final snapshot = await _snapshotFuture;
      final respuesta = NexusAgroEngine.responder(
        pregunta,
        datos: snapshot,
        modo: _modo,
      );
      final msgIa = MensajeIa(
        id: newUuidV4(),
        rol: 'asistente',
        contenido: respuesta.texto,
        especialista: respuesta.especialista,
        modo: respuesta.modo.etiqueta,
        origen: respuesta.origen,
        fechaUtc: DateTime.now().toUtc().toIso8601String(),
        latenciaMs: respuesta.ms,
        actividades: respuesta.actividades,
      );
      if (mounted) {
        setState(() {
          _mensajes.add(msgIa);
          if (respuesta.sugerencias.isNotEmpty) {
            _sugerenciasActivas = respuesta.sugerencias;
          }
        });
        await _guardarMensaje(msgIa);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _statusNotice =
            'No se pudo procesar la consulta local. Intenta nuevamente.');
      }
    } finally {
      if (mounted) setState(() => _consultando = false);
    }
  }

  Future<void> _seleccionarImagenLocal(ImageSource fuente,
      {bool enviarRemotoSiDisponible = false}) async {
    try {
      final archivo = await ImagePicker().pickImage(
        source: fuente,
        maxWidth: 1600,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      if (archivo == null || !mounted) return;
      if (enviarRemotoSiDisponible && _remotoDisponible) {
        await _enviarConsulta(imagen: archivo.path);
        return;
      }
      setState(() {
        _inspeccionandoImagen = true;
        _statusNotice = null;
      });
      final info = await TriajeCampo.inspeccionarImagen(archivo.path);
      if (!mounted) return;
      ResultadoRedNeuronal? nn;
      if (info.valida) {
        try {
          nn = await RedNeuronalAgro.analizarArchivo(archivo.path);
        } catch (_) {
          nn = null;
        }
      }
      if (!mounted) return;
      final sintomaFinal = nn?.sintomaSugerido ?? _triajeSintoma;
      final triaje = info.valida
          ? TriajeCampo.evaluar(
              cultivo: _triajeCultivo,
              parte: _triajeParte,
              sintoma: sintomaFinal,
              imagen: info,
            )
          : null;
      setState(() {
        _imagenLocal = info;
        _resultadoNn = nn;
        _triajeSintoma = sintomaFinal;
        _resultadoTriaje = triaje;
        _inspeccionandoImagen = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _inspeccionandoImagen = false;
          _statusNotice = 'No se pudo abrir la imagen seleccionada.';
        });
      }
    }
  }

  void _generarTriaje() {
    final resultado = TriajeCampo.evaluar(
      cultivo: _triajeCultivo,
      parte: _triajeParte,
      sintoma: _triajeSintoma,
      imagen: _imagenLocal,
    );
    setState(() => _resultadoTriaje = resultado);
  }

  Future<void> _copiarTexto(String texto) async {
    await Clipboard.setData(ClipboardData(text: texto));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Respuesta copiada.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _abrirInspector() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => InspectorScreen(datos: widget.datos),
      ),
    );
    if (mounted) {
      setState(() {
        _snapshotFuture = DatosSnapshot.desdeLocal(widget.datos);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                title: 'AgroSmart IA',
                subtitle: _remotoDisponible
                    ? 'Motor híbrido Nexus Agro 4.0 + proveedor remoto.'
                    : 'Asistente local Nexus Agro 4.0 con datos reales sin conexión.',
              ),
              const SizedBox(height: 14),
              _engineStatusBar(),
              const SizedBox(height: 14),
              _specialistsStrip(),
              const SizedBox(height: 16),
              _assistantCard(),
              const SizedBox(height: 16),
              _recommendationsCard(),
              const SizedBox(height: 16),
              _inventoryCard(),
              if (widget.datos != null) ...[
                const SizedBox(height: 16),
                ProyeccionInsumos(datos: widget.datos!),
              ],
              const SizedBox(height: 16),
              _imageDiagnosisCard(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _engineStatusBar() {
    return KortexSpotlightCard(
      padding: const EdgeInsets.all(16),
      borderRadius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const KortexBotAvatar(size: 46),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        LiveRingDot(color: AppColors.lime, size: 7),
                        Text(
                          NexusAgroEngine.version,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        HudTelemetryChip(
                          label: 'AGROMLP v2',
                          icon: Icons.hub_outlined,
                          color: AppColors.lime,
                        ),
                        HudTelemetryChip(
                          label: 'SQLITE LOCAL',
                          icon: Icons.storage_rounded,
                          color: AppColors.signal,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_remotoDisponible)
                ChoiceChip(
                  label: Text(_usarRemoto ? 'API remota' : 'Solo local'),
                  selected: _usarRemoto,
                  onSelected: (v) => setState(() => _usarRemoto = v),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _remotoDisponible && _usarRemoto
                ? 'Modo remoto activo para consultas libres e imágenes; puedes cambiar a Solo local para usar los especialistas del dispositivo.'
                : 'Enrutamiento determinista real sobre SQLite: resumen, inventario, proyección, parcelas, plagas, riego y cálculo de dosis.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 12,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final modo in ModoIa.values)
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  selectedColor: AppColors.lime,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  side: BorderSide(
                    color: _modo == modo
                        ? AppColors.lime
                        : Colors.white.withValues(alpha: 0.16),
                  ),
                  label: Text(
                    modo.etiqueta,
                    style: TextStyle(
                      color: _modo == modo ? AppColors.obsidian : Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                  selected: _modo == modo,
                  onSelected: (_) => setState(() => _modo = modo),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _specialistsStrip() {
    final specs = [
      (
        title: 'Inventario',
        role: 'Stock y proyección 8 sem.',
        detail: 'Detecta insumos bajo el mínimo y estima posibles faltantes en 14 días.',
        icon: Icons.inventory_2_outlined,
        accent: AppColors.signal,
        query: 'Alertas de stock',
      ),
      (
        title: 'Planificador',
        role: 'Agenda y vencimientos',
        detail: 'Prioriza actividades atrasadas, tareas de hoy y próximos 6 días.',
        icon: Icons.event_note_outlined,
        accent: const Color(0xFFFF9A45),
        query: 'Actividades hoy',
      ),
      (
        title: 'Sanidad',
        role: 'Plagas y hongos',
        detail: 'Guía fitosanitaria para vid, maíz, papa, tomate, durazno y hortalizas.',
        icon: Icons.bug_report_outlined,
        accent: AppColors.lime,
        query: 'Plagas en vid',
      ),
      (
        title: 'Cálculo',
        role: 'Dosis y aritmética exacta',
        detail: 'Calcula mezclas, litros/ha, kg totales, porcentajes y operaciones.',
        icon: Icons.calculate_outlined,
        accent: const Color(0xFF77C8F2),
        query: 'Dosis 2.5 kg/ha en 3 ha',
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Especialistas activos (toca para girar)',
          style: TextStyle(
            color: context.agro.muted,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final s in specs)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: AgentFlipCard(
                    title: s.title,
                    role: s.role,
                    detail: s.detail,
                    icon: s.icon,
                    accent: s.accent,
                    onQuery: () => _consultarRapido(s.query),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _assistantCard() {
    final palette = context.agro;
    return _AiCard(
      icon: Icons.chat_bubble_outline_rounded,
      title: 'Asistente agrícola',
      trailing: _mensajes.isEmpty
          ? null
          : TextButton.icon(
              onPressed: _consultando ? null : _limpiarHistorial,
              icon: const Icon(Icons.delete_outline_rounded, size: 16),
              label: const Text('Limpiar'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final prompt in _sugerenciasActivas)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(prompt, style: const TextStyle(fontSize: 12)),
                  onPressed:
                      _consultando ? null : () => _consultarRapido(prompt),
                ),
            ],
          ),
          if (_cargandoHistorial) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(),
          ],
          if (_mensajes.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final msg in _mensajes) _ChatBubble(
              mensaje: msg,
              trazaAbierta: _trazasAbiertas.contains(msg.id),
              onToggleTraza: () => setState(() {
                if (!_trazasAbiertas.add(msg.id)) {
                  _trazasAbiertas.remove(msg.id);
                }
              }),
              onCopy: () => _copiarTexto(msg.contenido),
            ),
          ] else ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: palette.field,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.line),
              ),
              child: Text(
                'Prueba preguntando: "Resumen de finca", "Dosis 2.5 kg/ha en 3 ha", "Plagas en vid" o "250 / 4".',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _questionController,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _enviarConsulta(),
            decoration: const InputDecoration(
              labelText: 'Escribe una consulta',
              hintText: 'Ej: resumen de finca, alertas, dosis o plagas',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: _consultando ? null : () => _enviarConsulta(),
                icon: const Icon(Icons.auto_awesome_outlined, size: 17),
                label: Text(_enviarARemoto
                    ? 'Consultar asistente'
                    : 'Consultar motor local'),
              ),
              if (_remotoDisponible)
                TextButton.icon(
                  onPressed: _consultando
                      ? null
                      : () => _seleccionarImagenLocal(
                            ImageSource.gallery,
                            enviarRemotoSiDisponible: true,
                          ),
                  icon: const Icon(Icons.image_outlined),
                  label: const Text('Elegir y enviar imagen'),
                ),
            ],
          ),
          if (_remotoDisponible) ...[
            const SizedBox(height: 6),
            Text(
              'La consulta y la imagen seleccionada se envían al proveedor de IA. '
              'Verifica sus sugerencias con un técnico agrícola.',
              style: TextStyle(color: palette.muted, fontSize: 11),
            ),
          ],
          if (_consultando) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(),
          ],
          if (_statusNotice != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: palette.warm,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _statusNotice!,
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _recommendationsCard() {
    final palette = context.agro;
    return _AiCard(
      icon: Icons.lightbulb_outline_rounded,
      title: 'Recomendaciones según tus datos',
      child: FutureBuilder<DatosSnapshot>(
        future: _snapshotFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          final data = snapshot.data ?? const DatosSnapshot();
          final recs = NexusAgroEngine.recomendacionesReales(data);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final rec in recs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _consultando
                        ? null
                        : () => _consultarRapido(rec.consultaSugerida),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: rec.prioridad == 'alta'
                            ? palette.warm
                            : palette.field,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: rec.prioridad == 'alta'
                              ? palette.amber.withValues(alpha: 0.45)
                              : palette.line,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            rec.prioridad == 'alta'
                                ? Icons.priority_high_rounded
                                : Icons.check_circle_outline_rounded,
                            size: 18,
                            color: rec.prioridad == 'alta'
                                ? palette.amber
                                : palette.leaf,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  rec.titulo,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  rec.detalle,
                                  style: TextStyle(
                                    color: palette.muted,
                                    fontSize: 12,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _inventoryCard() {
    return _AiCard(
      icon: Icons.inventory_2_outlined,
      title: 'Alertas de inventario',
      child: FutureBuilder<List<InventoryAlertView>>(
        future: _alertsFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Text(
              'No se pudieron cargar las existencias locales.',
              style: TextStyle(color: context.agro.red, fontSize: 13),
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          final alerts = snapshot.data ?? const <InventoryAlertView>[];
          if (alerts.isEmpty) {
            return Text(
              'No hay insumos bajo el mínimo registrado en los datos locales.',
              style: TextStyle(
                color: context.agro.muted,
                fontSize: 13,
                height: 1.4,
              ),
            );
          }
          return Column(
            children: [
              for (final alert in alerts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: context.agro.amber,
                        size: 19,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          '${alert.name}: ${alert.available} ${alert.unit} '
                          '(mínimo ${alert.minimum} ${alert.unit})',
                          style: TextStyle(
                            color: context.agro.ink,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _imageDiagnosisCard() {
    final palette = context.agro;
    return _AiCard(
      icon: Icons.image_search_outlined,
      title: 'Diagnóstico por imagen',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Adjunta una foto real para analizar sus píxeles con la red neuronal local AgroMLP-Spectral v2 (ExG, GLI, VARI, HSV y textura) y combinarla con el triaje de campo.',
            style: TextStyle(
              color: palette.muted,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _inspeccionandoImagen
                    ? null
                    : () => _seleccionarImagenLocal(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Tomar foto'),
              ),
              OutlinedButton.icon(
                onPressed: _inspeccionandoImagen
                    ? null
                    : () => _seleccionarImagenLocal(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Elegir foto'),
              ),
              if (widget.datos != null)
                TextButton.icon(
                  onPressed: _abrirInspector,
                  icon: const Icon(Icons.assignment_outlined, size: 18),
                  label: const Text('Abrir inspector'),
                ),
            ],
          ),
          if (_inspeccionandoImagen) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(),
          ],
          if (_imagenLocal != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.field,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _imagenLocal!.valida ? palette.line : palette.red,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_imagenLocal!.valida)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        File(_imagenLocal!.ruta),
                        height: 160,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    'Archivo ${_imagenLocal!.formato} · ${_imagenLocal!.resolucion} · ${_imagenLocal!.tamanoLegible}',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _imagenLocal!.nota,
                    style: TextStyle(color: palette.muted, fontSize: 11),
                  ),
                  if (_resultadoNn != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: palette.paper,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _resultadoNn!.calidadOk
                              ? palette.leaf.withValues(alpha: 0.5)
                              : palette.amber.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Icon(Icons.hub_outlined,
                                  size: 15, color: palette.forest),
                              Text(
                                '${RedNeuronalAgro.nombreModelo} · ${_resultadoNn!.ms} ms',
                                style: TextStyle(
                                  color: palette.forest,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Severidad estimada: ${_resultadoNn!.severidad} · Tejido vegetal: ${(_resultadoNn!.metricas.pctVegetacion * 100).round()}%',
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _resultadoNn!.notaCalidad,
                            style:
                                TextStyle(color: palette.muted, fontSize: 11),
                          ),
                          const SizedBox(height: 8),
                          for (final pred in _resultadoNn!.predicciones.take(3))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          pred.etiqueta,
                                          style: TextStyle(
                                            color: palette.ink,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${pred.porcentaje}%',
                                        style: TextStyle(
                                          color: palette.forest,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      value: pred.probabilidad.clamp(0.0, 1.0),
                                      minHeight: 5,
                                      backgroundColor: palette.soft,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const SizedBox(height: 4),
                          Text(
                            'Índices: ExG ${_resultadoNn!.metricas.exg.toStringAsFixed(2)} · '
                            'GLI ${_resultadoNn!.metricas.gli.toStringAsFixed(2)} · '
                            'VARI ${_resultadoNn!.metricas.vari.toStringAsFixed(2)} · '
                            'Clorosis ${(_resultadoNn!.metricas.pctClorosis * 100).round()}% · '
                            'Necrosis ${(_resultadoNn!.metricas.pctNecrosis * 100).round()}% · '
                            'Polvo ${(_resultadoNn!.metricas.pctPolvoBlanco * 100).round()}%',
                            style: TextStyle(color: palette.muted, fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _triajeCultivo,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Cultivo'),
            items: [
              for (final c in TriajeCampo.cultivos)
                DropdownMenuItem(value: c, child: Text(c)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _triajeCultivo = v);
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _triajeParte,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Parte afectada'),
            items: [
              for (final p in TriajeCampo.partes)
                DropdownMenuItem(value: p, child: Text(p)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _triajeParte = v);
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            key: ValueKey('sintoma-$_triajeSintoma'),
            initialValue: _triajeSintoma,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Síntoma visible'),
            items: [
              for (final s in TriajeCampo.sintomas)
                DropdownMenuItem(value: s, child: Text(s)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _triajeSintoma = v);
            },
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: ElevatedButton.icon(
              onPressed: _generarTriaje,
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: const Text('Analizar síntoma en campo'),
            ),
          ),
          if (_resultadoTriaje != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: palette.field,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.leaf.withValues(alpha: 0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _resultadoTriaje!.titulo,
                    style: TextStyle(
                      color: palette.forest,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Hipótesis diferenciales:',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final h in _resultadoTriaje!.hipotesis)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: _Bullet(text: h),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    'Qué verificar en campo:',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final v in _resultadoTriaje!.verificar)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: _Bullet(text: v),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    _resultadoTriaje!.precaucion,
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (!_remotoDisponible) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => setState(
                  () => _showImageSimulation = !_showImageSimulation,
                ),
                icon: const Icon(Icons.play_circle_outline_rounded),
                label: Text(
                  _showImageSimulation
                      ? 'Ocultar resultado simulado'
                      : 'Probar diagnóstico simulado',
                ),
              ),
            ),
            if (_showImageSimulation) ...[
              const SizedBox(height: 10),
              Text(
                'Resultado de demostración: no se analizó una imagen. Consulta '
                'a una persona técnica para evaluar cualquier síntoma real.',
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.mensaje,
    required this.trazaAbierta,
    required this.onToggleTraza,
    required this.onCopy,
  });

  final MensajeIa mensaje;
  final bool trazaAbierta;
  final VoidCallback onToggleTraza;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final palette = context.agro;
    final esUsuario = mensaje.esUsuario;
    return Align(
      alignment: esUsuario ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 640),
        decoration: BoxDecoration(
          color: esUsuario ? palette.soft : palette.field,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: esUsuario
                ? palette.forest.withValues(alpha: 0.28)
                : palette.line,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!esUsuario)
                  const KortexBotAvatar(size: 22, showOnlineDot: false),
                Text(
                  mensaje.especialista,
                  style: TextStyle(
                    color: esUsuario ? palette.forest : palette.ink,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (!esUsuario)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: palette.paper,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: palette.line),
                    ),
                    child: Text(
                      '${mensaje.origen} · ${mensaje.latenciaMs} ms',
                      style: TextStyle(color: palette.muted, fontSize: 10),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            SelectableText(
              mensaje.contenido,
              style: TextStyle(
                color: palette.ink,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            if (!esUsuario) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (mensaje.actividades.isNotEmpty)
                    InkWell(
                      onTap: onToggleTraza,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          trazaAbierta
                              ? 'Ocultar especialistas'
                              : 'Ver traza (${mensaje.actividades.length})',
                          style: TextStyle(
                            color: palette.forest,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  InkWell(
                    onTap: onCopy,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        'Copiar',
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (trazaAbierta && mensaje.actividades.isNotEmpty) ...[
                const SizedBox(height: 6),
                for (final act in mensaje.actividades)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '• ${act.nombre} (${act.ms} ms): ${act.tarea}',
                      style: TextStyle(color: palette.muted, fontSize: 11),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _AiCard extends StatelessWidget {
  const _AiCard({
    required this.icon,
    required this.title,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.agro.paper,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: context.agro.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: context.agro.forest, size: 20),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: context.agro.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Icon(Icons.circle, color: context.agro.leaf, size: 7),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: context.agro.ink,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
