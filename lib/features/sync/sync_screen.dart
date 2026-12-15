import 'package:material_ui/material_ui.dart';

import '../../core/data/datos_locales.dart';
import '../../core/models/agro_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/section_heading.dart';

import 'prueba_lotes_screen.dart';
import 'fichas_productor_screen.dart';

class SyncScreen extends StatefulWidget {
  const SyncScreen(
      {this.datos,
      required this.isOffline,
      required this.pendingCount,
      required this.onConnectivityChanged,
      required this.onSyncCompleted,
      super.key});

  final DatosLocales? datos;
  final bool isOffline;
  final int pendingCount;
  final ValueChanged<bool> onConnectivityChanged;
  final Future<void> Function() onSyncCompleted;

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  bool _syncing = false;
  DateTime? _lastSync;

  bool get conectado => widget.datos?.sincronizarRemoto != null;

  Future<void> _simulateSync() async {
    if (widget.isOffline ||
        _syncing ||
        (!conectado && widget.pendingCount == 0)) {
      return;
    }
    setState(() => _syncing = true);
    final completedCount = widget.pendingCount;
    if (!conectado) {
      await Future<void>.delayed(const Duration(milliseconds: 1100));
    }
    if (!mounted) return;
    try {
      await widget.onSyncCompleted();
    } catch (_) {
      if (!mounted) return;
      setState(() => _syncing = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'No se pudo completar la sincronización. Los cambios siguen guardados.')));
      return;
    }
    if (!mounted) return;
    setState(() {
      _syncing = false;
      _lastSync = DateTime.now();
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(conectado
              ? 'Intercambio con el servidor completado.'
              : 'Simulación completada: $completedCount registros marcados como sincronizados.')),
    );
  }

  int cantidad(List<String> entidades, int ejemplo) {
    if (widget.datos == null) return widget.pendingCount == 0 ? 0 : ejemplo;
    return entidades.fold<int>(
        0, (s, e) => s + (widget.datos!.cantidades[e] ?? 0));
  }

  String get _lastSyncLabel {
    final time = _lastSync;
    if (time == null) return 'Todavía no se ha ejecutado en esta sesión';
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return conectado
        ? 'Hoy a las $hour:$minute'
        : 'Hoy a las $hour:$minute · Simulación local';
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
              const SectionHeading(
                title: 'Sincronización',
                subtitle:
                    'Controla los cambios locales y su estado de conexión.',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                          builder: (_) => const PruebaLotesScreen())),
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('Actividad 6 · Prueba de lotes')),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                        builder: (_) => const FichasProductorScreen())),
                icon: const Icon(Icons.cloud_sync_outlined),
                label: const Text('Actividad 7 · Fichas de productores'),
              ),
              const SizedBox(height: 21),
              Container(
                padding: const EdgeInsets.all(23),
                decoration: BoxDecoration(
                  color: AppColors.forest,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final stacked = constraints.maxWidth < 620;
                    final info = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                                widget.isOffline
                                    ? Icons.cloud_off_rounded
                                    : Icons.cloud_done_rounded,
                                color: AppColors.lime,
                                size: 19),
                            const SizedBox(width: 8),
                            Text(
                                widget.isOffline
                                    ? 'MODO SIN CONEXIÓN'
                                    : 'CONEXIÓN DISPONIBLE',
                                style: const TextStyle(
                                    color: AppColors.lime,
                                    letterSpacing: 1.1,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800)),
                          ],
                        ),
                        const SizedBox(height: 13),
                        Text(
                          widget.isOffline
                              ? 'Tus datos siguen contigo.'
                              : 'Todo listo para sincronizar.',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5),
                        ),
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 490),
                          child: Text(
                            widget.isOffline
                                ? 'Puedes seguir registrando información. Los cambios pendientes quedan guardados en SQLite.'
                                : conectado
                                    ? 'Envía los cambios locales y descarga las actualizaciones de la organización.'
                                    : 'Ejecuta la simulación para actualizar los estados locales.',
                            style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.75),
                                fontSize: 12,
                                height: 1.5),
                          ),
                        ),
                      ],
                    );
                    final action = SizedBox(
                      width: stacked ? double.infinity : 205,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.lime,
                            foregroundColor: AppColors.forest),
                        onPressed: widget.isOffline
                            ? () => widget.onConnectivityChanged(false)
                            : (!conectado && widget.pendingCount == 0
                                ? null
                                : _simulateSync),
                        icon: Icon(
                            widget.isOffline
                                ? Icons.wifi_rounded
                                : (_syncing
                                    ? Icons.sync_rounded
                                    : Icons.cloud_upload_outlined),
                            size: 17),
                        label: Text(widget.isOffline
                            ? 'Activar conexión'
                            : (_syncing
                                ? 'Sincronizando...'
                                : (conectado
                                    ? 'Sincronizar con el servidor'
                                    : (widget.pendingCount == 0
                                        ? 'Todo sincronizado'
                                        : 'Simular sincronización')))),
                      ),
                    );
                    if (stacked) {
                      return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [info, const SizedBox(height: 20), action]);
                    }
                    return Row(children: [
                      Expanded(child: info),
                      const SizedBox(width: 20),
                      action
                    ]);
                  },
                ),
              ),
              const SizedBox(height: 17),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 760 ? 3 : 1;
                  const spacing = 12.0;
                  final cardWidth =
                      (constraints.maxWidth - spacing * (columns - 1)) /
                          columns;
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      SizedBox(
                          width: cardWidth,
                          child: _SyncMetric(
                              icon: Icons.schedule_rounded,
                              value: '${widget.pendingCount}',
                              label: 'Cambios pendientes',
                              tint: AppColors.amber)),
                      SizedBox(
                          width: cardWidth,
                          child: _SyncMetric(
                              icon: Icons.cloud_done_outlined,
                              value: (widget.datos?.contar(SyncState.synced) ??
                                      328)
                                  .toString(),
                              label: 'Registros sincronizados',
                              tint: AppColors.leaf)),
                      SizedBox(
                          width: cardWidth,
                          child: _SyncMetric(
                              icon: Icons.phone_android_rounded,
                              value:
                                  (widget.datos?.contar(SyncState.localOnly) ??
                                          4)
                                      .toString(),
                              label: 'Registros solo locales',
                              tint: AppColors.blue)),
                    ],
                  );
                },
              ),
              if ((widget.datos?.conflictos ?? 0) > 0)
                Text('Operaciones en conflicto: ${widget.datos!.conflictos}'),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.line)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeading(
                        title: 'Cola de sincronización',
                        subtitle: 'Operaciones guardadas en este dispositivo.'),
                    const SizedBox(height: 16),
                    _QueueRow(
                        icon: Icons.groups_2_outlined,
                        title: 'Productores',
                        subtitle: '${cantidad([
                              "productores"
                            ], 2)} cambios pendientes',
                        pending: cantidad(["productores"], 2) > 0),
                    const Divider(height: 19),
                    _QueueRow(
                        icon: Icons.terrain_outlined,
                        title: 'Parcelas y lotes',
                        subtitle: '${cantidad([
                              "parcelas",
                              "lotes_cultivo"
                            ], 4)} cambios pendientes',
                        pending:
                            cantidad(["parcelas", "lotes_cultivo"], 4) > 0),
                    const Divider(height: 19),
                    _QueueRow(
                        icon: Icons.event_note_outlined,
                        title: 'Actividades',
                        subtitle: '${cantidad([
                              "actividades_agricolas",
                              "insumos_actividad"
                            ], 3)} cambios pendientes',
                        pending: cantidad(
                                ["actividades_agricolas", "insumos_actividad"],
                                3) >
                            0),
                    const Divider(height: 19),
                    _QueueRow(
                        icon: Icons.inventory_2_outlined,
                        title: 'Inventario',
                        subtitle: '${cantidad([
                              "movimientos_inventario",
                              "insumos_agricolas"
                            ], 3)} cambios pendientes',
                        pending: cantidad(
                                ["movimientos_inventario", "insumos_agricolas"],
                                3) >
                            0),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(17),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.line)),
                child: Row(
                  children: [
                    const Icon(Icons.history_rounded,
                        color: AppColors.muted, size: 19),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          const Text('Última sincronización',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.ink,
                                  fontWeight: FontWeight.w700)),
                          const SizedBox(height: 3),
                          Text(_lastSyncLabel,
                              style: const TextStyle(
                                  fontSize: 10, color: AppColors.muted))
                        ])),
                  ],
                ),
              ),
              const SizedBox(height: 13),
              const Text(
                  'Nota: esta pantalla modifica estados visuales únicamente. No existe conexión a un servidor ni persistencia de datos.',
                  style: TextStyle(
                      fontSize: 10, color: AppColors.muted, height: 1.5)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SyncMetric extends StatelessWidget {
  const _SyncMetric(
      {required this.icon,
      required this.value,
      required this.label,
      required this.tint});

  final IconData icon;
  final String value;
  final String label;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line)),
      child: Row(
        children: [
          Container(
              width: 37,
              height: 37,
              decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, color: tint, size: 19)),
          const SizedBox(width: 11),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(value,
                    style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 22,
                        fontWeight: FontWeight.w800)),
                Text(label,
                    style:
                        const TextStyle(color: AppColors.muted, fontSize: 10))
              ])),
        ],
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.pending});

  final IconData icon;
  final String title;
  final String subtitle;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final color = pending ? AppColors.amber : AppColors.leaf;
    return Row(
      children: [
        Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
                color: const Color(0xFFF1F4EF),
                borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, color: AppColors.forestSoft, size: 17)),
        const SizedBox(width: 11),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.ink,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(subtitle,
              style: const TextStyle(fontSize: 10, color: AppColors.muted))
        ])),
        Icon(pending ? Icons.schedule_rounded : Icons.check_circle_rounded,
            color: color, size: 17),
        const SizedBox(width: 6),
        Text(pending ? 'Pendiente' : 'Listo',
            style: TextStyle(
                fontSize: 10, color: color, fontWeight: FontWeight.w700)),
      ],
    );
  }
}
