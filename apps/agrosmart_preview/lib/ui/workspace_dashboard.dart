import 'package:material_ui/material_ui.dart';
import '../intelligence/agricultural_assistant.dart';
import 'agro_design.dart';

/// On-demand authorized projections. Counts are page counts, never fabricated totals.
class WorkspaceDashboard extends StatefulWidget {
  final bool Function() current, begin;
  final VoidCallback end;
  final Future<AssistantProjection> Function(AssistantKind) load;
  final bool enabled, tv;
  final Set<AssistantKind>? allowed;
  final VoidCallback? openAssistant, openScanner, openFarm, openAgenda;
  const WorkspaceDashboard({
    super.key,
    required this.current,
    required this.begin,
    required this.end,
    required this.load,
    required this.enabled,
    required this.tv,
    this.allowed,
    this.openAssistant,
    this.openScanner,
    this.openFarm,
    this.openAgenda,
  });
  @override
  State<WorkspaceDashboard> createState() => _WorkspaceDashboardState();
}

class _WorkspaceDashboardState extends State<WorkspaceDashboard> {
  AssistantKind? selected;
  AssistantProjection? data;
  bool loading = false;
  String? message;
  final search = TextEditingController();
  final resultAnchor = GlobalKey();
  static const entries = <AssistantKind, (String, IconData, String)>{
    AssistantKind.producer: (
      'Productores',
      Icons.groups_outlined,
      'Consulta productores autorizados.',
    ),
    AssistantKind.crop: (
      'Cultivos',
      Icons.grass,
      'Consulta registros de cultivo.',
    ),
    AssistantKind.plot: (
      'Parcelas',
      Icons.landscape_outlined,
      'Consulta tus parcelas visibles.',
    ),
    AssistantKind.harvest: (
      'Cosechas previstas',
      Icons.calendar_month,
      'Consulta próximas cosechas.',
    ),
    AssistantKind.irrigation: (
      'Agenda de riego',
      Icons.water_drop_outlined,
      'Consulta los riegos programados.',
    ),
    AssistantKind.overdueIrrigation: (
      'Riegos vencidos',
      Icons.warning_amber,
      'Consulta actividades de riego vencidas.',
    ),
    AssistantKind.lowStock: (
      'Insumos sin stock',
      Icons.inventory_2_outlined,
      'Consulta alertas de existencias.',
    ),
    AssistantKind.weather: (
      'Pronóstico guardado',
      Icons.cloud_outlined,
      'Consulta el último pronóstico local.',
    ),
    AssistantKind.activityHistory: (
      'Actividades',
      Icons.event_note,
      'Consulta el historial agrícola.',
    ),
    AssistantKind.task: (
      'Actividades pendientes',
      Icons.pending_actions,
      'Consulta próximas tareas.',
    ),
    AssistantKind.harvestProjection: (
      'Estimación de cosechas',
      Icons.insights_outlined,
      'Consulta proyecciones disponibles.',
    ),
    AssistantKind.supplyProjection: (
      'Proyección de insumos',
      Icons.trending_up,
      'Consulta estimaciones de consumo.',
    ),
  };
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> read(AssistantKind kind) async {
    if (!widget.enabled ||
        !widget.current() ||
        loading ||
        widget.allowed?.contains(kind) == false ||
        !widget.begin()) {
      return;
    }
    setState(() {
      loading = true;
      selected = kind;
      data = null;
      message = null;
    });
    try {
      final result = await widget.load(kind);
      if (mounted && widget.current()) setState(() => data = result);
    } catch (_) {
      if (mounted && widget.current()) {
        setState(
          () => message = 'Consulta no disponible o permisos insuficientes.',
        );
      }
    } finally {
      widget.end();
      if (mounted) {
        setState(() => loading = false);
        if (widget.current()) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final target = resultAnchor.currentContext;
            if (mounted && widget.current() && target != null) {
              Scrollable.ensureVisible(
                target,
                duration: Duration.zero,
                alignment: .05,
              );
            }
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    final available = widget.enabled && !loading;
    final shown = entries.entries
        .where(
          (e) =>
              (widget.allowed == null || widget.allowed!.contains(e.key)) &&
              (!widget.tv ||
                  !const {
                    AssistantKind.producer,
                    AssistantKind.harvestProjection,
                    AssistantKind.supplyProjection,
                  }.contains(e.key)) &&
              e.value.$1.toLowerCase().contains(
                search.text.trim().toLowerCase(),
              ),
        )
        .toList();
    final c = Theme.of(context).colorScheme;
    return FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.tv) ...[
            AgroHero(
              eyebrow: 'Inteligencia para cultivar',
              title: 'Inteligencia para cultivar un mejor futuro.',
              description:
                  'Gestiona tus parcelas, anticipa riesgos y descubre oportunidades con AgroSmart AI.',
              actions: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (widget.openAssistant != null)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFFBF9F5),
                        foregroundColor: AgroTokens.primary,
                      ),
                      onPressed: available ? widget.openAssistant : null,
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const Text('Abrir asistente'),
                    ),
                  if (widget.openScanner != null)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white70),
                      ),
                      onPressed: available ? widget.openScanner : null,
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Analizar cultivo'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AgroCard(
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  if (widget.openFarm != null)
                    TextButton.icon(
                      onPressed: available ? widget.openFarm : null,
                      icon: const Icon(Icons.agriculture),
                      label: const Text('Gestión agrícola'),
                    ),
                  if (widget.openAssistant != null)
                    TextButton.icon(
                      onPressed: available ? widget.openAssistant : null,
                      icon: const Icon(Icons.psychology_outlined),
                      label: const Text('Inteligencia artificial'),
                    ),
                  if (widget.openAgenda != null)
                    TextButton.icon(
                      onPressed: available ? widget.openAgenda : null,
                      icon: const Icon(Icons.event_available),
                      label: const Text('Actividades pendientes'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
          AgroSectionHeader(
            eyebrow: 'TU ESPACIO AGRÍCOLA',
            title: 'Resumen agrícola',
            description: widget.tv
                ? 'Modo consulta de pantalla compartida. Los datos se muestran solo tras elegir una consulta y se eliminan al cerrar sesión.'
                : 'Consultas bajo tus permisos. Selecciona un indicador para ver registros; no se cargan servicios externos automáticamente.',
          ),
          const SizedBox(height: 16),
          if (!widget.tv)
            TextField(
              controller: search,
              enabled: available,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Buscar indicadores',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Limpiar búsqueda',
                        onPressed: available
                            ? () => setState(search.clear)
                            : null,
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
          const SizedBox(height: 12),
          if (shown.isEmpty)
            const AgroEmptyState(
              message:
                  'No hay indicadores coincidentes o disponibles con tus permisos.',
            ),
          LayoutBuilder(
            builder: (context, box) {
              final cols = box.maxWidth >= 1000
                  ? 4
                  : box.maxWidth >= 680
                  ? 3
                  : box.maxWidth >= 380
                  ? 2
                  : 1;
              final width = (box.maxWidth - (cols - 1) * 12) / cols;
              return Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  for (final e in shown)
                    SizedBox(
                      width: width,
                      child: AgroFeatureCard(
                        title: e.value.$1,
                        description: e.value.$3,
                        icon: e.value.$2,
                        selected: selected == e.key,
                        onTap: available ? () => read(e.key) : null,
                      ),
                    ),
                ],
              );
            },
          ),
          if (loading)
            const AgroLoadingState(
              message: 'Consultando registros autorizados',
            ),
          if (message != null) AgroErrorState(message: message!),
          if (data != null) ...[
            const SizedBox(height: 16),
            AgroCard(
              key: resultAnchor,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AgroSectionHeader(
                    eyebrow: 'REGISTROS AUTORIZADOS',
                    title: entries[selected]!.$1,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${data!.records.length}',
                    style: Theme.of(
                      context,
                    ).textTheme.displayMedium?.copyWith(color: c.primary),
                  ),
                  Text(
                    'registros visibles${data!.completeKinds.contains(selected) ? '' : ' · cobertura parcial'}',
                  ),
                  if (data!.note != null) Text(data!.note!),
                  if (data!.records.isEmpty)
                    const AgroEmptyState(
                      message:
                          'No hay registros disponibles para esta consulta.',
                    ),
                  for (final record in data!.records)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(record.label),
                      subtitle: Text(
                        [
                          if (record.date != null)
                            record.date!.toLocal().toString(),
                          if (record.detail != null) record.detail!,
                        ].join('\n'),
                      ),
                    ),
                  TextButton(
                    onPressed: available
                        ? () => setState(() {
                            data = null;
                            selected = null;
                          })
                        : null,
                    child: const Text('Ocultar datos'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
