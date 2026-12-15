import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/section_heading.dart';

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
    super.key,
  });

  final InventoryAlertsLoader loadInventoryAlerts;
  final int dataRevision;
  final AnalizarIa? analizar;

  @override
  State<AgroAiScreen> createState() => _AgroAiScreenState();
}

class _AgroAiScreenState extends State<AgroAiScreen> {
  late Future<List<InventoryAlertView>> _alertsFuture;
  late int _lastDataRevision;
  final TextEditingController _questionController = TextEditingController();
  String? _assistantResponse;
  bool _showImageSimulation = false;

  @override
  void initState() {
    super.initState();
    _lastDataRevision = widget.dataRevision;
    _alertsFuture = widget.loadInventoryAlerts();
  }

  @override
  void didUpdateWidget(covariant AgroAiScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_lastDataRevision != widget.dataRevision) {
      _lastDataRevision = widget.dataRevision;
      _alertsFuture = widget.loadInventoryAlerts();
    }
  }

  @override
  void dispose() {
    _questionController.dispose();
    super.dispose();
  }

  bool _consultando = false;

  Future<void> _consultar({String? imagen}) async {
    if (_consultando) return;
    final consulta = _questionController.text.trim();
    if (consulta.length < 3 && imagen == null) {
      setState(() => _assistantResponse =
          'Escribe una consulta de al menos tres caracteres.');
      return;
    }
    setState(() {
      _consultando = true;
      _assistantResponse = null;
    });
    try {
      final respuesta = await widget.analizar!(
          consulta.length < 3
              ? 'Describe la imagen y sugiere qué revisar en campo.'
              : consulta,
          imagen);
      if (mounted) setState(() => _assistantResponse = respuesta);
    } catch (error) {
      if (mounted) {
        setState(() =>
            _assistantResponse = 'No se pudo consultar el modelo. $error');
      }
    } finally {
      if (mounted) setState(() => _consultando = false);
    }
  }

  Future<void> _elegirImagen() async {
    try {
      final archivo = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1600,
          imageQuality: 85,
          requestFullMetadata: false);
      if (archivo != null && mounted) await _consultar(imagen: archivo.path);
    } catch (_) {
      if (mounted) {
        setState(() => _assistantResponse = 'No se pudo abrir la imagen.');
      }
    }
  }

  void _askAssistant() {
    setState(() {
      _assistantResponse = _questionController.text.trim().isEmpty
          ? 'Escribe una consulta para ver una respuesta de demostración.'
          : 'Asistente simulado: registra la observación de campo y valida '
              'cualquier decisión con una persona técnica. Esta respuesta no '
              'se genera con un modelo ni sustituye una evaluación agrícola.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(26, 18, 26, 30),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                title: 'AgroSmart IA',
                subtitle: widget.analizar == null
                    ? 'Demostración; las alertas usan existencias locales.'
                    : 'Consultas agrícolas y alertas de inventario local.',
              ),
              const SizedBox(height: 18),
              if (widget.analizar == null) _notice(),
              const SizedBox(height: 18),
              _assistantCard(),
              const SizedBox(height: 16),
              if (widget.analizar == null) _recommendationsCard(),
              const SizedBox(height: 16),
              _inventoryCard(),
              const SizedBox(height: 16),
              if (widget.analizar == null) _imageDiagnosisCard(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _notice() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E9),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFF0E1BF)),
      ),
      child: const Text(
        'Simulación únicamente: no se llama a un modelo, no se envían datos '
        'y no se analiza ninguna imagen real.',
        style: TextStyle(color: AppColors.ink, fontSize: 12, height: 1.4),
      ),
    );
  }

  Widget _assistantCard() {
    return _AiCard(
      icon: Icons.chat_bubble_outline_rounded,
      title: 'Asistente agrícola',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _questionController,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Escribe una consulta',
              hintText: 'Por ejemplo: ¿qué datos debo registrar en campo?',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: ElevatedButton.icon(
              onPressed: _consultando
                  ? null
                  : (widget.analizar == null
                      ? _askAssistant
                      : () => _consultar()),
              icon: const Icon(Icons.auto_awesome_outlined, size: 17),
              label: Text(widget.analizar == null
                  ? 'Generar respuesta simulada'
                  : 'Consultar asistente'),
            ),
          ),
          if (widget.analizar != null) ...[
            TextButton.icon(
                onPressed: _consultando ? null : _elegirImagen,
                icon: const Icon(Icons.image_outlined),
                label: const Text('Adjuntar imagen para análisis')),
            const Text(
                'La consulta y la imagen adjunta se envían al proveedor de IA.'),
          ],
          if (_consultando) const LinearProgressIndicator(),
          if (_assistantResponse != null) ...[
            const SizedBox(height: 14),
            Text(
              _assistantResponse!,
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _recommendationsCard() {
    return const _AiCard(
      icon: Icons.lightbulb_outline_rounded,
      title: 'Recomendaciones de cultivo',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Bullet(text: 'Registra observaciones y fecha de cada labor.'),
          SizedBox(height: 9),
          _Bullet(text: 'Verifica en campo las condiciones antes de actuar.'),
          SizedBox(height: 9),
          _Bullet(
            text: 'Las sugerencias de esta pantalla son ejemplos sintéticos.',
          ),
        ],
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
            return const Text(
              'No se pudieron cargar las existencias locales.',
              style: TextStyle(color: AppColors.red, fontSize: 13),
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          final alerts = snapshot.data ?? const <InventoryAlertView>[];
          if (alerts.isEmpty) {
            return const Text(
              'No hay insumos bajo el mínimo registrado en los datos locales.',
              style: TextStyle(
                color: AppColors.muted,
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
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: AppColors.amber,
                        size: 19,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          '${alert.name}: ${alert.available} ${alert.unit} '
                          '(mínimo ${alert.minimum} ${alert.unit})',
                          style: const TextStyle(
                            color: AppColors.ink,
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
    return _AiCard(
      icon: Icons.image_search_outlined,
      title: 'Diagnóstico por imagen',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Prueba el flujo visual sin seleccionar ni procesar una imagen.',
            style: TextStyle(
              color: AppColors.muted,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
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
          if (_showImageSimulation) ...[
            const SizedBox(height: 12),
            const Text(
              'Resultado de demostración: no se analizó una imagen. Consulta '
              'a una persona técnica para evaluar cualquier síntoma real.',
              style: TextStyle(
                color: AppColors.ink,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AiCard extends StatelessWidget {
  const _AiCard({
    required this.icon,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColors.forest, size: 20),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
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
        const Icon(Icons.circle, color: AppColors.leaf, size: 7),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: AppColors.ink,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
